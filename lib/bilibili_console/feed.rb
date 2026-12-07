# frozen_string_literal: true

# Copyright (c) 2021 leejoker
#
# This software is released under the MIT License.
# https://opensource.org/licenses/MIT

require_relative 'api'
require_relative 'base/base'

module Bilibili
  # Dynamic feed item for followed uploaders
  class FeedItem
    attr_reader :id, :type, :author, :mid, :pub_time, :bvid, :title, :desc

    def initialize(raw)
      modules = raw[:modules] || {}
      author = modules[:module_author] || {}
      dynamic = modules[:module_dynamic] || {}
      archive = dynamic.dig(:major, :archive) || {}
      @id = raw[:id_str].to_s
      @type = raw[:type].to_s
      @author = author[:name].to_s
      @mid = author[:mid]
      @pub_time = author[:pub_time].to_s
      @bvid = archive[:bvid].to_s
      @title = archive[:title].to_s
      @desc = (archive[:desc] || dynamic.dig(:desc, :text)).to_s
    end

    def to_h
      {
        id: @id,
        type: @type,
        author: @author,
        mid: @mid,
        pub_time: @pub_time,
        bvid: @bvid,
        title: @title,
        desc: @desc
      }
    end
  end

  # Fetch dynamic feed of followed uploaders
  class Feed < BilibiliBase
    TYPES = %w[all video pgc article].freeze

    def list(options = {})
      type = (options[:type] || 'video').to_s
      type = 'video' unless TYPES.include?(type)
      params = { type: type, page: (options[:page] || 1).to_i }
      params[:offset] = options[:offset].to_s unless options[:offset].to_s.empty?
      data = get_jsona_wbi(Api::Feed::ALL, params)
      return { items: [], offset: '', has_more: false } unless data.is_a?(Hash)

      items = Array(data[:items]).map { |raw| FeedItem.new(raw) }
      { items: items, offset: data[:offset].to_s, has_more: !!data[:has_more] }
    end
  end
end
