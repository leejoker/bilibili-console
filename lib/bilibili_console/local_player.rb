# frozen_string_literal: true

# Copyright (c) 2021 leejoker
#
# This software is released under the MIT License.
# https://opensource.org/licenses/MIT

require 'cgi/escape'
require 'json'
require 'net/http'
require 'socket'
require 'socksify/http'
require 'tmpdir'
require 'uri'

# local media player launcher
module Bilibili
  # local HTTP relay that injects Referer/User-Agent headers so browsers can stream bilibili CDN URLs
  class StreamRelay
    MAX_REDIRECTS = 3

    def initialize(url, title:, headers:, proxy: {})
      @url = url
      @title = title.to_s
      @headers = headers
      @proxy = proxy || {}
    end

    def start
      @server = TCPServer.new('127.0.0.1', 0)
      @port = @server.addr[1]
      @running = true
      @accept_thread = Thread.new { accept_loop }
      "http://127.0.0.1:#{@port}/"
    end

    def wait
      @accept_thread&.join
    rescue Interrupt
      # user pressed Ctrl+C
    ensure
      stop
    end

    def stop
      @running = false
      @server&.close unless @server&.closed?
    rescue IOError
      nil
    end

    private

    def accept_loop
      while @running
        client = @server.accept
        Thread.new(client) { |sock| handle_client(sock) }
      end
    rescue IOError, Errno::EBADF
      nil
    end

    def handle_client(sock)
      request_line = sock.gets("\r\n")
      return if request_line.nil?

      method, path = request_line.split(' ', 3)
      req_headers = read_headers(sock)
      case path.to_s.split('?', 2).first
      when '/'
        serve_index(sock)
      when '/stream'
        serve_stream(sock, method, req_headers)
      else
        write_response(sock, '404 Not Found', 'text/plain; charset=utf-8', 'Not Found')
      end
    rescue Errno::EPIPE, Errno::ECONNRESET, IOError
      nil
    ensure
      sock.close unless sock.closed?
    end

    def read_headers(sock)
      headers = {}
      while (line = sock.gets("\r\n"))
        break if line == "\r\n"

        key, val = line.split(':', 2)
        headers[key.strip.downcase] = val.to_s.strip if key
      end
      headers
    end

    def serve_index(sock)
      safe_title = CGI.escapeHTML(@title.empty? ? 'bilic play' : @title)
      html = <<~HTML
        <!DOCTYPE html>
        <html lang="zh-CN">
        <head><meta charset="utf-8"><title>#{safe_title}</title></head>
        <body style="margin:0;background:#000;color:#fff;display:flex;flex-direction:column;align-items:center;justify-content:center;height:100vh;font-family:sans-serif">
          <video src="/stream" controls autoplay style="max-width:100%;max-height:92vh;width:100%"></video>
        </body>
        </html>
      HTML
      write_response(sock, '200 OK', 'text/html; charset=utf-8', html)
    end

    def write_response(sock, status, content_type, body)
      sock.write("HTTP/1.1 #{status}\r\n" \
                 "Content-Type: #{content_type}\r\n" \
                 "Content-Length: #{body.bytesize}\r\n" \
                 "Connection: close\r\n\r\n" \
                 "#{body}")
    end

    def serve_stream(sock, method, req_headers)
      upstream_headers = @headers.dup
      upstream_headers['Range'] = req_headers['range'] if req_headers['range']

      request_upstream(@url, method, upstream_headers) do |res|
        sock.write("HTTP/1.1 #{res.code} #{res.message}\r\n")
        %w[content-type content-length content-range accept-ranges].each do |name|
          sock.write("#{name}: #{res[name]}\r\n") if res[name]
        end
        sock.write("Connection: close\r\n\r\n")
        next if method == 'HEAD'

        res.read_body { |chunk| sock.write(chunk) }
      end
    end

    def request_upstream(url, method, headers, redirects = MAX_REDIRECTS, &block)
      uri = URI.parse(url)
      http_klass = build_http_class
      http_klass.start(uri.host, uri.port, use_ssl: uri.scheme == 'https',
                                           open_timeout: 15, read_timeout: 60) do |http|
        req_class = method == 'HEAD' ? Net::HTTP::Head : Net::HTTP::Get
        req = req_class.new(uri.request_uri, headers)
        http.request(req) do |res|
          if res.is_a?(Net::HTTPRedirection) && res['location'] && redirects.positive?
            return request_upstream(res['location'], method, headers, redirects - 1, &block)
          end

          return yield(res)
        end
      end
    end

    def build_http_class
      return Net::HTTP if @proxy.nil? || @proxy.empty? || @proxy[:url].to_s.empty?

      proxy_type = @proxy[:type].to_s.downcase
      if %w[socks socks5 socks5h].include?(proxy_type)
        Net::HTTP.SOCKSProxy(@proxy[:url], @proxy[:port].to_i)
      else
        Net::HTTP::Proxy(@proxy[:url], @proxy[:port].to_i)
      end
    end
  end

  # resolves and starts a local media player without going through the shell
  class LocalPlayer
    CANDIDATES = %w[mpv vlc ffplay xdg-open].freeze
    DASH_PLAYERS = %w[mpv vlc].freeze
    BROWSER_LAUNCHERS = %w[xdg-open open google-chrome chromium chromium-browser firefox x-www-browser].freeze
    # B 站 CDN 直链只认带 Referer + User-Agent 的请求，缺少其一都会 403
    REFERER = 'https://www.bilibili.com/'
    USER_AGENT = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) ' \
                 'Chrome/131.0.0.0 Safari/537.36'

    def initialize(command = nil, proxy: {})
      @command = command.to_s.strip
      @proxy = proxy || {}
    end

    def command
      return @command unless @command.empty?

      CANDIDATES.each do |name|
        path = path_lookup(name)
        return path if path
      end
      nil
    end

    def play(url, title: nil, audio_url: nil, sub_files: [], audio_only: false, on_progress: nil)
      player = command
      if player.nil?
        raise '未找到本地播放器：请安装 mpv/vlc/ffplay，或在 ~/.bc/bilic.conf 里配置 "player"，' \
              '也可以用 bilic play <bvid> --no-launch 拿到直链自行播放'
      end
      raise '播放地址为空，无法播放' if url.to_s.empty?
      raise "播放器 #{File.basename(player)} 不支持外挂 DASH 音轨，请改用 mpv/vlc，或加 --format flv" if !audio_url.to_s.empty? && !dash_capable?(player)

      return play_via_relay(player, url, title) if browser_launcher?(player)

      args = launch_args(player, url, audio_url, sub_files, audio_only: audio_only)
      ok = if on_progress && mpv_player?(player)
             play_with_mpv_progress(args, on_progress)
           else
             system(player_env, *args)
           end
      raise "播放器启动失败：#{player}（退出码: #{$?&.exitstatus || 'unknown'}）" unless ok
    end

    # only mpv / vlc can load a separate DASH audio track next to the video
    def dash_capable?(player = command)
      name = File.basename(player.to_s).downcase
      DASH_PLAYERS.any? { |prefix| name.start_with?(prefix) }
    end

    private

    def player_env
      return {} if @proxy.nil? || @proxy.empty? || @proxy[:url].to_s.empty?

      scheme = @proxy[:type].to_s.downcase
      scheme = 'http' if scheme.empty? || scheme == 'https'
      proxy_url = "#{scheme}://#{@proxy[:url]}:#{@proxy[:port]}"
      { 'http_proxy' => proxy_url, 'https_proxy' => proxy_url }
    end

    def browser_launcher?(player)
      base = File.basename(player.to_s).downcase
      BROWSER_LAUNCHERS.any? { |name| base == name || base.start_with?("#{name}.") }
    end

    def play_via_relay(player, url, title)
      headers = { 'Referer' => REFERER, 'User-Agent' => USER_AGENT }
      relay = StreamRelay.new(url, title: title, headers: headers, proxy: @proxy)
      local_url = relay.start
      puts "已启动本地播放代理: #{local_url}（按 Ctrl+C 停止播放）"
      ok = system(player, local_url)
      unless ok
        relay.stop
        raise "播放器启动失败：#{player}（退出码: #{$?&.exitstatus || 'unknown'}）"
      end
      relay.wait
    end

    def mpv_player?(player)
      File.basename(player.to_s).downcase.start_with?('mpv')
    end

    def play_with_mpv_progress(args, on_progress)
      sock_path = File.join(Dir.tmpdir, "bilic-mpv-#{Process.pid}-#{Time.now.to_i}.sock")
      last_pos = nil
      done = false
      poller = Thread.new do
        until done
          pos = query_mpv_time_pos(sock_path)
          last_pos = pos if pos
          sleep(pos ? 2 : 0.5)
        end
      end
      ok = system(player_env, *args, "--input-ipc-server=#{sock_path}")
      done = true
      poller.wakeup if poller.alive?
      poller.join(1)
      on_progress.call(last_pos.to_i) if last_pos && on_progress
      ok
    ensure
      File.delete(sock_path) if sock_path && File.exist?(sock_path)
    end

    def query_mpv_time_pos(sock_path)
      return nil unless File.socket?(sock_path)

      UNIXSocket.open(sock_path) do |sock|
        sock.write("{\"command\":[\"get_property\",\"time-pos\"]}\n")
        return nil unless sock.wait_readable(1)

        line = sock.gets
        return nil if line.nil?

        res = JSON.parse(line)
        res['error'] == 'success' && res['data'].is_a?(Numeric) ? res['data'].to_f : nil
      end
    rescue StandardError
      nil
    end

    # mpv / vlc / ffplay 支持自定义请求头，其它播放器只能裸地址
    def launch_args(player, url, audio_url = nil, sub_files = [], audio_only: false)
      name = File.basename(player.to_s).downcase
      audio = audio_url.to_s
      subs = Array(sub_files).map(&:to_s).reject(&:empty?)
      if name.start_with?('mpv')
        args = [player, url, "--user-agent=#{USER_AGENT}", "--http-header-fields=Referer: #{REFERER}"]
        args << '--no-video' if audio_only
        args << "--audio-file=#{audio}" unless audio.empty?
        subs.each { |sub| args << "--sub-file=#{sub}" } unless audio_only
        args
      elsif name.start_with?('vlc')
        args = [player, url, "--http-referrer=#{REFERER}", "--http-user-agent=#{USER_AGENT}"]
        args << '--no-video' if audio_only
        args << "--input-slave=#{audio}" unless audio.empty?
        subs.each { |sub| args << "--sub-file=#{sub}" } unless audio_only
        args
      elsif name.start_with?('ffplay')
        args = [player, '-headers', "Referer: #{REFERER}\r\nUser-Agent: #{USER_AGENT}\r\n"]
        args << '-vn' if audio_only
        args << url
      else
        [player, url]
      end
    end

    def path_lookup(name)
      ENV['PATH'].to_s.split(File::PATH_SEPARATOR).each do |dir|
        candidate = File.join(dir, name)
        return candidate if File.executable?(candidate)
      end
      nil
    end
  end
end
