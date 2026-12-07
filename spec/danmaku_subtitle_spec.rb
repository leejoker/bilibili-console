# frozen_string_literal: true

require 'spec_helper'
require_relative '../lib/bilibili_console/danmaku'
require_relative '../lib/bilibili_console/subtitle'

RSpec.describe Bilibili::Danmaku do
  it 'converts bilibili XML danmaku into valid ASS events with BGR color and escaping' do
    xml = <<~XML
      <?xml version="1.0" encoding="UTF-8"?>
      <i>
        <d p="12.5,1,25,16711680,1700000000,0,abc,1">Hello {world}</d>
        <d p="20.0,5,25,65280,1700000001,0,def,2">Top</d>
        <d p="25.0,4,25,255,1700000002,0,ghi,3">Bottom</d>
      </i>
    XML

    ass = described_class.xml_to_ass(xml, title: 'Test')
    expect(ass).to include('[Script Info]')
    expect(ass).to include('Title: Test')
    expect(ass).to include('Dialogue: 0,0:00:12.50,0:00:22.50,Danmaku,,0,0,0,,{\move(')
    expect(ass).to include('\c&H0000FF&}Hello ｛world｝')
    expect(ass).to include('\an8\pos(')
    expect(ass).to include('\an2\pos(')
  end
end

RSpec.describe Bilibili::Subtitle do
  it 'converts bilibili JSON subtitle body into SRT blocks' do
    payload = {
      body: [
        { from: 1.25, to: 3.5, content: ' 第一句 ' },
        { from: 61.005, to: 65.0, content: '第二句' }
      ]
    }
    srt = described_class.json_to_srt(payload)
    expect(srt).to eq(<<~SRT)
      1
      00:00:01,250 --> 00:00:03,500
      第一句

      2
      00:01:01,005 --> 00:01:05,000
      第二句
    SRT
  end

  it 'returns empty string for empty subtitle body' do
    expect(described_class.json_to_srt({ body: [] })).to eq('')
  end
end
