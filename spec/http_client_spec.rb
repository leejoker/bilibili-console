# frozen_string_literal: true

require 'spec_helper'

RSpec.describe BiliHttp::BiliHttpClient do
  after do
    BiliHttp.proxy = nil
  end

  describe '#initialize' do
    it 'configures HTTP proxy when proxy type is http or https' do
      client = described_class.new(443, true, { url: '127.0.0.1', port: 7890, type: 'http' })
      expect(client.http).not_to eq(Net::HTTP)
      expect(client.ssl).to be(true)
      expect(client.port).to eq(443)
    end

    it 'configures SOCKS proxy when proxy type is socks' do
      client = described_class.new(443, true, { url: '127.0.0.1', port: 1080, type: 'socks5' })
      expect(client.http).not_to eq(Net::HTTP)
    end

    it 'raises on unsupported proxy type' do
      expect do
        described_class.new(443, true, { url: '127.0.0.1', port: 7890, type: 'ftp' })
      end.to raise_error(RuntimeError, /unknown proxy type/)
    end
  end

  describe 'risk-control detection and retries' do
    let(:client) { described_class.new(443, true) }
    let(:uri) { URI('https://api.bilibili.com/x/web-interface/nav') }

    before do
      allow(client).to receive(:sleep)
    end

    it 'returns normal JSON payload without retrying' do
      payload = '{"code":0,"data":{"isLogin":true}}'
      allow(client).to receive(:perform_request).and_return(payload)

      expect(client.get({ path: uri })).to eq(payload)
      expect(client).to have_received(:perform_request).once
    end

    it 'retries on -412 JSON response and succeeds if a retry recovers' do
      blocked = '{"code":-412,"message":"request was banned"}'
      ok = '{"code":0,"data":{}}'
      allow(client).to receive(:perform_request).and_return(blocked, ok)

      expect(client.get({ path: uri })).to eq(ok)
      expect(client).to have_received(:perform_request).twice
    end

    it 'raises RequestBlockedError after exhausting retries on HTML challenge page' do
      html = '<!DOCTYPE html><html><body>blocked</body></html>'
      allow(client).to receive(:perform_request).and_return(html)

      expect do
        client.get({ path: uri })
      end.to raise_error(BiliHttp::RequestBlockedError, /HTML 风控页/)
      expect(client).to have_received(:perform_request).exactly(BiliHttp::BLOCK_RETRY_LIMIT + 1).times
    end
  end

  describe BiliHttp::HttpClient do
    let(:wrapper) { described_class.new }

    it 'falls back to :result when :data is absent (PGC endpoints)' do
      data = wrapper.json_data('{"code":0,"message":"success","result":{"season_id":123}}')
      expect(data).to eq({ season_id: 123 })
    end

    it 'raises ApiError when code is non-zero even if data is present' do
      expect do
        wrapper.json_data('{"code":65006,"message":"已赞过","data":{}}')
      end.to raise_error(BiliHttp::ApiError, /65006/)
    end
  end
end
