# frozen_string_literal: true

# Copyright (c) 2021 leejoker
#
# This software is released under the MIT License.
# https://opensource.org/licenses/MIT

require_relative 'api'
require_relative 'base/base'
require_relative 'util/bilibili_utils'

module Bilibili
  # One watch-later (toview) entry
  class ToviewItem
    attr_reader :aid, :bvid, :title, :owner_name, :duration, :progress, :cid

    def initialize(raw)
      @aid = raw[:aid]
      @bvid = raw[:bvid].to_s
      @title = raw[:title].to_s
      @owner_name = raw.dig(:owner, :name).to_s
      @duration = raw[:duration].to_i
      @progress = raw[:progress].to_i
      @cid = raw[:cid]
    end

    def to_h
      {
        aid: @aid,
        bvid: @bvid,
        title: @title,
        owner: @owner_name,
        duration: @duration,
        progress: @progress,
        cid: @cid
      }
    end
  end

  # Watch-later (toview) list management
  class Toview < BilibiliBase
    def list
      data = get_jsona(Api::Toview::LIST)
      return [] unless data.is_a?(Hash)

      Array(data[:list]).map { |raw| ToviewItem.new(raw) }
    end

    def add(id)
      params = BilibiliUtils.id_params(id).merge(csrf: csrf_token)
      raise ArgumentError, "无效的视频 ID: #{id}" if params[:bvid].nil? && params[:avid].nil?

      params[:aid] = params.delete(:avid) if params.key?(:avid)
      post_form_jsona(Api::Toview::ADD, {}, params)
    end

    def remove(aid: nil, viewed: false)
      params = { csrf: csrf_token }
      if viewed
        params[:viewed] = 'true'
      elsif !aid.to_s.empty?
        params[:aid] = aid.to_s
      else
        raise ArgumentError, '请提供 aid 或使用 --viewed 删除已观看条目'
      end
      post_form_jsona(Api::Toview::DEL, {}, params)
    end

    def clear
      post_form_jsona(Api::Toview::CLEAR, {}, { csrf: csrf_token })
    end
  end
end
