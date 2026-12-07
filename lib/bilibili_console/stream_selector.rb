# frozen_string_literal: true

# Copyright (c) 2021 leejoker
#
# This software is released under the MIT License.
# https://opensource.org/licenses/MIT

require 'uri'

module Bilibili
  # picks concrete streams out of a playurl payload (DASH or legacy durl)
  module StreamSelector
    FORMATS = %w[dash flv].freeze
    CODECS = { 'avc' => 7, 'hevc' => 12, 'av1' => 13 }.freeze
    # most compatible first; used when the preferred codec is missing
    CODEC_FALLBACK = [7, 12, 13].freeze
    QUALITY_LABELS = {
      6 => '240P', 16 => '360P', 32 => '480P', 64 => '720P', 74 => '720P60', 80 => '1080P',
      112 => '1080P+', 116 => '1080P60', 120 => '4K', 125 => 'HDR', 126 => 'Dolby Vision', 127 => '8K'
    }.freeze
    # P2P / PCDN and Akamai mirror hosts that frequently reject non-browser clients (mpv/ffmpeg) with 403
    UNSTABLE_HOST = /mcdn\.bilivideo|szbdyd\.com|akamaized\.net/

    module_function

    # playurl data -> { format: 'dash', video: {...}, audio: {...} | nil, quality: }
    #              or { format: 'flv', segments: [...], quality: }
    def resolve(data, qn_id, codec: 'avc')
      raise BiliHttp::ApiError, 'playurl 返回为空' unless data.is_a?(Hash)

      dash = data[:dash]
      if dash.is_a?(Hash) && !Array(dash[:video]).empty?
        video = select_video(dash[:video], qn_id, codec: codec)
        audio = select_audio(dash)
        return { format: 'dash', quality: video[:id], video: stream_info(video), audio: audio && stream_info(audio) }
      end

      durl = Array(data[:durl])
      raise BiliHttp::ApiError, 'playurl 既没有 dash 也没有 durl 流' if durl.empty?

      segments = durl.map { |item| { order: item[:order].to_i, url: pick_url(item), size: item[:size].to_i } }
      { format: 'flv', quality: data[:quality], segments: segments }
    end

    # exact quality when available, otherwise the best one not above it,
    # otherwise the lowest offered; then the preferred codec within that quality
    def select_video(videos, qn_id, codec: 'avc')
      ids = videos.map { |video| video[:id].to_i }.uniq
      target = qn_id.to_i
      chosen = if ids.include?(target)
                 target
               else
                 ids.select { |id| id <= target }.max || ids.min
               end
      candidates = videos.select { |video| video[:id].to_i == chosen }
      preferred = CODECS.fetch(codec.to_s, CODECS['avc'])
      candidates.find { |video| video[:codecid].to_i == preferred } ||
        candidates.min_by { |video| CODEC_FALLBACK.index(video[:codecid].to_i) || CODEC_FALLBACK.size }
    end

    # highest bitrate among regular / dolby / flac tracks
    def select_audio(dash)
      tracks = Array(dash[:audio])
      tracks += Array(dash.dig(:dolby, :audio)) if dash[:dolby].is_a?(Hash)
      flac = dash.dig(:flac, :audio) if dash[:flac].is_a?(Hash)
      tracks << flac if flac.is_a?(Hash)
      tracks.max_by { |track| track[:bandwidth].to_i }
    end

    def stream_info(stream)
      {
        id: stream[:id], url: pick_url(stream), codecid: stream[:codecid], codecs: stream[:codecs],
        bandwidth: stream[:bandwidth], width: stream[:width], height: stream[:height]
      }
    end

    # primary url unless it points at an unstable PCDN host and a backup exists
    def pick_url(stream)
      urls = [stream[:base_url], stream[:baseUrl], stream[:url]].compact
      urls += Array(stream[:backup_url]) + Array(stream[:backupUrl])
      urls = urls.map(&:to_s).reject(&:empty?).uniq
      urls.find { |url| !UNSTABLE_HOST.match?(host_of(url)) } || urls.first
    end

    def host_of(url)
      URI.parse(url).host.to_s
    rescue URI::InvalidURIError
      ''
    end

    def quality_label(id)
      QUALITY_LABELS.fetch(id.to_i, id.to_s)
    end

    def codec_name(codecid)
      CODECS.key(codecid.to_i) || codecid.to_s
    end
  end
end
