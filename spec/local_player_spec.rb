# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Bilibili::LocalPlayer do
  describe '#play' do
    it 'raises when no player command is available' do
      player = described_class.new('')
      allow(player).to receive(:path_lookup).and_return(nil)

      expect { player.play('https://example.com/video.mp4') }.to raise_error(RuntimeError, /未找到本地播放器/)
    end

    it 'raises when url is empty' do
      player = described_class.new('mpv')
      expect { player.play('') }.to raise_error(RuntimeError, /播放地址为空/)
    end

    it 'injects Referer and User-Agent headers for mpv' do
      player = described_class.new('/usr/bin/mpv')
      allow(player).to receive(:system).and_return(true)

      player.play('https://example.com/video.mp4')

      expect(player).to have_received(:system).with(
        {},
        '/usr/bin/mpv',
        'https://example.com/video.mp4',
        "--user-agent=#{described_class::USER_AGENT}",
        "--http-header-fields=Referer: #{described_class::REFERER}"
      )
    end

    it 'injects Referer and User-Agent headers for vlc' do
      player = described_class.new('/usr/bin/vlc')
      allow(player).to receive(:system).and_return(true)

      player.play('https://example.com/video.mp4')

      expect(player).to have_received(:system).with(
        {},
        '/usr/bin/vlc',
        'https://example.com/video.mp4',
        "--http-referrer=#{described_class::REFERER}",
        "--http-user-agent=#{described_class::USER_AGENT}"
      )
    end

    it 'passes --audio-file to mpv when DASH audio_url is given' do
      player = described_class.new('/usr/bin/mpv')
      allow(player).to receive(:system).and_return(true)

      player.play('https://example.com/v.m4s', audio_url: 'https://example.com/a.m4s')

      expect(player).to have_received(:system).with(
        {},
        '/usr/bin/mpv',
        'https://example.com/v.m4s',
        "--user-agent=#{described_class::USER_AGENT}",
        "--http-header-fields=Referer: #{described_class::REFERER}",
        '--audio-file=https://example.com/a.m4s'
      )
    end

    it 'raises when player cannot load a separate DASH audio track' do
      player = described_class.new('/usr/bin/ffplay')
      expect do
        player.play('https://example.com/v.m4s', audio_url: 'https://example.com/a.m4s')
      end.to raise_error(RuntimeError, /不支持外挂 DASH 音轨/)
    end
  end
end

RSpec.describe Bilibili::StreamRelay do
  it 'serves HTML player page on / and 404 on unknown paths' do
    relay = described_class.new('https://example.com/video.mp4', title: 'Test <Title>', headers: {})
    base_url = relay.start
    begin
      index_res = Net::HTTP.get_response(URI(base_url))
      expect(index_res.code).to eq('200')
      expect(index_res.body).to include('Test &lt;Title&gt;')
      expect(index_res.body).to include('<video src="/stream"')

      not_found_res = Net::HTTP.get_response(URI("#{base_url}unknown"))
      expect(not_found_res.code).to eq('404')
    ensure
      relay.stop
    end
  end
end
