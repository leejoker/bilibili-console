# frozen_string_literal: true

require 'spec_helper'
require_relative '../lib/bilibili_console/history'
require_relative '../lib/bilibili_console/tui'

RSpec.describe 'P3 features' do
  describe 'audio-only download and playback' do
    it 'outputs .m4a path for audio-only DownloadTask' do
      task = Bilibili::DownloadTask.new(
        id: 't-audio',
        bvid: 'BV1xx',
        title: 'Podcast',
        dir: '/tmp/pod',
        audio_only: true,
        segments: [{ name: 'ep1.audio.m4s', prefix: 'ep1', kind: 'audio', status: 'done' }]
      )
      expect(task.outputs).to eq(['/tmp/pod/ep1.m4a'])
      expect(task.to_h[:audio_only]).to be(true)
    end

    it 'passes --no-video and skips subtitles for mpv in audio-only mode' do
      player = Bilibili::LocalPlayer.new('/usr/bin/mpv')
      allow(player).to receive(:system).and_return(true)

      player.play('https://example.com/a.m4s', sub_files: ['/tmp/dm.ass'], audio_only: true)

      expect(player).to have_received(:system).with(
        {},
        '/usr/bin/mpv',
        'https://example.com/a.m4s',
        "--user-agent=#{Bilibili::LocalPlayer::USER_AGENT}",
        "--http-header-fields=Referer: #{Bilibili::LocalPlayer::REFERER}",
        '--no-video'
      )
    end
  end

  describe Bilibili::History do
    subject(:history) { described_class.new }

    before do
      history.cookies = { 'bili_jct' => 'csrf_123' }
    end

    it 'resolves BV aid/cid and reports playback progress' do
      allow(history).to receive(:get_jsona)
        .with("#{Bilibili::Api::Video::VIDEO_INFO}?bvid=BV1zL411L75A")
        .and_return({ aid: 465_278_740, cid: 474_794_375 })
      allow(history).to receive(:post_form_jsona).and_return({})

      history.report('BV1zL411L75A', progress: 88)

      expect(history).to have_received(:post_form_jsona).with(
        Bilibili::Api::History::REPORT,
        {},
        { aid: '465278740', cid: '474794375', progress: 88, csrf: 'csrf_123' }
      )
    end

    it 'raises when reporting with av id without cid' do
      expect { history.report('av170001', progress: 10) }.to raise_error(ArgumentError, /cid/)
    end

    it 'returns empty list when requested history page exceeds available pages' do
      allow(history).to receive(:get_jsona).and_return(
        { list: [{ title: 'P1', history: { bvid: 'BV1a' }, duration: 10, progress: 5, view_at: 100 }],
          cursor: { max: 1, view_at: 100, business: 'archive' } },
        { list: [], cursor: { max: 0, view_at: 0, business: '' } }
      )
      expect(history.list(page: 2, count: 10)).to eq([])
    end
  end

  describe Bilibili::Tui::App do
    let(:console) do
      instance_double(
        'BilibiliConsole',
        feed: { items: [Struct.new(:bvid, :title, :author, :pub_time).new('BV1aa', '第一条', 'UP1', '刚刚')] },
        toview_list: [Struct.new(:bvid, :title, :owner_name, :progress, :duration).new('BV1bb', '稍后再看', 'UP2', 5, 60)],
        history: [],
        list_fav_video: nil,
        search_keyword: nil,
        download_tasks: []
      )
    end

    it 'switches tabs, navigates items, toggles flags, and renders' do
      app = described_class.new(console)
      app.reload!
      expect(app.selected_item[:bvid]).to eq('BV1aa')

      app.next_tab
      expect(app.current_tab).to eq(:toview)
      expect(app.selected_item[:bvid]).to eq('BV1bb')

      app.toggle_danmaku
      app.toggle_audio_only
      app.toggle_report
      output = app.render(rows: 20, cols: 80)
      expect(output).to include('BV1bb')
      expect(output).to include('弹幕:关')
      expect(output).to include('纯音频:开')
      expect(output).to include('上报:开')
    end

    it 'paginates feed forward and backward using cursor offsets' do
      feed_item = Struct.new(:bvid, :title, :author, :pub_time)
      paged_console = instance_double('BilibiliConsole')
      allow(paged_console).to receive(:feed).with({ type: 'video', page: 1 }).and_return(
        { items: [feed_item.new('BV1p1', '第一页', 'UP1', '1分钟前')], offset: 'off_2', has_more: true }
      )
      allow(paged_console).to receive(:feed).with({ type: 'video', page: 2, offset: 'off_2' }).and_return(
        { items: [feed_item.new('BV1p2', '第二页', 'UP2', '1小时前')], offset: '', has_more: false }
      )

      app = described_class.new(paged_console)
      app.reload!
      expect(app.page).to eq(1)
      expect(app.selected_item[:bvid]).to eq('BV1p1')
      expect(app.has_more).to be(true)

      app.next_page
      expect(app.page).to eq(2)
      expect(app.selected_item[:bvid]).to eq('BV1p2')
      expect(app.has_more).to be(false)

      app.next_page
      expect(app.page).to eq(2)
      expect(app.status_msg).to include('最后一页')

      app.prev_page
      expect(app.page).to eq(1)
      expect(app.selected_item[:bvid]).to eq('BV1p1')
    end

    it 'loads default favorite folder media_id in fav tab' do
      fav_folder = Struct.new(:id).new(12_345_678)
      fav_list = Struct.new(:list).new([fav_folder])
      media = Struct.new(:bv_id, :title, :intro).new('BV1fav', '收藏视频', '简介')
      fav_res = Struct.new(:medias).new([media])
      fav_console = instance_double('BilibiliConsole', user_fav_list: fav_list)
      allow(fav_console).to receive(:list_fav_video)
        .with({ fav: 12_345_678, page_size: 20, page_num: 1 })
        .and_return(fav_res)

      app = described_class.new(fav_console)
      app.switch_tab(3)
      expect(app.current_tab).to eq(:fav)
      expect(app.selected_item[:bvid]).to eq('BV1fav')
    end

    it 'truncates wide CJK titles without breaking ANSI reset codes' do
      long_title = '中' * 60
      narrow_console = instance_double(
        'BilibiliConsole',
        feed: { items: [Struct.new(:bvid, :title, :author, :pub_time).new('BV1aa', long_title, 'UP', '刚刚')] }
      )
      app = described_class.new(narrow_console)
      app.reload!
      output = app.render(rows: 12, cols: 50)
      selected_line = output.split("\r\n").find { |l| l.include?('BV1aa') }
      expect(selected_line).to start_with("\e[36m▶ ")
      expect(selected_line).to end_with("…\e[0m")
    end
  end
end
