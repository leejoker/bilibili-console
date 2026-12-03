# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Bilibili::BilibiliUtils do
  describe '.get_av_code' do
    it 'returns BV id unchanged' do
      expect(described_class.get_av_code('BV1zL411L75A')).to eq('BV1zL411L75A')
    end

    it 'strips av prefix from av id' do
      expect(described_class.get_av_code('av170001')).to eq('170001')
    end

    it 'returns nil for unrecognized id' do
      expect(described_class.get_av_code('123456')).to be_nil
    end
  end

  describe '.get_id_search_param' do
    it 'formats bvid query param' do
      expect(described_class.get_id_search_param('BV1zL411L75A')).to eq('bvid=BV1zL411L75A')
    end

    it 'formats aid query param for av id' do
      expect(described_class.get_id_search_param('av170001')).to eq('aid=170001')
    end
  end

  describe '.get_id_download_param' do
    it 'formats bvid query param' do
      expect(described_class.get_id_download_param('BV1zL411L75A')).to eq('bvid=BV1zL411L75A')
    end

    it 'formats avid query param for av id' do
      expect(described_class.get_id_download_param('av170001')).to eq('avid=170001')
    end
  end
end
