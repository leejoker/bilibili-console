# frozen_string_literal: true

require 'spec_helper'
require_relative '../lib/bilibili_console/stream_selector'

RSpec.describe Bilibili::StreamSelector do
  let(:dash_payload) do
    {
      quality: 80,
      dash: {
        video: [
          {
            id: 80, codecid: 7, codecs: 'avc1', bandwidth: 2_000_000, width: 1920, height: 1080,
            base_url: 'https://upos-sz-mirrorcos.bilivideo.com/1080_avc.m4s'
          },
          {
            id: 80, codecid: 12, codecs: 'hev1', bandwidth: 1_500_000, width: 1920, height: 1080,
            base_url: 'https://upos-sz-mirrorcos.bilivideo.com/1080_hevc.m4s'
          },
          {
            id: 64, codecid: 7, codecs: 'avc1', bandwidth: 1_000_000, width: 1280, height: 720,
            base_url: 'https://cn-test.mcdn.bilivideo.cn/720_pcdn.m4s',
            backup_url: ['https://upos-sz-mirrorhw.bilivideo.com/720_backup.m4s']
          }
        ],
        audio: [
          { id: 30_216, bandwidth: 64_000, base_url: 'https://upos-sz-mirrorcos.bilivideo.com/a64.m4s' },
          { id: 30_280, bandwidth: 192_000, base_url: 'https://upos-sz-mirrorcos.bilivideo.com/a192.m4s' }
        ]
      }
    }
  end

  it 'picks matching quality, preferred codec, and highest bitrate audio for DASH' do
    resolved = described_class.resolve(dash_payload, 80, codec: 'hevc')
    expect(resolved[:format]).to eq('dash')
    expect(resolved[:quality]).to eq(80)
    expect(resolved[:video][:codecid]).to eq(12)
    expect(resolved[:audio][:bandwidth]).to eq(192_000)
  end

  it 'falls back to next lower quality and avoids unstable PCDN/Akamai hosts when backup exists' do
    resolved = described_class.resolve(dash_payload, 74, codec: 'avc')
    expect(resolved[:quality]).to eq(64)
    expect(resolved[:video][:url]).to eq('https://upos-sz-mirrorhw.bilivideo.com/720_backup.m4s')

    akam_payload = {
      dash: {
        video: [{
          id: 64, codecid: 7,
          base_url: 'https://upos-hz-mirrorakam.akamaized.net/v.m4s',
          backup_url: ['https://upos-sz-mirrorcosov.bilivideo.com/v.m4s']
        }],
        audio: []
      }
    }
    expect(described_class.resolve(akam_payload, 64)[:video][:url])
      .to eq('https://upos-sz-mirrorcosov.bilivideo.com/v.m4s')
  end

  it 'falls back to durl when dash is absent' do
    durl_payload = {
      quality: 64,
      durl: [{ order: 1, size: 12_345, url: 'https://upos-sz-mirrorcos.bilivideo.com/v.flv' }]
    }
    resolved = described_class.resolve(durl_payload, 64)
    expect(resolved[:format]).to eq('flv')
    expect(resolved[:segments].first[:url]).to eq('https://upos-sz-mirrorcos.bilivideo.com/v.flv')
  end
end
