# frozen_string_literal: true

# Copyright (c) 2021 leejoker
#
# This software is released under the MIT License.
# https://opensource.org/licenses/MIT

require 'io/console'

module Bilibili
  module Tui
    TABS = [
      { key: :feed, label: '1:动态' },
      { key: :toview, label: '2:稍后再看' },
      { key: :history, label: '3:历史' },
      { key: :fav, label: '4:收藏夹' },
      { key: :search, label: '5:搜索' },
      { key: :tasks, label: '6:任务' }
    ].freeze

    # Pure state & rendering model for the interactive TUI (decoupled from TTY I/O for testability)
    class App
      PAGINATED_TABS = %i[feed history fav search].freeze

      attr_reader :tab_index, :items, :cursor, :page, :has_more, :danmaku, :audio_only, :report_progress, :search_keyword
      attr_accessor :status_msg

      def initialize(console)
        @console = console
        @tab_index = 0
        @items = []
        @cursor = 0
        @page = 1
        @feed_offsets = ['']
        @has_more = false
        @danmaku = true
        @audio_only = false
        @report_progress = false
        @search_keyword = ''
        @status_msg = '就绪：↑/↓移动  ←/→翻页  Enter播放  a音频  w下载  t稍后再看  /搜索  1-6切Tab  q退出'
      end

      def current_tab
        TABS[@tab_index][:key]
      end

      def selected_item
        @items[@cursor]
      end

      def move_up
        @cursor = [@cursor - 1, 0].max
      end

      def move_down
        return if @items.empty?

        @cursor = [@cursor + 1, @items.size - 1].min
      end

      def next_tab
        switch_tab((@tab_index + 1) % TABS.size)
      end

      def switch_tab(index)
        return if index.negative? || index >= TABS.size

        @tab_index = index
        reset_pagination
        reload!
      end

      def next_page
        unless paginated_tab?
          @status_msg = "#{TABS[@tab_index][:label]}：当前列表不支持翻页"
          return
        end
        unless @has_more
          @status_msg = "#{TABS[@tab_index][:label]}：已经是最后一页（第 #{@page} 页）"
          return
        end

        @page += 1
        @cursor = 0
        reload!
      end

      def prev_page
        unless paginated_tab?
          @status_msg = "#{TABS[@tab_index][:label]}：当前列表不支持翻页"
          return
        end
        if @page <= 1
          @status_msg = "#{TABS[@tab_index][:label]}：已经是第 1 页"
          return
        end

        @page -= 1
        @cursor = 0
        reload!
      end

      def toggle_danmaku
        @danmaku = !@danmaku
        @status_msg = "弹幕已#{@danmaku ? '开启' : '关闭'}"
      end

      def toggle_audio_only
        @audio_only = !@audio_only
        @status_msg = "纯音频模式已#{@audio_only ? '开启' : '关闭'}"
      end

      def toggle_report
        @report_progress = !@report_progress
        @status_msg = "进度上报已#{@report_progress ? '开启' : '关闭'}"
      end

      def search!(keyword)
        @search_keyword = keyword.to_s.strip
        return if @search_keyword.empty?

        @tab_index = TABS.index { |t| t[:key] == :search }
        reset_pagination
        reload!
      end

      def reload!
        @items = fetch_tab_items(current_tab)
        @cursor = 0 if @cursor >= @items.size
        @status_msg = build_status_msg
      rescue StandardError => e
        @items = []
        @cursor = 0
        @status_msg = "加载失败：#{e.message}"
      end

      def render(rows: 24, cols: 100)
        lines = []
        lines << render_header(cols)
        lines << ('─' * [cols, 40].max)
        body_height = [rows - 6, 4].max
        lines.concat(render_list(body_height, cols))
        lines << ('─' * [cols, 40].max)
        lines << render_flags(cols)
        lines << truncate(@status_msg, cols)
        lines.join("\r\n")
      end

      private

      def paginated_tab?
        PAGINATED_TABS.include?(current_tab)
      end

      def default_fav_id
        return @default_fav_id if defined?(@default_fav_id) && @default_fav_id

        first_fav = Array(@console.user_fav_list&.list).first
        @default_fav_id = first_fav&.id
      end

      def reset_pagination
        @cursor = 0
        @page = 1
        @feed_offsets = ['']
        @has_more = false
      end

      def build_status_msg
        base = "#{TABS[@tab_index][:label]}：第 #{@page} 页，共 #{@items.size} 条"
        return "#{TABS[@tab_index][:label]}：共 #{@items.size} 条" unless paginated_tab?

        hint = @has_more ? '（n/→ 下一页）' : '（已到底）'
        hint = "（b/← 上一页#{'，n/→ 下一页' if @has_more}）" if @page > 1
        "#{base} #{hint}"
      end

      def fetch_tab_items(tab)
        @has_more = false
        case tab
        when :feed
          offset = @feed_offsets[@page - 1].to_s
          params = { type: 'video', page: @page }
          params[:offset] = offset unless offset.empty?
          res = @console.feed(params) || {}
          next_offset = res[:offset].to_s
          @has_more = !!res[:has_more] && !next_offset.empty?
          @feed_offsets[@page] = next_offset if @has_more
          Array(res[:items]).filter_map do |item|
            next if item.bvid.to_s.empty?

            { bvid: item.bvid, title: item.title, sub: "#{item.author} · #{item.pub_time}" }
          end
        when :toview
          Array(@console.toview_list).map do |item|
            { bvid: item.bvid, title: item.title, sub: "#{item.owner_name} · #{item.progress}/#{item.duration}s" }
          end
        when :history
          rows = Array(@console.history({ page: @page, count: 20 }))
          @has_more = rows.size >= 20
          rows.filter_map do |item|
            next if item.bvid.to_s.empty?

            { bvid: item.bvid, title: item.title, sub: "#{item.author_name} · #{item.progress_percent}%" }
          end
        when :fav
          fav_id = default_fav_id
          return [] if fav_id.nil?

          medias = Array(@console.list_fav_video({ fav: fav_id, page_size: 20, page_num: @page })&.medias)
          @has_more = medias.size >= 20
          medias.map do |media|
            { bvid: media.bv_id, title: media.title, sub: media.intro.to_s }
          end
        when :search
          return [] if @search_keyword.empty?

          results = Array(@console.search_keyword({ keyword: @search_keyword, page: @page })&.result)
          @has_more = !results.empty?
          results.map do |v|
            { bvid: v.bvid, title: v.title.to_s.gsub(/<[^>]+>/, ''), sub: "#{v.author} · #{v.page_size}P" }
          end
        when :tasks
          Array(@console.download_tasks).map do |task|
            { bvid: task.bvid, title: task.title, sub: "#{task.status} · #{task.done_count}/#{task.total} · #{task.id}" }
          end
        else
          []
        end
      end

      def render_header(cols)
        used = 13 # " bilic TUI | "
        parts = []
        TABS.each_with_index do |tab, idx|
          label = " #{tab[:label]} "
          w = display_width(label)
          break if used + w > cols

          parts << (idx == @tab_index ? "\e[7m#{label}\e[0m" : label)
          used += w + 1
        end
        " bilic TUI | #{parts.join(' ')}"
      end

      def render_list(height, cols)
        if @items.empty?
          msg = current_tab == :search && @search_keyword.empty? ? '  按 / 或 s 输入关键词搜索' : '  (暂无数据，按 r 刷新)'
          return [truncate(msg, cols)] + Array.new(height - 1, '')
        end

        start_idx = (@cursor - (height / 2)).clamp(0, [@items.size - height, 0].max)
        visible = @items.slice(start_idx, height) || []
        rendered = visible.each_with_index.map do |item, offset|
          idx = start_idx + offset
          prefix = idx == @cursor ? '▶ ' : '  '
          body = truncate("#{prefix}[#{idx + 1}] #{item[:bvid]}  #{item[:title]}  (#{item[:sub]})", cols)
          idx == @cursor ? "\e[36m#{body}\e[0m" : body
        end
        rendered + Array.new([height - rendered.size, 0].max, '')
      end

      def render_flags(cols = 100)
        text = " [d]弹幕:#{@danmaku ? '开' : '关'}  [a]纯音频:#{@audio_only ? '开' : '关'}  " \
               "[R]上报:#{@report_progress ? '开' : '关'}  [←/→,b/n]翻页  [Enter]播放  [w]下载  [t]稍后再看  [q]退出"
        truncate(text, cols)
      end

      def display_width(text)
        text.to_s.each_char.sum { |ch| ch.ascii_only? ? 1 : 2 }
      end

      def truncate(text, max_cols)
        str = text.to_s.gsub(/[\r\n]+/, ' ')
        return str if display_width(str) <= max_cols

        limit = [max_cols - 1, 0].max
        out = +''
        width = 0
        str.each_char do |ch|
          cw = ch.ascii_only? ? 1 : 2
          break if width + cw > limit

          out << ch
          width += cw
        end
        "#{out}…"
      end
    end

    # Interactive terminal loop driving App
    class Runner
      def initialize(console, input: $stdin, output: $stdout)
        @console = console
        @input = input
        @output = output
        @app = App.new(console)
      end

      def run
        raise 'bilic tui 需要在交互式终端 (TTY) 中运行' unless @input.tty? && @output.tty?

        @output.print("\e[?1049h\e[?25l")
        @app.reload!
        loop do
          redraw
          key = read_key
          break if handle_key(key) == :quit
        end
      ensure
        @output.print("\e[?25h\e[?1049l") if @output.tty?
      end

      private

      def redraw
        rows, cols = @output.winsize
        @output.print("\e[H\e[2J")
        @output.print(@app.render(rows: rows, cols: cols))
        @output.flush
      end

      def read_key
        @input.raw do |io|
          ch = io.getc
          return :ctrl_c if ch == "\u0003"
          return ch unless ch == "\e"
          return :esc unless io.wait_readable(0.05)

          next_ch = io.getc
          return :esc unless next_ch == '['

          case io.getc
          when 'A' then :up
          when 'B' then :down
          when 'C' then :right
          when 'D' then :left
          when '5'
            io.getc if io.wait_readable(0.05)
            :page_up
          when '6'
            io.getc if io.wait_readable(0.05)
            :page_down
          else :esc
          end
        end
      end

      def handle_key(key)
        case key
        when 'q', :ctrl_c then :quit
        when :up, 'k' then @app.move_up
        when :down, 'j' then @app.move_down
        when :right, :page_down, 'n' then @app.next_page
        when :left, :page_up, 'b' then @app.prev_page
        when "\t" then @app.next_tab
        when '1', '2', '3', '4', '5', '6' then @app.switch_tab(key.to_i - 1)
        when 'r' then @app.reload!
        when 'd' then @app.toggle_danmaku
        when 'a' then play_selected(audio_only: true)
        when 'R' then @app.toggle_report
        when "\r", "\n", 'p' then play_selected(audio_only: @app.audio_only)
        when 'w' then download_selected
        when 't' then add_toview_selected
        when 's', '/' then prompt_search
        end
      end

      def with_cooked_terminal
        @output.print("\e[?25h\e[?1049l")
        yield
      ensure
        @output.print("\e[?1049h\e[?25l")
      end

      def play_selected(audio_only:)
        item = @app.selected_item
        return if item.nil? || item[:bvid].to_s.empty?

        with_cooked_terminal do
          @console.play(item[:bvid], {
                          danmaku: @app.danmaku,
                          audio_only: audio_only,
                          report: @app.report_progress
                        })
        end
      rescue StandardError => e
        @app.status_msg = "播放失败：#{e.message}"
      end

      def download_selected
        item = @app.selected_item
        return if item.nil? || item[:bvid].to_s.empty?

        with_cooked_terminal do
          @console.download_video(item[:bvid], { danmaku: @app.danmaku, audio_only: @app.audio_only })
        end
        @app.status_msg = "下载任务已处理: #{item[:bvid]}"
      rescue StandardError => e
        @app.status_msg = "下载失败：#{e.message}"
      end

      def add_toview_selected
        item = @app.selected_item
        return if item.nil? || item[:bvid].to_s.empty?

        @console.toview_add(item[:bvid])
        @app.status_msg = "已添加到稍后再看: #{item[:bvid]}"
      rescue StandardError => e
        @app.status_msg = "稍后再看失败：#{e.message}"
      end

      def prompt_search
        with_cooked_terminal do
          @output.print("\n搜索关键词: ")
          @output.flush
          kw = @input.gets.to_s.strip
          @app.search!(kw) unless kw.empty?
        end
      end
    end
  end
end
