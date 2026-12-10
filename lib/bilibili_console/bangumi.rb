# frozen_string_literal: true

# Copyright (c) 2021 leejoker
#
# This software is released under the MIT License.
# https://opensource.org/licenses/MIT

require_relative 'api'
require_relative 'base/base'
require_relative 'config'
require_relative 'stream_selector'

module Bilibili
  # Bangumi / PGC season & episode resolver (epXXX / ssXXX)
  class Bangumi < BilibiliBase
    DASH_FNVAL = 16 | 64 | 128 | 256 | 512 | 1024 | 2048

    def self.parse_id(raw)
      text = raw.to_s.strip
      return { ep_id: Regexp.last_match(1).to_i } if text =~ /\Aep(\d+)\z/i
      return { season_id: Regexp.last_match(1).to_i } if text =~ /\Ass(\d+)\z/i

      nil
    end

    def season_info(id)
      parsed = self.class.parse_id(id)
      raise ArgumentError, "无效的番剧 ID（需要 epXXX 或 ssXXX）: #{id}" if parsed.nil?

      query = parsed[:ep_id] ? "ep_id=#{parsed[:ep_id]}" : "season_id=#{parsed[:season_id]}"
      data = get_jsona("#{Api::Bangumi::SEASON}?#{query}")
      raise BiliHttp::ApiError, "未找到番剧信息: #{id}" unless data.is_a?(Hash)

      episodes = Array(data[:episodes]).map do |ep|
        {
          ep_id: ep[:id],
          cid: ep[:cid],
          bvid: ep[:bvid].to_s,
          title: ep[:title].to_s,
          long_title: ep[:long_title].to_s,
          badge: ep[:badge].to_s
        }
      end
      {
        season_id: data[:season_id],
        title: data[:title].to_s,
        evaluate: data[:evaluate].to_s,
        total: data[:total].to_i,
        episodes: episodes,
        target_ep_id: parsed[:ep_id]
      }
    end

    def play_url(id, options = {})
      season = season_info(id)
      episodes = season[:episodes]
      return nil if episodes.empty?

      ep = pick_episode(episodes, season[:target_ep_id], options[:page])
      return nil if ep.nil?

      qn = options[:qn] || @opt[:video_qn].to_s
      qn_id = Config::VIDEO_QN.fetch(qn.to_s, Config::VIDEO_QN['720'])
      fnval = options[:format].to_s.downcase == 'flv' ? 0 : DASH_FNVAL
      url = "#{Api::Bangumi::PLAY_URL}?ep_id=#{ep[:ep_id]}&cid=#{ep[:cid]}&qn=#{qn_id}&fnval=#{fnval}&fnver=0&fourk=1"
      data = get_jsona(url)
      streams = StreamSelector.resolve(data, qn_id, codec: @opt[:video_codec])
      build_play_result(season, ep, streams, audio_only: !!options[:audio_only])
    end

    private

    def pick_episode(episodes, target_ep_id, page)
      if page
        episodes[page.to_i - 1]
      elsif target_ep_id
        episodes.find { |ep| ep[:ep_id].to_i == target_ep_id } || episodes.first
      else
        episodes.first
      end
    end

    def build_play_result(season, ep, streams, audio_only: false)
      part = ep[:long_title].empty? ? "第#{ep[:title]}话" : "#{ep[:title]} #{ep[:long_title]}"
      base = {
        title: season[:title],
        part: part,
        ep_id: ep[:ep_id],
        cid: ep[:cid],
        bvid: ep[:bvid],
        format: streams[:format],
        quality: streams[:quality],
        quality_label: StreamSelector.quality_label(streams[:quality]),
        audio_only: audio_only
      }
      if streams[:format] == 'dash'
        return base.merge(url: streams[:audio][:url].to_s, audio_url: nil, codec: streams[:audio][:codecs].to_s) if audio_only && streams[:audio]

        base.merge(url: streams[:video][:url].to_s, audio_url: streams[:audio]&.dig(:url),
                   codec: StreamSelector.codec_name(streams[:video][:codecid]),
                   width: streams[:video][:width], height: streams[:video][:height])
      else
        base.merge(url: streams[:segments].first&.dig(:url).to_s, audio_url: nil)
      end
    end
  end
end
