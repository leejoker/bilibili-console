# frozen_string_literal: true

require 'spec_helper'
require_relative '../lib/bilibili_console/bangumi'
require_relative '../lib/bilibili_console/feed'
require_relative '../lib/bilibili_console/toview'

RSpec.describe Bilibili::Bangumi do
  describe '.parse_id' do
    it 'parses ep and ss identifiers case-insensitively' do
      expect(described_class.parse_id('ep12345')).to eq({ ep_id: 12_345 })
      expect(described_class.parse_id('SS678')).to eq({ season_id: 678 })
      expect(described_class.parse_id('BV1xx411c7mD')).to be_nil
    end
  end
end

RSpec.describe Bilibili::FeedItem do
  it 'extracts archive metadata from dynamic module payload' do
    raw = {
      id_str: '999',
      type: 'DYNAMIC_TYPE_AV',
      modules: {
        module_author: { name: 'UP主', mid: 42, pub_time: '1小时前' },
        module_dynamic: {
          major: { archive: { bvid: 'BV1xx', title: '新视频', desc: '简介' } }
        }
      }
    }
    item = described_class.new(raw)
    expect(item.to_h).to include(id: '999', author: 'UP主', bvid: 'BV1xx', title: '新视频')
  end
end

RSpec.describe Bilibili::ToviewItem do
  it 'normalizes watch-later fields' do
    item = described_class.new(
      aid: 100, bvid: 'BV1yy', title: '稍后再看', owner: { name: '作者' }, duration: 120, progress: 30, cid: 55
    )
    expect(item.to_h).to include(aid: 100, bvid: 'BV1yy', owner: '作者', duration: 120, progress: 30)
  end
end

RSpec.describe Bilibili::LocalPlayer do
  it 'passes --sub-file arguments to mpv and vlc when sub_files are given' do
    mpv = described_class.new('/usr/bin/mpv')
    allow(mpv).to receive(:system).and_return(true)

    mpv.play('https://example.com/v.mp4', sub_files: ['/tmp/dm.ass', '/tmp/cc.srt'])

    expect(mpv).to have_received(:system).with(
      {},
      '/usr/bin/mpv',
      'https://example.com/v.mp4',
      "--user-agent=#{described_class::USER_AGENT}",
      "--http-header-fields=Referer: #{described_class::REFERER}",
      '--sub-file=/tmp/dm.ass',
      '--sub-file=/tmp/cc.srt'
    )
  end
end
