# frozen_string_literal: true

# Copyright (c) 2021 leejoker
#
# This software is released under the MIT License.
# https://opensource.org/licenses/MIT

require 'fileutils'
require 'json'
require_relative 'api'
require_relative 'base/base'
require_relative 'util/bilibili_utils'

module Bilibili
  # Fetch bilibili CC/AI subtitles and convert to SRT
  class Subtitle < BilibiliBase
    def list(id, cid)
      params = BilibiliUtils.id_params(id).merge(cid: cid)
      data = get_jsona_wbi(Api::Video::PLAYER_V2, params)
      return [] unless data.is_a?(Hash)

      Array(data.dig(:subtitle, :subtitles))
    end

    def pick(subtitles, lang: 'zh')
      return nil if subtitles.nil? || subtitles.empty?

      subtitles.find { |sub| sub[:lan].to_s.downcase.include?(lang.to_s.downcase) } || subtitles.first
    end

    def fetch_srt(sub_url)
      url = sub_url.to_s
      url = "https:#{url}" if url.start_with?('//')
      raw = @client.get(@client.api_http, url)
      payload = JSON.parse(raw, symbolize_names: true)
      self.class.json_to_srt(payload)
    end

    def save_first(id, cid, dest_path, lang: 'zh')
      sub = pick(list(id, cid), lang: lang)
      return nil if sub.nil? || sub[:subtitle_url].to_s.empty?

      srt = fetch_srt(sub[:subtitle_url])
      FileUtils.mkdir_p(File.dirname(dest_path))
      File.write(dest_path, srt)
      dest_path
    end

    def self.json_to_srt(payload)
      body = Array(payload[:body])
      blocks = body.each_with_index.map do |entry, idx|
        start_ts = format_srt_time(entry[:from].to_f)
        end_ts = format_srt_time(entry[:to].to_f)
        "#{idx + 1}\n#{start_ts} --> #{end_ts}\n#{entry[:content].to_s.strip}"
      end
      blocks.empty? ? '' : "#{blocks.join("\n\n")}\n"
    end

    def self.format_srt_time(seconds)
      total_ms = [(seconds * 1000).round, 0].max
      ms = total_ms % 1000
      total_s = total_ms / 1000
      s = total_s % 60
      total_m = total_s / 60
      m = total_m % 60
      h = total_m / 60
      format('%02d:%02d:%02d,%03d', h, m, s, ms)
    end
  end
end
