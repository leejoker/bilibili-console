# frozen_string_literal: true

require_relative 'bilibili_console/base/base'
require_relative 'bilibili_console/base/record_base'
require_relative 'bilibili_console/bangumi'
require_relative 'bilibili_console/danmaku'
require_relative 'bilibili_console/download_task'
require_relative 'bilibili_console/fav'
require_relative 'bilibili_console/feed'
require_relative 'bilibili_console/history'
require_relative 'bilibili_console/http/http'
require_relative 'bilibili_console/interact'
require_relative 'bilibili_console/util/doctor_utils'
require_relative 'bilibili_console/local_player'
require_relative 'bilibili_console/login'
require_relative 'bilibili_console/manga'
require_relative 'bilibili_console/saucenao'
require_relative 'bilibili_console/search'
require_relative 'bilibili_console/subtitle'
require_relative 'bilibili_console/toview'
require_relative 'bilibili_console/tui'
require_relative 'bilibili_console/video'
require_relative 'bilibili_console/video_comment'

module Bilibili
  # bilibili console main class
  class BilibiliConsole
    attr_accessor :user, :login, :fav, :video

    def do_login
      @login = Bilibili::Login.new
      @login.login
    end

    def login_user_info
      @login = Bilibili::Login.new if @login.nil?
      @login.login_user_info
    end

    def user_fav_list
      @fav = Bilibili::Fav.new if @fav.nil?
      @user = login_user_info if @user.nil?
      @fav.list_user_fav_video(@user)
    end

    def list_fav_video(options)
      @fav = Bilibili::Fav.new if @fav.nil?
      @fav.list_fav_video(options)
    end

    def download_video(id, options)
      @video = Bilibili::Video.new if @video.nil?
      @video.download_video_by_id(id, options)
    end

    def download_tasks
      Bilibili::Video.new.tasks
    end

    def find_download_task(id)
      Bilibili::Video.new.find_task(id)
    end

    def retry_download_task(id, options)
      Bilibili::Video.new.retry_task(id, options)
    end

    def cancel_download_task(id)
      Bilibili::Video.new.cancel_task(id)
    end

    def remove_download_task(id)
      Bilibili::Video.new.remove_task(id)
    end

    def manga_checkin
      manga = Bilibili::Manga.new
      manga.check_in
    end

    def manga_checkin_info
      manga = Bilibili::Manga.new
      manga.check_in_info
    end

    def search_keyword(options)
      search = Bilibili::Search.new
      search.search(options)
    end

    def video_comments(options)
      comment = Bilibili::Comment.new
      comment.comment_list(options)
    end

    def add_comment(id, message, root: nil, parent: nil)
      Bilibili::Comment.new.add(id, message, root: root, parent: parent)
    end

    def like_comment(id, rpid, undo: false)
      Bilibili::Comment.new.like(id, rpid, undo: undo)
    end

    def delete_comment(id, rpid)
      Bilibili::Comment.new.delete(id, rpid)
    end

    def doctor(options = {})
      base = BilibiliBase.new
      if options[:install]
        Bilibili::Doctor.check_wget unless base.opt[:enable_aria2]
        Bilibili::Doctor.check_aria2 if base.opt[:enable_aria2]
      else
        Bilibili::Doctor.diagnose(base.opt)
      end
    end

    def history(options)
      Bilibili::History.new.list(options)
    end

    def report_history(id, progress:, cid: nil)
      Bilibili::History.new.report(id, progress: progress, cid: cid)
    end

    # DASH needs a player that can load a separate audio track (mpv/vlc);
    # other players / browsers get the single-file flv stream instead
    def play(id, options)
      player_cmd = options[:player].to_s.strip
      player_cmd = config.options[:player] if player_cmd.empty?
      player = Bilibili::LocalPlayer.new(player_cmd, proxy: proxy)
      format = options[:format]
      format ||= 'flv' if !options[:no_launch] && player.command && !player.dash_capable?

      info = if Bilibili::Bangumi.parse_id(id)
               Bilibili::Bangumi.new.play_url(id, options.merge(format: format))
             else
               Bilibili::Video.new.play_url(id, options.merge(format: format))
             end
      return nil if info.nil?

      sub_files = options[:audio_only] ? [] : prepare_sub_files(id, info, options)
      info[:sub_files] = sub_files unless sub_files.empty?
      return info if options[:no_launch]

      progress_cb = build_progress_reporter(id, info, options)
      player.play(info[:url], title: info[:title], audio_url: info[:audio_url], sub_files: sub_files,
                              audio_only: !!options[:audio_only], on_progress: progress_cb)
      info
    end

    def feed(options = {})
      Bilibili::Feed.new.list(options)
    end

    def toview_list
      Bilibili::Toview.new.list
    end

    def toview_add(id)
      Bilibili::Toview.new.add(id)
    end

    def toview_remove(aid: nil, viewed: false)
      Bilibili::Toview.new.remove(aid: aid, viewed: viewed)
    end

    def toview_clear
      Bilibili::Toview.new.clear
    end

    def bangumi_info(id)
      Bilibili::Bangumi.new.season_info(id)
    end

    def like_video(bvid, undo: false)
      Bilibili::Interact.new.like(bvid, undo: undo)
    end

    def coin_video(bvid, num: 1, select_like: false)
      Bilibili::Interact.new.coin(bvid, num: num, select_like: select_like)
    end

    def triple_video(bvid)
      Bilibili::Interact.new.triple(bvid)
    end

    def exp_reward
      Bilibili::Interact.new.exp_reward
    end

    def share_video(bvid)
      Bilibili::Interact.new.share(bvid)
    end

    def tui
      Bilibili::Tui::Runner.new(self).run
    end

    def saucenao(target, options)
      Bilibili::Saucenao.new(config.options[:saucenao_api_key], proxy).search(target, db: options[:db])
    end

    def downloaded_items
      Bilibili::Video.new.downloaded_items
    end

    def remove_downloaded(id, force: false)
      Bilibili::Video.new.remove_downloaded(id, force: force)
    end

    private

    def config
      @config ||= Bilibili::Config.new
    end

    def build_progress_reporter(id, info, options)
      enabled = options[:report] || config.options[:report_progress]
      return nil unless enabled && info[:cid].to_i.positive?

      target_id = info[:bvid].to_s.empty? ? id : info[:bvid]
      lambda do |seconds|
        report_history(target_id, progress: seconds, cid: info[:cid])
        puts "已上报播放进度: #{seconds}s"
      rescue StandardError => e
        $log&.warn("上报播放进度失败: #{e.message}")
      end
    end

    def prepare_sub_files(id, info, options)
      files = []
      tmp_dir = config.options[:tmp_dir].to_s
      if options[:danmaku] && info[:cid].to_i.positive?
        dest = File.join(tmp_dir, "#{id}_#{info[:cid]}.ass")
        files << Bilibili::Danmaku.new.save(info[:cid], dest, title: info[:title].to_s)
      end
      if options[:subtitle] && info[:cid].to_i.positive?
        dest = File.join(tmp_dir, "#{id}_#{info[:cid]}.srt")
        saved = Bilibili::Subtitle.new.save_first(id, info[:cid], dest)
        files << saved if saved
      end
      files
    rescue StandardError => e
      $log&.warn("加载弹幕/字幕失败: #{e.message}")
      files
    end

    def proxy
      opt = config.options
      return {} if opt[:proxy].nil?

      url, port = opt[:proxy].to_s.split(':', 2)
      { type: opt[:proxy_type], url: url, port: port }
    end
  end
end
