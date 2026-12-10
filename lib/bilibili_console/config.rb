# frozen_string_literal: true

# Copyright (c) 2021 leejoker
#
# This software is released under the MIT License.
# https://opensource.org/licenses/MIT

require_relative 'http/http'
require 'fileutils'
require 'json'
require 'logger'
require 'uri'

# bilibili
module Bilibili
  # bilibili_console config class
  class Config
    attr_accessor :options

    DEFAULT_OPTIONS = {
      base_path: "#{Dir.home}/.bc",
      config_file: "#{Dir.home}/.bc/bilic.conf",
      cookie_json: "#{Dir.home}/.bc/cookie.json",
      cookie: "#{Dir.home}/.bc/cookie.txt",
      ssl: true,
      port: 443,
      request_log: false,
      video_qn: '720',
      video_codec: 'avc',
      stream_format: 'dash',
      report_progress: false,
      save_video_pic: false,
      enable_aria2: false,
      aria_thread_num: 3,
      log_file: "#{Dir.home}/.bc/bilic.log",
      log_level: 'debug',
      download_dir: "#{Dir.home}/.bc/downloads",
      video_pic_dir: "#{Dir.home}/.bc/pic",
      db_file_path: "#{Dir.home}/.bc/bilic.db",
      tmp_dir: "#{Dir.home}/.bc/tmp",
      wbi_cache: "#{Dir.home}/.bc/wbi_keys.json",
      proxy_type: 'http',
      proxy: nil,
      task_file: "#{Dir.home}/.bc/tasks.json",
      player: nil,
      saucenao_api_key: nil
    }.freeze

    VIDEO_QN = {
      '240' => 6, '360' => 16, '480' => 32, '720' => 64, '720P60' => 74, '1080' => 80,
      '1080+' => 112, '1080P60' => 116, '4K' => 120, 'HDR' => 125
    }.freeze

    # checked in priority order when bilic.conf has no "proxy"
    PROXY_ENV_KEYS = %w[https_proxy HTTPS_PROXY all_proxy ALL_PROXY http_proxy HTTP_PROXY].freeze

    def initialize(*config_file)
      @options = Config::DEFAULT_OPTIONS.dup
      conf = config_file.empty? ? @options[:config_file] : config_file[0]
      config_info = File.read(conf) if File.exist?(conf)
      unless config_info.nil? || config_info.empty?
        @options.merge!(JSON.parse(config_info,
                                   symbolize_names: true))
      end
      apply_env_proxy(ENV)
      check_paths

      $log = Logger.new(File.new(@options[:log_file], 'a+'))
      $log.level = @options[:log_level]
      $log.warn("#{@options[:proxy_source]} 中的代理认证信息已忽略（bilic 只支持 host:port）") if @proxy_auth_dropped
      $log.debug("config info: #{@options}")
    end

    # "http://user:pw@127.0.0.1:7890" -> { proxy: '127.0.0.1:7890', proxy_type: 'http' }
    def self.parse_proxy_url(value)
      text = value.to_s.strip
      return nil if text.empty?

      text = "http://#{text}" unless text.include?('://')
      uri = URI.parse(text)
      return nil if uri.host.to_s.empty? || uri.port.nil?

      scheme = uri.scheme.to_s.downcase
      type = scheme.start_with?('socks') ? 'socks5' : 'http'
      { proxy: "#{uri.host}:#{uri.port}", proxy_type: type, auth: !uri.userinfo.to_s.empty? }
    rescue URI::InvalidURIError
      nil
    end

    # first usable proxy from the environment, or nil
    def self.proxy_from_env(env)
      no_proxy = (env['no_proxy'] || env['NO_PROXY']).to_s
      return nil if no_proxy.split(',').map(&:strip).any? { |entry| entry == '*' || entry.end_with?('bilibili.com') }

      PROXY_ENV_KEYS.each do |key|
        parsed = parse_proxy_url(env[key])
        return parsed.merge(source: "env:#{key}") if parsed
      end
      nil
    end

    private

    def apply_env_proxy(env)
      unless @options[:proxy].to_s.strip.empty?
        @options[:proxy_source] = 'config'
        return
      end

      found = Config.proxy_from_env(env)
      return if found.nil?

      @options[:proxy] = found[:proxy]
      @options[:proxy_type] = found[:proxy_type]
      @options[:proxy_source] = found[:source]
      @proxy_auth_dropped = found[:auth]
    end

    def check_paths
      check_file(@options[:cookie_json])
      check_file(@options[:cookie])
      check_file(@options[:log_file])
      FileUtils.mkdir_p(@options[:download_dir]) unless Dir.exist?(@options[:download_dir])
      FileUtils.mkdir_p(@options[:video_pic_dir]) unless Dir.exist?(@options[:video_pic_dir])
      FileUtils.mkdir_p(@options[:tmp_dir]) unless Dir.exist?(@options[:tmp_dir])
    end

    def check_file(path)
      absolute_path = File.expand_path(path, __FILE__)
      basename = File.basename(absolute_path)
      dirname = absolute_path.sub(basename, '')
      FileUtils.mkdir_p(dirname) unless Dir.exist?(dirname)
    end
  end

  # validated read/modify/write of ~/.bc/bilic.conf for `bilic config set/unset/init`
  class ConfigStore
    LOG_LEVELS = %w[debug info warn error fatal].freeze
    PROXY_TYPES = %w[http https socks socks5 socks5h].freeze
    # key => [type, allowed values or nil]
    KEYS = {
      'proxy' => [:string, nil],
      'proxy_type' => [:enum, PROXY_TYPES],
      'player' => [:string, nil],
      'download_dir' => [:string, nil],
      'video_qn' => [:enum, Config::VIDEO_QN.keys],
      'video_codec' => [:enum, %w[avc hevc av1]],
      'stream_format' => [:enum, %w[dash flv]],
      'report_progress' => [:bool, nil],
      'saucenao_api_key' => [:string, nil],
      'enable_aria2' => [:bool, nil],
      'aria_thread_num' => [:int, nil],
      'log_level' => [:enum, LOG_LEVELS]
    }.freeze
    TEMPLATE = {
      'proxy' => nil, 'proxy_type' => 'http', 'player' => nil, 'video_qn' => '720',
      'video_codec' => 'avc', 'stream_format' => 'dash', 'enable_aria2' => false,
      'aria_thread_num' => 3, 'log_level' => 'info'
    }.freeze

    attr_reader :path

    def initialize(path = Config::DEFAULT_OPTIONS[:config_file])
      @path = path.to_s
    end

    def read
      return {} unless File.exist?(@path)

      text = File.read(@path)
      return {} if text.strip.empty?

      data = JSON.parse(text)
      raise ArgumentError, "#{@path} 不是 JSON 对象" unless data.is_a?(Hash)

      data
    rescue JSON::ParserError => e
      raise ArgumentError, "#{@path} 不是合法 JSON，请先修复：#{e.message}"
    end

    # returns the stored (typed) value
    def set(key, raw)
      key = key.to_s
      value = coerce(key, raw)
      data = read
      data[key] = value
      write(data)
      value
    end

    # returns true when the key existed
    def unset(key)
      key = key.to_s
      validate_key!(key)
      data = read
      existed = data.key?(key)
      data.delete(key)
      write(data) if existed
      existed
    end

    # writes the template; refuses to overwrite unless force
    def init(force: false)
      raise ArgumentError, "#{@path} 已存在（加 --force 覆盖）" if File.exist?(@path) && !force

      write(TEMPLATE.dup)
      TEMPLATE
    end

    def coerce(key, raw)
      type, allowed = validate_key!(key)
      text = raw.to_s.strip
      return nil if %w[null nil].include?(text.downcase) && type == :string

      case type
      when :bool then coerce_bool(key, text)
      when :int then coerce_int(key, text)
      when :enum then coerce_enum(key, text, allowed)
      else
        raise ArgumentError, "#{key} 不能为空（要清除请用 bilic config unset #{key}）" if text.empty?

        validate_proxy!(text) if key == 'proxy'
        text
      end
    end

    private

    def validate_key!(key)
      KEYS.fetch(key) { raise ArgumentError, "未知配置项 #{key}，可写的有：#{KEYS.keys.join(', ')}" }
    end

    def coerce_bool(key, text)
      return true if %w[true yes on 1].include?(text.downcase)
      return false if %w[false no off 0].include?(text.downcase)

      raise ArgumentError, "#{key} 需要 true/false，收到 #{text}"
    end

    def coerce_int(key, text)
      value = Integer(text, 10)
      raise ArgumentError, "#{key} 需要正整数，收到 #{text}" unless value.positive?

      value
    rescue ArgumentError, TypeError
      raise ArgumentError, "#{key} 需要正整数，收到 #{text}"
    end

    def coerce_enum(key, text, allowed)
      match = allowed.find { |item| item.casecmp?(text) }
      raise ArgumentError, "#{key} 只能是 #{allowed.join('/')}，收到 #{text}" if match.nil?

      match
    end

    def validate_proxy!(text)
      return if text.match?(%r{\A[^\s:/]+:\d{1,5}\z})

      raise ArgumentError, "proxy 需要 host:port 格式（例如 127.0.0.1:7890），收到 #{text}"
    end

    def write(data)
      FileUtils.mkdir_p(File.dirname(@path))
      tmp = "#{@path}.tmp"
      File.write(tmp, "#{JSON.pretty_generate(data)}\n")
      File.rename(tmp, @path)
    end
  end
end
