# frozen_string_literal: true

require 'spec_helper'
require_relative '../lib/bilibili_console/config'

RSpec.describe Bilibili::Config do
  describe '.parse_proxy_url' do
    it 'parses http and socks proxy URLs and flags embedded credentials' do
      expect(described_class.parse_proxy_url('http://127.0.0.1:7890'))
        .to eq({ proxy: '127.0.0.1:7890', proxy_type: 'http', auth: false })
      expect(described_class.parse_proxy_url('socks5h://user:pw@127.0.0.1:1080'))
        .to eq({ proxy: '127.0.0.1:1080', proxy_type: 'socks5', auth: true })
    end

    it 'defaults port for bare http host and returns nil for invalid values' do
      expect(described_class.parse_proxy_url('127.0.0.1')).to include(proxy: '127.0.0.1:80', proxy_type: 'http')
      expect(described_class.parse_proxy_url('')).to be_nil
      expect(described_class.parse_proxy_url('not a proxy')).to be_nil
    end
  end

  describe '.proxy_from_env' do
    it 'picks https_proxy before http_proxy and respects no_proxy' do
      env = { 'http_proxy' => 'http://127.0.0.1:8080', 'HTTPS_PROXY' => 'http://127.0.0.1:7890' }
      expect(described_class.proxy_from_env(env)).to include(proxy: '127.0.0.1:7890', source: 'env:HTTPS_PROXY')

      blocked = env.merge('NO_PROXY' => 'localhost,bilibili.com')
      expect(described_class.proxy_from_env(blocked)).to be_nil
    end
  end
end

RSpec.describe Bilibili::ConfigStore do
  around do |example|
    Dir.mktmpdir do |dir|
      @conf_path = File.join(dir, 'bilic.conf')
      example.run
    end
  end

  let(:store) { described_class.new(@conf_path) }

  it 'initializes, sets typed values, and unsets keys' do
    store.init
    expect(File.exist?(@conf_path)).to be(true)

    expect(store.set('proxy', '127.0.0.1:7890')).to eq('127.0.0.1:7890')
    expect(store.set('enable_aria2', 'true')).to be(true)
    expect(store.set('aria_thread_num', '5')).to eq(5)
    expect(store.read['enable_aria2']).to be(true)

    expect(store.unset('proxy')).to be(true)
    expect(store.unset('proxy')).to be(false)
    expect(store.read.key?('proxy')).to be(false)
  end

  it 'rejects unknown keys and invalid values' do
    expect { store.set('unknown_key', '1') }.to raise_error(ArgumentError, /未知配置项/)
    expect { store.set('proxy', 'invalid') }.to raise_error(ArgumentError, /host:port/)
    expect { store.set('stream_format', 'avi') }.to raise_error(ArgumentError, %r{dash/flv})
    expect { store.set('aria_thread_num', '0') }.to raise_error(ArgumentError, /正整数/)
  end

  it 'refuses to overwrite existing config on init without force' do
    store.init
    expect { store.init }.to raise_error(ArgumentError, /--force/)
    expect { store.init(force: true) }.not_to raise_error
  end
end
