# frozen_string_literal: true

# Copyright (c) 2021 leejoker
#
# This software is released under the MIT License.
# https://opensource.org/licenses/MIT

require 'digest'
require 'fileutils'
require 'json'

module Bilibili
  # WBI request signing used by bilibili web endpoints under /wbi/.
  # Keys come from the nav endpoint (data.wbi_img) and rotate roughly daily.
  module Wbi
    MIXIN_KEY_ENC_TAB = [
      46, 47, 18, 2, 53, 8, 23, 32, 15, 50, 10, 31, 58, 3, 45, 35, 27, 43, 5, 49,
      33, 9, 42, 19, 29, 28, 14, 39, 12, 38, 41, 13, 37, 48, 7, 16, 24, 55, 40,
      61, 26, 17, 0, 1, 60, 51, 30, 4, 22, 25, 54, 21, 56, 59, 6, 63, 57, 62, 11,
      36, 20, 34, 44, 52
    ].freeze
    # keys older than this are refreshed before signing
    CACHE_TTL = 6 * 60 * 60
    FILTERED_CHARS = /[!'()*]/

    class << self
      def mixin_key(img_key, sub_key)
        raw = "#{img_key}#{sub_key}"
        MIXIN_KEY_ENC_TAB.map { |index| raw[index] }.join[0, 32]
      end

      # returns a new params hash with wts and w_rid added
      def sign(params, img_key, sub_key, wts: Time.now.to_i)
        signed = params.transform_keys(&:to_s).merge('wts' => wts.to_s)
        query = encode_query(signed)
        signed.merge('w_rid' => Digest::MD5.hexdigest(query + mixin_key(img_key, sub_key)))
      end

      # sorted, filtered, encodeURIComponent-style query string
      def encode_query(params)
        params.transform_keys(&:to_s).sort.map do |key, value|
          "#{escape(key)}=#{escape(value.to_s.gsub(FILTERED_CHARS, ''))}"
        end.join('&')
      end

      # https://i0.hdslb.com/bfs/wbi/7cd0849...077c.png -> 7cd0849...077c
      def key_from_url(url)
        File.basename(url.to_s, '.*')
      end

      def escape(value)
        value.to_s.b.gsub(/[^A-Za-z0-9\-_.~]/n) { |char| format('%%%02X', char.ord) }
      end
    end

    # file-backed cache of the current img/sub keys
    class KeyCache
      def initialize(path, clock: -> { Time.now.to_i })
        @path = path.to_s
        @clock = clock
      end

      def read
        return nil if @path.empty? || !File.exist?(@path)

        data = JSON.parse(File.read(@path), symbolize_names: true)
        return nil if data[:img_key].to_s.empty? || data[:sub_key].to_s.empty?
        return nil if @clock.call - data[:fetched_at].to_i > CACHE_TTL

        data
      rescue JSON::ParserError, SystemCallError
        nil
      end

      def write(img_key, sub_key)
        return if @path.empty?

        FileUtils.mkdir_p(File.dirname(@path))
        File.write(@path, JSON.generate(img_key: img_key, sub_key: sub_key, fetched_at: @clock.call))
      rescue SystemCallError => e
        $log&.warn("wbi key cache write failed: #{e.message}")
      end

      def clear
        File.delete(@path) if !@path.empty? && File.exist?(@path)
      rescue SystemCallError
        nil
      end
    end
  end
end
