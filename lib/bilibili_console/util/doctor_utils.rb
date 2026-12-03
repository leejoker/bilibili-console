# frozen_string_literal: true

# Copyright (c) 2021 leejoker
#
# This software is released under the MIT License.
# https://opensource.org/licenses/MIT

require 'nokogiri'
require 'rbconfig'
require 'zip'

module Bilibili
  # doctor util for bilibili_console
  class Doctor
    class << self
      # Run a non-destructive diagnostic check across runtime, config, auth, and external tools.
      def diagnose(opt)
        issues = []
        warnings = []

        puts '== Bilibili-Console 环境诊断 =='
        puts "[OK]   bilic 版本: #{Bilibili::VERSION}"
        puts "[OK]   Ruby 版本: #{RUBY_VERSION} (#{RUBY_PLATFORM})"

        conf_path = opt[:config_file].to_s
        if !conf_path.empty? && File.exist?(conf_path)
          puts "[OK]   配置文件: #{conf_path}"
        else
          warnings << '未找到 ~/.bc/bilic.conf，当前使用内置默认配置'
          puts "[WARN] 配置文件: 未找到 #{conf_path}（使用默认配置）"
        end

        proxy = opt[:proxy].to_s.strip
        if proxy.empty?
          warnings << '未配置 proxy，直连 B 站若受限可在 ~/.bc/bilic.conf 设置代理'
          puts '[WARN] 网络代理: 未配置（直连）'
        else
          puts "[OK]   网络代理: #{opt[:proxy_type] || 'http'}://#{proxy}"
        end

        download_dir = opt[:download_dir].to_s
        if !download_dir.empty? && Dir.exist?(download_dir) && File.writable?(download_dir)
          puts "[OK]   下载目录: #{download_dir}（可写）"
        else
          issues << "下载目录不可用或不可写: #{download_dir}"
          puts "[MISS] 下载目录: #{download_dir}（不存在或不可写）"
        end

        if cookie_present?(opt)
          puts '[OK]   登录凭证: 已保存 Cookie'
        else
          warnings << '尚未登录，可执行 bilic login 扫码登录'
          puts '[WARN] 登录凭证: 未检测到有效 Cookie（可执行 bilic login）'
        end

        if saucenao_key_present?(opt)
          puts '[OK]   SauceNAO: 已配置 API Key'
        else
          puts '[INFO] SauceNAO: 未配置 saucenao_api_key（仅影响 bilic saucenao）'
        end

        check_external_tools(opt, issues, warnings)

        puts '----------------------------------------'
        if issues.empty? && warnings.empty?
          puts '诊断结果: 全部检查通过'
        elsif issues.empty?
          puts "诊断结果: 基本可用（#{warnings.size} 项提示）"
        else
          puts "诊断结果: 发现 #{issues.size} 项缺失，#{warnings.size} 项提示"
        end
        { issues: issues, warnings: warnings }
      end

      def bilic_dir
        result = `where bilic`
        file_array = result.to_s.split("\n")
        File.dirname(file_array[0])
      end

      def download_file(url, file_path)
        puts "Url: #{url}, filePath: #{file_path}"
        uri = URI(url)
        http_client = BiliHttp::BiliHttpClient.new(443, true, BilibiliBase.proxy)
        http_client.get_stream({ path: uri, save_data: file_path })
        yield file_path
      end

      def check_wget
        return unless windows_command_check('wget')

        puts 'Starting download wget.exe'
        download_file('https://eternallybored.org/misc/wget/1.21.3/64/wget.exe',
                      "#{bilic_dir}#{File::ALT_SEPARATOR}wget.exe") do |_path|
          puts 'wget.exe installed'
        end
      end

      def check_aria2
        if Bilibili.os == :windows
          return unless windows_command_check('aria2c')

          download_aria2_windows
        elsif Bilibili.os == :linux
          return unless linux_command_check('aria2c')

          install_aria2_linux
        else
          puts '暂不支持windows及linux意外的发行版'
        end
      end

      def download_aria2_windows
        http_client = BiliHttp::BiliHttpClient.new(443, true, BilibiliBase.proxy)
        doc = Nokogiri::HTML(http_client.get({ path: URI('https://github.com/aria2/aria2') }))
        node_set = doc.xpath('//*[@id="repo-content-pjax-container"]/div/div/div[2]/div[2]/div/div[2]/div/a')
        return if node_set.nil?

        href = node_set[0]&.attr('href')
        version = href[(href.index('-') + 1)..]
        os_bit = Bilibili.os_bit
        dir = bilic_dir
        filename = "aria2-#{version}-win-#{os_bit}bit-build1"
        puts 'Starting download aria2'
        download_file("https://github.com/aria2/aria2/releases/download/release-#{version}/#{filename}.zip",
                      "#{dir}#{File::ALT_SEPARATOR}#{filename}.zip") do |path|
          puts 'aria2 downloaded'
          File.open("#{dir}/aria2c.exe", 'wb') do |file|
            Zip::InputStream.open(path) do |zip_input|
              while (entry = zip_input.get_next_entry)
                next unless entry.name == "#{filename}/aria2c.exe"

                file.write(zip_input.read)
                break
              end
            end
          end
          File.delete(path)
          puts 'aria2 installed'
        end
      end

      private

      def check_external_tools(opt, issues, warnings)
        use_aria2 = !!opt[:enable_aria2]
        wget_path = find_executable('wget')
        aria2_path = find_executable('aria2c')
        ffmpeg_path = find_executable('ffmpeg')

        if use_aria2
          report_tool('aria2c', aria2_path, required: true, issues: issues, warnings: warnings,
                                            hint: '配置 enable_aria2=true 但未找到 aria2c')
          report_tool('wget', wget_path, required: false, issues: issues, warnings: warnings)
        else
          report_tool('wget', wget_path, required: true, issues: issues, warnings: warnings,
                                         hint: '缺少 wget 将无法使用默认下载器')
          report_tool('aria2c', aria2_path, required: false, issues: issues, warnings: warnings)
        end

        report_tool('ffmpeg', ffmpeg_path, required: false, issues: issues, warnings: warnings,
                                           warn_on_missing: true,
                                           hint: '缺少 ffmpeg 将无法合并多分片视频')

        player_cmd = opt[:player].to_s.strip
        if player_cmd.empty?
          detected = %w[mpv vlc xdg-open open].find { |cmd| find_executable(cmd) }
          if detected
            puts "[OK]   本地播放器: #{detected} (#{find_executable(detected)})"
          else
            warnings << '未检测到 mpv / vlc / xdg-open，bilic play 仅能输出播放地址'
            puts '[WARN] 本地播放器: 未检测到 mpv / vlc / xdg-open'
          end
        else
          player_path = find_executable(player_cmd)
          report_tool("player (#{player_cmd})", player_path, required: false, issues: issues, warnings: warnings,
                                                             warn_on_missing: true,
                                                             hint: "配置的播放器 #{player_cmd} 未找到")
        end
      end

      def report_tool(name, path, required:, issues:, warnings:, warn_on_missing: false, hint: nil)
        if path
          puts "[OK]   #{name}: #{path}"
        elsif required
          issues << (hint || "缺少必需工具 #{name}")
          puts "[MISS] #{name}: 未安装#{"（#{hint}）" if hint}"
        elsif warn_on_missing
          warnings << (hint || "未安装 #{name}")
          puts "[WARN] #{name}: 未安装#{"（#{hint}）" if hint}"
        else
          puts "[INFO] #{name}: 未安装（可选）"
        end
      end

      def cookie_present?(opt)
        [opt[:cookie_json], opt[:cookie]].any? do |path|
          !path.to_s.empty? && File.exist?(path) && File.size(path) > 2
        end
      end

      def saucenao_key_present?(opt)
        !opt[:saucenao_api_key].to_s.strip.empty? || !ENV['SAUCENAO_API_KEY'].to_s.strip.empty?
      end

      def find_executable(cmd)
        return nil if cmd.nil? || cmd.empty?
        return cmd if cmd.include?(File::SEPARATOR) && File.executable?(cmd) && !File.directory?(cmd)

        exts = if RbConfig::CONFIG['host_os'] =~ /mswin|mingw|cygwin/i
                 ENV.fetch('PATHEXT',
                           '.EXE;.BAT;.CMD').split(';')
               else
                 ['']
               end
        ENV.fetch('PATH', '').split(File::PATH_SEPARATOR).each do |dir|
          exts.each do |ext|
            candidate = File.join(dir, "#{cmd}#{ext}")
            return candidate if File.executable?(candidate) && !File.directory?(candidate)
          end
        end
        nil
      end

      def install_aria2_linux
        linux_type = Bilibili.linux_distribution
        case linux_type
        when :debian, :deepin
          `sudo apt-get install aria2`
        when :centos
          `sudo yum install aria2`
        when :arch
          `sudo pacman -Sy aria2`
        else
          puts 'unknown linux distribution'
        end
      end

      def windows_command_check(command)
        return false unless Bilibili.os == :windows

        puts "Start check #{command}"
        result = `where #{command}`
        if result.nil? || result.to_s == ''
          true
        else
          puts "#{command} installed"
          false
        end
      end

      def linux_command_check(command)
        return false unless Bilibili.os == :linux

        puts "Start check #{command}"
        result = `sh -c \"command -v #{command}\"`
        if result.nil? || result.to_s == ''
          true
        else
          puts "#{command} installed"
          false
        end
      end
    end
  end
end
