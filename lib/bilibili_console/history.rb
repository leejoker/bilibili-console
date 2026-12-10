# frozen_string_literal: true

# Copyright (c) 2021 leejoker
#
# This software is released under the MIT License.
# https://opensource.org/licenses/MIT

require_relative 'base/base'
require_relative 'api'
require_relative 'util/bilibili_utils'
require 'time'

# watch history module
module Bilibili
  include BiliHttp

  # one watch history record
  class HistoryItem
    attr_reader :title, :bvid, :cid, :page, :part, :author_name, :author_mid,
                :progress, :duration, :view_at, :business, :uri

    def initialize(raw)
      history = raw[:history] || {}
      @title = raw[:title].to_s
      @bvid = history[:bvid].to_s
      @cid = history[:cid]
      @page = history[:page]
      @part = history[:part].to_s
      @author_name = raw[:author_name].to_s
      @author_mid = raw[:author_mid]
      @progress = raw[:progress].to_i
      @duration = raw[:duration].to_i
      @view_at = raw[:view_at].to_i
      @business = raw[:business].to_s
      @uri = raw[:uri].to_s
    end

    def viewed_at
      Time.at(@view_at).localtime.strftime('%Y-%m-%d %H:%M:%S')
    end

    def progress_percent
      return 0 if @duration.zero?

      ((@progress.to_f / @duration) * 100).round(1)
    end

    def to_h
      {
        bvid: @bvid,
        title: @title,
        author_name: @author_name,
        author_mid: @author_mid,
        cid: @cid,
        page: @page,
        part: @part,
        progress: @progress,
        duration: @duration,
        progress_percent: progress_percent,
        viewed_at: viewed_at,
        business: @business,
        uri: @uri
      }
    end
  end

  # bilibili watch history interfaces
  class History < BilibiliBase
    DEFAULT_COUNT = 20

    def list(options = {})
      count = [(options[:count] || DEFAULT_COUNT).to_i, 1].max
      page = [(options[:page] || 1).to_i, 1].max
      cursor = { max: 0, view_at: 0, business: '' }
      items = []

      page.times do
        data = fetch(cursor, count)
        return [] if data.nil?

        rows = data[:list]
        return [] if rows.nil? || rows.empty?

        items = rows.map { |row| HistoryItem.new(row) }
        cursor = data[:cursor] || cursor
      end

      items
    end

    def report(id, progress:, cid: nil)
      aid, resolved_cid = resolve_aid_and_cid(id, cid)
      params = {
        aid: aid,
        cid: resolved_cid,
        progress: [progress.to_i, 0].max,
        csrf: csrf_token
      }
      post_form_jsona(Api::History::REPORT, {}, params)
    end

    private

    def resolve_aid_and_cid(id, cid)
      raw = id.to_s.strip
      raise ArgumentError, '缺少视频 ID（BV / av / aid）' if raw.empty?

      if raw.start_with?('BV')
        info = get_jsona("#{Api::Video::VIDEO_INFO}?bvid=#{raw}")
        aid = info.is_a?(Hash) ? info[:aid] : nil
        resolved_cid = cid || (info.is_a?(Hash) ? info[:cid] : nil)
        raise BiliHttp::ApiError, "无法解析视频 #{raw} 的 aid/cid" if aid.nil? || resolved_cid.nil?

        return [aid.to_s, resolved_cid.to_s]
      end

      aid = raw.start_with?('av') ? BilibiliUtils.get_av_code(raw) : raw
      raise ArgumentError, '使用 av/aid 上报进度时请提供 cid' if cid.to_s.empty?

      [aid.to_s, cid.to_s]
    end

    def fetch(cursor, count)
      query = "ps=#{count}"
      query += "&max=#{cursor[:max]}" if cursor[:max].to_i.positive?
      query += "&view_at=#{cursor[:view_at]}" if cursor[:view_at].to_i.positive?
      query += "&business=#{cursor[:business]}" unless cursor[:business].to_s.empty?
      get_jsona("#{Api::History::CURSOR}?#{query}")
    end
  end
end
