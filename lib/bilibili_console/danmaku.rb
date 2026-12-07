# frozen_string_literal: true

# Copyright (c) 2021 leejoker
#
# This software is released under the MIT License.
# https://opensource.org/licenses/MIT

require 'fileutils'
require 'nokogiri'
require 'zlib'
require_relative 'api'
require_relative 'base/base'

module Bilibili
  # Fetch bilibili XML danmaku and convert to ASS subtitles
  class Danmaku < BilibiliBase
    WIDTH = 1920
    HEIGHT = 1080
    FONT_SIZE = 38
    SCROLL_DURATION = 10.0
    FIXED_DURATION = 4.0

    def fetch_xml(cid)
      url = "#{Api::Video::DANMAKU_XML}?oid=#{cid}"
      # list.so returns raw deflate with Content-Encoding: deflate, which trips Net::HTTP's auto-inflater
      raw = @client.get(@client.api_http, url, { 'Accept-Encoding' => 'identity' })
      decompress(raw)
    end

    def save(cid, dest_path, format: 'ass', title: 'Bilibili Danmaku')
      xml = fetch_xml(cid)
      content = format.to_s.downcase == 'xml' ? xml : self.class.xml_to_ass(xml, title: title)
      FileUtils.mkdir_p(File.dirname(dest_path))
      File.write(dest_path, content)
      dest_path
    end

    def self.xml_to_ass(xml, title: 'Bilibili Danmaku', width: WIDTH, height: HEIGHT)
      doc = Nokogiri::XML(xml.to_s)
      items = parse_items(doc)
      lines = [ass_header(title, width, height)]
      tracks = {}
      max_tracks = [(height / (FONT_SIZE + 8)).to_i, 1].max

      items.each do |item|
        track = pick_track(tracks, item[:time], max_tracks)
        y = (track * (FONT_SIZE + 6)) + 16
        lines << format_dialogue(item, y, width, height)
      end
      "#{lines.join("\n")}\n"
    end

    class << self
      private

      def parse_items(doc)
        doc.xpath('//d').filter_map do |node|
          parts = node['p'].to_s.split(',')
          next if parts.size < 4

          text = node.text.to_s.strip
          next if text.empty?

          {
            time: parts[0].to_f,
            mode: parts[1].to_i,
            color: parts[3].to_i,
            text: text
          }
        end.sort_by { |item| item[:time] }
      end

      def pick_track(tracks, start_time, max_tracks)
        max_tracks.times do |idx|
          next if tracks[idx] && tracks[idx] > start_time

          tracks[idx] = start_time + 2.0
          return idx
        end
        idx = (start_time.to_i % max_tracks)
        tracks[idx] = start_time + 2.0
        idx
      end

      def format_dialogue(item, y, width, height)
        start_s = format_ass_time(item[:time])
        duration = [4, 5].include?(item[:mode]) ? FIXED_DURATION : SCROLL_DURATION
        end_s = format_ass_time(item[:time] + duration)
        color_tag = "\\c#{bgr_hex(item[:color])}"
        effect = case item[:mode]
                 when 4 then "\\an2\\pos(#{width / 2},#{height - y})"
                 when 5 then "\\an8\\pos(#{width / 2},#{y})"
                 else
                   est_w = item[:text].length * (FONT_SIZE * 0.6)
                   "\\move(#{width + (est_w / 2).to_i},#{y},-#{(est_w / 2).to_i},#{y})"
                 end
        escaped = item[:text].gsub('{', '｛').gsub('}', '｝').gsub("\n", '\\N')
        "Dialogue: 0,#{start_s},#{end_s},Danmaku,,0,0,0,,{#{effect}#{color_tag}}#{escaped}"
      end

      def bgr_hex(rgb)
        r = (rgb >> 16) & 0xff
        g = (rgb >> 8) & 0xff
        b = rgb & 0xff
        format('&H%02X%02X%02X&', b, g, r)
      end

      def format_ass_time(seconds)
        total_cs = [(seconds * 100).round, 0].max
        cs = total_cs % 100
        total_s = total_cs / 100
        s = total_s % 60
        total_m = total_s / 60
        m = total_m % 60
        h = total_m / 60
        format('%d:%02d:%02d.%02d', h, m, s, cs)
      end

      def ass_header(title, width, height)
        <<~ASS.chomp
          [Script Info]
          Title: #{title}
          ScriptType: v4.00+
          PlayResX: #{width}
          PlayResY: #{height}

          [V4+ Styles]
          Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
          Style: Danmaku,Sans,#{FONT_SIZE},&H00FFFFFF,&H00FFFFFF,&H00000000,&H00000000,1,0,0,0,100,100,0,0,1,1.5,0,7,0,0,0,1

          [Events]
          Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
        ASS
      end
    end

    private

    def decompress(raw)
      return raw.to_s.dup.force_encoding('UTF-8') if raw.to_s.lstrip.start_with?('<')

      Zlib::Inflate.new(-Zlib::MAX_WBITS).inflate(raw).force_encoding('UTF-8')
    rescue Zlib::DataError
      Zlib::Inflate.inflate(raw).force_encoding('UTF-8')
    end
  end
end
