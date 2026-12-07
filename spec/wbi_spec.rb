# frozen_string_literal: true

require 'spec_helper'
require_relative '../lib/bilibili_console/wbi'

RSpec.describe Bilibili::Wbi do
  let(:img_key) { '7cd084941338484aae1ad9425b84077c' }
  let(:sub_key) { '4932caff0ff746eab6f01bf08b70ac45' }

  it 'derives the 32-char mixin key from img_key and sub_key' do
    expect(described_class.mixin_key(img_key, sub_key)).to eq('ea1db124af3c7062474693fa704f4ff8')
  end

  it 'signs params with wts and w_rid matching published vector' do
    signed = described_class.sign({ foo: '114', bar: '514', zab: 1_919_810 }, img_key, sub_key, wts: 1_702_204_169)
    expect(signed['wts']).to eq('1702204169')
    expect(signed['w_rid']).to eq('8f6f2b5b3d485fe1886cec6a0be8c5d4')
  end

  it 'filters special characters and percent-encodes UTF-8 values' do
    expect(described_class.encode_query({ a: "中 文~!'()*x" })).to eq('a=%E4%B8%AD%20%E6%96%87~x')
  end

  it 'extracts key stem from wbi url' do
    expect(described_class.key_from_url('https://i0.hdslb.com/bfs/wbi/abc123.png')).to eq('abc123')
  end
end

RSpec.describe Bilibili::Wbi::KeyCache do
  around do |example|
    Dir.mktmpdir do |dir|
      @cache_path = File.join(dir, 'wbi_keys.json')
      example.run
    end
  end

  it 'returns cached keys within TTL and expires them afterwards' do
    now = 1_000_000
    cache = described_class.new(@cache_path, clock: -> { now })

    expect(cache.read).to be_nil
    cache.write('img1', 'sub1')
    expect(cache.read).to include(img_key: 'img1', sub_key: 'sub1')

    now += Bilibili::Wbi::CACHE_TTL + 1
    expect(cache.read).to be_nil

    cache.clear
    expect(File.exist?(@cache_path)).to be(false)
  end
end
