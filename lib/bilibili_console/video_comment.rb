# frozen_string_literal: true

# Copyright (c) 2021 leejoker
#
# This software is released under the MIT License.
# https://opensource.org/licenses/MIT

require 'fileutils'
require_relative 'api'
require_relative 'base/base'
require_relative 'base/record_base'
require_relative 'constants/comment_type'
require_relative 'util/bilibili_utils'

# bilibili video comments
module Bilibili
  include BiliHttp

  # cursor data
  class Cursor < BiliBliliRecordBase
    attr_accessor :all_count, :is_begin, :prev, :next, :is_end, :mode, :show_type, :support_mode, :name
  end

  # comment reply
  class CommentReply < BiliBliliRecordBase
    attr_accessor :rpid, :oid, :type, :mid, :root, :ctime
    attr_reader :member, :content

    def member=(json)
      return if json.nil?

      @member = {
        mid: json[:mid],
        uname: json[:uname],
        avatar: json[:avatar],
        level_info: json[:level_info][:current_level]
      }
    end

    def content=(json)
      return if json.nil?

      @content = {
        message: json[:message],
        pictures: json[:pictures]
      }
    end

    def to_h
      {
        rpid: @rpid,
        oid: @oid,
        type: @type,
        mid: @mid,
        root: @root,
        ctime: @ctime,
        member: @member,
        content: @content
      }
    end
  end

  # comment response data
  class CommentPage < BiliBliliRecordBase
    attr_accessor :cursor, :notice, :top, :top_replies, :lottery_card, :folder, :upper, :show_bvid
    attr_reader :hots, :replies

    def hots=(json)
      data = []
      if !json.nil? && !json.empty?
        json.each do |hot|
          data << CommentReply.new(hot)
        end
      end
      @hots = data
    end

    def replies=(json)
      data = []
      if !json.nil? && !json.empty?
        json.each do |reply|
          data << CommentReply.new(reply)
        end
      end
      @replies = data
    end
  end

  # comment class
  class Comment < BilibiliBase
    # get comment list (main list or sub-replies when :root is given)
    def comment_list(options)
      return nil if options.nil?

      type = options[:type] || Constants::COMMENT_TYPE[:video]
      oid = resolve_oid(options[:oid], type: type)
      url = if options[:root]
              "#{Api::Comment::COMMENT_REPLY}?#{get_sub_reply_param(type, oid, options[:root], options[:page], options[:size])}"
            else
              "#{Api::Comment::COMMENT_LAZY}?#{get_comment_list_param(type, oid, options[:mode], options[:page], options[:size])}"
            end

      data = get_jsona(url)
      return nil if data.nil?

      comment_page = CommentPage.new(data)
      if options[:pic]
        download_comment_pics(oid, comment_page)
      else
        comment_page
      end
    end

    def add(id, message, root: nil, parent: nil, type: Constants::COMMENT_TYPE[:video])
      text = message.to_s.strip
      raise ArgumentError, '评论内容不能为空' if text.empty?

      oid = resolve_oid(id, type: type)
      params = {
        type: type,
        oid: oid,
        message: text,
        plat: 1,
        csrf: csrf_token
      }
      params[:root] = root.to_s unless root.nil? || root.to_s.empty?
      params[:parent] = parent.to_s unless parent.nil? || parent.to_s.empty?
      params[:parent] ||= params[:root] if params[:root]
      post_form_jsona(Api::Comment::COMMENT_ADD, {}, params)
    end

    def like(id, rpid, undo: false, type: Constants::COMMENT_TYPE[:video])
      raise ArgumentError, '缺少评论 rpid' if rpid.to_s.strip.empty?

      oid = resolve_oid(id, type: type)
      params = {
        type: type,
        oid: oid,
        rpid: rpid.to_s,
        action: undo ? 0 : 1,
        csrf: csrf_token
      }
      post_form_jsona(Api::Comment::COMMENT_ACTION, {}, params)
    end

    def delete(id, rpid, type: Constants::COMMENT_TYPE[:video])
      raise ArgumentError, '缺少评论 rpid' if rpid.to_s.strip.empty?

      oid = resolve_oid(id, type: type)
      params = {
        type: type,
        oid: oid,
        rpid: rpid.to_s,
        csrf: csrf_token
      }
      post_form_jsona(Api::Comment::COMMENT_DEL, {}, params)
    end

    def resolve_oid(id, type: Constants::COMMENT_TYPE[:video])
      raw = id.to_s.strip
      raise ArgumentError, '缺少目标 ID（BV / av / oid）' if raw.empty?
      return raw if raw.match?(/\A\d+\z/)
      return BilibiliUtils.get_av_code(raw) if raw.start_with?('av')

      if raw.start_with?('BV') && type.to_i == Constants::COMMENT_TYPE[:video]
        info = get_jsona("#{Api::Video::VIDEO_INFO}?bvid=#{raw}")
        aid = info.is_a?(Hash) ? info[:aid] : nil
        raise BiliHttp::ApiError, "无法解析视频 #{raw} 的 aid" if aid.nil?

        return aid.to_s
      end

      raw
    end

    private

    def download_comment_pics(oid, comment_page)
      comment_data = []
      comment_data += comment_page.hots unless comment_page.hots.nil? || comment_page.hots.empty?
      comment_data += comment_page.replies unless comment_page.replies.nil? || comment_page.replies.empty?

      comment_data.each do |c|
        next if c.content[:pictures].nil?

        c.content[:pictures].each do |pic|
          url = pic[:img_src]
          $log.debug("oid: #{oid}, url: #{url}")
          comment_pic_save(oid, url)
        end
      end
    end

    def get_comment_list_param(type, oid, mode = 3, page = 0, size = 10)
      url = "type=#{type}&oid=#{oid}"
      url.concat("&mode=#{mode}") unless mode.nil?
      url.concat("&next=#{page}") unless page.nil?
      url.concat("&ps=#{size}") unless size.nil?

      url
    end

    def get_sub_reply_param(type, oid, root, page = 1, size = 10)
      url = "type=#{type}&oid=#{oid}&root=#{root}"
      url.concat("&pn=#{page || 1}")
      url.concat("&ps=#{size}") unless size.nil?

      url
    end

    def comment_pic_save(bv, url)
      return if bv.nil? || url.nil?

      array = url.split('/')
      uri = URI(url)
      dir = "#{@opt[:video_pic_dir]}/comment_picture/#{bv}"
      FileUtils.mkdir_p(dir) unless Dir.exist?(dir)

      puts "Download #{array.last} to #{dir}/#{array.last}"
      http = BiliHttp::BiliHttpClient.new(443, true, BilibiliBase.proxy)
      request = {
        path: uri,
        save_data: "#{dir}/#{array.last}",
        headers: BiliHttp.headers
      }
      http.get_stream(request)
    end
  end
end
