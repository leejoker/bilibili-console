# frozen_string_literal: true

require 'spec_helper'
require_relative '../lib/bilibili_console/base/base'
require_relative '../lib/bilibili_console/saucenao'

RSpec.describe Bilibili::Saucenao do
  it 'raises helpful message when api_key is missing' do
    allow(ENV).to receive(:fetch).with('SAUCENAO_API_KEY', nil).and_return(nil)
    client = described_class.new('')
    expect { client.search('https://example.com/a.jpg') }.to raise_error(RuntimeError, /saucenao api key/)
  end

  it 'parses valid JSON results from URL lookup' do
    client = described_class.new('secret_key')
    allow(client).to receive(:perform).and_return(
      {
        header: { status: 0 },
        results: [
          {
            header: { similarity: '96.4', index_name: 'Index #5: Pixiv' },
            data: { title: 'Artwork', ext_urls: ['https://pixiv.net/artworks/1'] }
          }
        ]
      }
    )

    results = client.search('https://example.com/a.jpg')
    expect(results.size).to eq(1)
    expect(results.first.similarity).to eq('96.4')
    expect(results.first.title).to eq('Artwork')
    expect(results.first.urls).to eq(['https://pixiv.net/artworks/1'])
  end

  it 'raises when image URL is empty' do
    client = described_class.new('secret_key')
    expect { client.search('') }.to raise_error(RuntimeError, /图片地址为空/)
  end
end

RSpec.describe Bilibili::BilibiliBase do
  subject(:base) { described_class.new }

  describe '#csrf_token' do
    it 'returns bili_jct when present and raises when missing' do
      base.cookies = { 'bili_jct' => 'abc123' }
      expect(base.csrf_token).to eq('abc123')

      base.cookies = {}
      expect { base.csrf_token }.to raise_error(RuntimeError, /bili_jct/)
    end
  end

  describe '#get_jsona_wbi' do
    it 'refreshes WBI keys once when server rejects signature with -352' do
      stale = { img_key: '7cd084941338484aae1ad9425b84077c', sub_key: '4932caff0ff746eab6f01bf08b70ac45' }
      fresh = { img_key: '11111111111111111111111111111111', sub_key: '22222222222222222222222222222222' }
      allow(base).to receive(:wbi_keys).with(force: false).and_return(stale)
      allow(base).to receive(:wbi_keys).with(force: true).and_return(fresh)

      calls = 0
      allow(base).to receive(:get_jsona) do
        calls += 1
        raise BiliHttp::RequestBlockedError, 'code=-352 风控' if calls == 1

        { items: [] }
      end

      expect(base.get_jsona_wbi('https://api.bilibili.com/wbi/test', { a: 1 })).to eq({ items: [] })
      expect(base).to have_received(:wbi_keys).with(force: true).once
    end
  end
end
