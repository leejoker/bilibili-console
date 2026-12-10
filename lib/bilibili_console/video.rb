# frozen_string_literal: true

# Copyright (c) 2021 leejoker
#
# This software is released under the MIT License.
# https://opensource.org/licenses/MIT

require_relative 'api'
require_relative 'config'
require_relative 'http/http'
require_relative 'stream_selector'
require_relative 'util/bilibili_utils'
require 'fileutils'
require 'open3'

# video module
module Bilibili
  include BiliHttp

  # video page list
  class PageInfo < BiliBliliRecordBase
    attr_accessor :cid, :page, :from, :part, :duration, :vid, :weblink
  end

  class VideoInfo < BiliBliliRecordBase
    attr_accessor :title, :pic, :owner, :videos
  end

  # bilibili video interfaces
  class Video < BilibiliBase
    # dash + hdr + 4k + dolby audio + dolby vision + 8k + av1
    DASH_FNVAL = 16 | 64 | 128 | 256 | 512 | 1024 | 2048

    def video_page_list(id)
      return nil if id.nil?

      url = "#{Api::Video::PAGE_LIST}?#{BilibiliUtils.get_id_search_param(id)}"
      datas = get_jsona(url)
      return nil if datas.nil?

      datas.map do |d|
        Bilibili::PageInfo.new(d)
      end
    end

    def get_video_url(id, cid, video_qn)
      qn = Config::VIDEO_QN[video_qn]
      url = "#{Api::Video::PLAY_URL}?#{BilibiliUtils.get_id_download_param(id)}&cid=#{cid}&qn=#{qn}&fnval=0&fnver=0&fourk=1"
      data = get_jsona(url)
      data[:durl]
    end

    # resolve concrete streams for one page. format 'dash' (default) asks for
    # separate audio/video tracks via the WBI playurl; 'flv' keeps the legacy
    # single-file durl. DASH falls back to durl when bilibili offers no dash.
    def get_play_streams(id, cid, video_qn, format: nil)
      format = stream_format(format)
      qn_id = Config::VIDEO_QN.fetch(video_qn.to_s, Config::VIDEO_QN['720'])
      if format == 'flv'
        durl = get_video_url(id, cid, video_qn.to_s)
        return StreamSelector.resolve({ durl: durl, quality: qn_id }, qn_id)
      end

      params = BilibiliUtils.id_params(id).merge(cid: cid, qn: qn_id, fnval: DASH_FNVAL, fnver: 0, fourk: 1)
      StreamSelector.resolve(get_jsona_wbi(Api::Video::WBI_PLAY_URL, params), qn_id, codec: @opt[:video_codec])
    end

    def get_video_info(id)
      url = "#{Api::Video::VIDEO_INFO}?bvid=#{id}"
      data = get_jsona(url)
      return nil if data.nil?

      Bilibili::VideoInfo.new(data)
    end

    # download (or resume) the video as a persisted task
    def download_video_by_id(id, options = {})
      task = store.find_open_by_bvid(id)
      if task
        refresh_urls(task)
      else
        task = build_task(id, options)
      end
      return nil if task.nil?

      DownloadTaskRunner.new(task, store, self, workers: options[:workers]).run
      save_extras(task, options) if task.done?
      task
    end

    def tasks
      store.all.sort_by { |task| -task.updated_at }
    end

    def find_task(id)
      store.find(id)
    end

    def retry_task(id, options = {})
      task = store.find(id)
      return nil if task.nil?

      task.segments.each { |segment| segment[:status] = 'pending' if segment[:status] == 'failed' }
      task.status = 'pending'
      task.error = ''
      refresh_urls(task)
      store.save(task)
      DownloadTaskRunner.new(task, store, self, workers: options[:workers]).run
      save_extras(task, options) if task.done?
      task
    end

    def cancel_task(id)
      task = store.find(id)
      return nil if task.nil?
      return task if task.done?

      task.status = 'canceling'
      store.save(task)
      task
    end

    def remove_task(id)
      store.delete(id)
    end

    # resolve playable url(s) for one page of the video; DASH yields a
    # separate audio_url that the player has to load alongside the video
    def play_url(id, options = {})
      page_list = video_page_list(id)
      return nil if page_list.nil? || page_list.empty?

      page = (options[:page] || 1).to_i
      info = page_list[page - 1]
      return nil if info.nil?

      qn = options[:qn] || @opt[:video_qn].to_s
      streams = get_play_streams(id, info.cid, qn, format: options[:format])
      base = { title: get_video_info(id)&.title.to_s, part: info.part.to_s, cid: info.cid, format: streams[:format],
               quality: streams[:quality], quality_label: StreamSelector.quality_label(streams[:quality]) }
      if streams[:format] == 'dash'
        if options[:audio_only] && streams[:audio]
          return base.merge(url: streams[:audio][:url].to_s, audio_url: nil, audio_only: true,
                            codec: streams[:audio][:codecs].to_s)
        end

        base.merge(url: streams[:video][:url].to_s, audio_url: streams[:audio]&.dig(:url),
                   codec: StreamSelector.codec_name(streams[:video][:codecid]),
                   width: streams[:video][:width], height: streams[:video][:height],
                   audio_only: !!options[:audio_only])
      else
        return nil if streams[:segments].empty?

        base.merge(url: streams[:segments].first[:url].to_s, audio_url: nil, audio_only: !!options[:audio_only])
      end
    end

    # directories under download_dir, biggest first
    def downloaded_items
      root = File.expand_path(@opt[:download_dir].to_s, __dir__)
      return [] unless Dir.exist?(root)

      Dir.children(root).filter_map do |entry|
        path = File.join(root, entry)
        next unless File.directory?(path)

        files = Dir.glob(File.join(path, '**', '*')).select { |file| File.file?(file) }
        id, title = entry.split('-', 2)
        { id: id.to_s, title: title.to_s, path: path, files: files.size,
          size: files.sum { |file| File.size(file) } }
      end.sort_by { |item| -item[:size] }
    end

    # remove downloaded directories matching id; returns the matched names.
    # without force nothing is deleted, so callers can show a preview.
    def remove_downloaded(id, force: false)
      root = File.expand_path(@opt[:download_dir].to_s, __dir__)
      return [] unless Dir.exist?(root) && !id.to_s.empty?

      matches = Dir.children(root).select do |entry|
        File.directory?(File.join(root, entry)) &&
          (entry == id.to_s || entry.start_with?("#{id}-"))
      end
      matches.each { |entry| FileUtils.rm_rf(File.join(root, entry)) } if force
      matches
    end

    private

    def page_slice(page_list, start_page, end_page, page)
      log_info = <<~LOG
        page list size: #{page_list.size}
        start page num: #{start_page}
        end   page num: #{end_page}
        order     page: #{page}
      LOG
      $log.info(log_info)
      if page.nil?
        start_page = start_page.to_i - 1
        if end_page.nil?
          page_list.slice(start_page, page_list.size - start_page)
        elsif start_page < end_page.to_i
          page_list.slice(start_page..(end_page.to_i - 1))
        else
          raise 'start should not less than or equals to end'
        end
      else
        [] << page_list[page.to_i - 1]
      end
    end

    def build_task(id, options = {})
      page_list = video_page_list(id)
      return nil if page_list.nil? || page_list.empty?

      info = get_video_info(id)
      return nil if info.nil?

      pages = page_slice(page_list, options[:start], options[:end], options[:page])
      qn = options[:qn] || @opt[:video_qn].to_s
      format = stream_format(options[:format])
      dir = "#{File.expand_path(@opt[:download_dir].to_s, __dir__)}/#{id}-#{safe_name(info.title)}/"
      resolved_format = nil
      audio_only = !!options[:audio_only]
      segments = pages.flat_map do |page|
        streams = get_play_streams(id, page.cid, qn, format: format)
        resolved_format ||= streams[:format]
        base = output_base(page, options[:rename], pages.size)
        if streams[:format] == 'dash'
          dash_segments(page, base, streams, audio_only: audio_only)
        else
          flv_segments(page, base, streams)
        end
      end
      task = DownloadTask.new(id: "#{id}-#{Time.now.strftime('%Y%m%d%H%M%S')}", bvid: id, format: resolved_format,
                              audio_only: audio_only, title: info.title.to_s, qn: qn, dir: dir, segments: segments)
      store.save(task)
      task
    end

    def output_base(page, rename, page_count)
      return safe_name(page.part) if rename.nil? || rename.to_s.empty?

      page_count > 1 ? "#{safe_name(rename)}_P#{page.page}" : safe_name(rename)
    end

    def dash_segments(page, base, streams, audio_only: false)
      tracks = audio_only && streams[:audio] ? [['audio', streams[:audio]]] : [['video', streams[:video]], ['audio', streams[:audio]]]
      tracks = tracks.select { |_, stream| stream }
      tracks.map do |kind, stream|
        { name: "#{base}.#{kind}.m4s", url: stream[:url].to_s, prefix: base, kind: kind, cid: page.cid,
          page: page.page, order: "#{page.page}#{kind == 'video' ? '01' : '02'}", status: 'pending', attempts: 0 }
      end
    end

    def flv_segments(page, base, streams)
      streams[:segments].map do |seg|
        order = seg[:order] < 10 ? "0#{seg[:order]}" : seg[:order].to_s
        { name: "#{base}_#{order}.flv", url: seg[:url].to_s, prefix: base, kind: 'flv', cid: page.cid,
          page: page.page, index: seg[:order], order: "#{page.page}#{order}", status: 'pending', attempts: 0,
          total_size: seg[:size].to_i }
      end
    end

    # CDN urls carry a deadline (~2h); re-resolve them before resuming a task.
    # Legacy tasks without cid/kind keep their stored urls.
    def refresh_urls(task)
      pending = task.pending_segments.select { |segment| segment[:cid].to_i.positive? && !segment[:kind].empty? }
      pending.group_by { |segment| segment[:cid] }.each do |cid, segments|
        streams = get_play_streams(task.bvid, cid, task.qn, format: task.format.empty? ? nil : task.format)
        segments.each { |segment| segment[:url] = refreshed_url(segment, streams) || segment[:url] }
      end
      store.save(task)
      task
    rescue StandardError => e
      $log&.warn("refresh urls for #{task.id} failed, keeping stored urls: #{e.message}")
      task
    end

    def refreshed_url(segment, streams)
      case segment[:kind]
      when 'video' then streams[:format] == 'dash' ? streams.dig(:video, :url) : nil
      when 'audio' then streams[:format] == 'dash' ? streams.dig(:audio, :url) : nil
      when 'flv'
        return nil unless streams[:format] == 'flv'

        streams[:segments].find { |seg| seg[:order] == segment[:index].to_i }&.dig(:url)
      end
    end

    def stream_format(requested)
      format = (requested || @opt[:stream_format]).to_s.downcase
      StreamSelector::FORMATS.include?(format) ? format : 'dash'
    end

    def save_extras(task, options)
      return unless options[:danmaku] || options[:subtitle]

      danmaku_client = options[:danmaku] ? Bilibili::Danmaku.new : nil
      subtitle_client = options[:subtitle] ? Bilibili::Subtitle.new : nil
      task.segments.group_by { |seg| seg[:prefix] }.each do |prefix, segs|
        cid = segs.first[:cid]
        next if cid.to_i <= 0

        if danmaku_client
          dest = File.join(task.dir, "#{prefix}.ass")
          danmaku_client.save(cid, dest, title: prefix)
          puts "已保存弹幕: #{dest}"
        end
        next unless subtitle_client

        dest = File.join(task.dir, "#{prefix}.srt")
        saved = subtitle_client.save_first(task.bvid, cid, dest)
        puts "已保存字幕: #{saved}" if saved
      end
    rescue StandardError => e
      $log&.warn("保存弹幕/字幕失败: #{e.message}")
    end

    def safe_name(name)
      name.to_s.gsub(%r{[/\\]}, '_').strip
    end

    def store
      @store ||= TaskStore.new(File.expand_path(@opt[:task_file].to_s, __dir__))
    end

    def download(url, user_agent, referer, cookie, dir, filename)
      file_path = "#{dir}#{filename}"
      puts "开始下载文件到： #{file_path}"
      $log.debug(<<~DOWNLOAD
        url:        #{url}
        user_agent: #{user_agent}
        referer:    #{referer}
        cookie:     #{cookie}
        dest:       #{file_path}
      DOWNLOAD
                )
      File.write(@opt[:cookie].to_s, cookie.to_s) unless File.exist?(@opt[:cookie].to_s)
      if @opt[:enable_aria2]
        aria2_download(url, user_agent, referer, dir, filename)
      else
        wget_download(url, user_agent, referer, file_path)
      end
    end

    def wget_proxy
      command = ''
      command += " -e http_proxy=\"http://#{@opt[:proxy]}\"" unless @opt[:proxy].nil?
      command += " -e https_proxy=\"https://#{@opt[:proxy]}\"" unless @opt[:proxy].nil?
      command
    end

    def aria2_proxy
      command = ''
      command += "--all-proxy=\"#{@opt[:proxy_type]}://#{@opt[:proxy]}\"" unless @opt[:proxy].nil?
      command
    end

    def wget_download(url, user_agent, referer, dest)
      command = "wget \"#{url}\" #{wget_proxy} --referer \"#{referer}\" " \
                "--user-agent \"#{user_agent}\" --load-cookie=\"#{@opt[:cookie]}\" --no-check-certificate "
      $log.debug("#{command} -c -O \"#{dest}\" -t 3")
      `#{command} -c -O "#{dest}" -t 3`
    end

    def aria2_download(url, user_agent, referer, dir, filename)
      command = "aria2c #{aria2_proxy} --referer=\"#{referer}\" --user-agent \"#{user_agent}\" " \
                "--load-cookies=\"#{@opt[:cookie]}\" -s #{@opt[:aria_thread_num]} --check-certificate=false \"#{url}\""
      $log.debug("#{command} -c -d \"#{dir}\" -o \"#{filename}\" --max-tries=3")
      command = "#{command} -c -d \"#{dir}\" -o \"#{filename}\" --max-tries=3 --file-allocation=none"

      Open3.popen3(command) do |_stdin, stdout, _stderr, _status|
        stdout.each_line do |line|
          puts line
        end
      end
    end
  end
end
