<div align="center">
  <img src="docs/assets/icon.jpg" width="120" alt="bilibili-console icon" />
  <h1>bilibili-console (bilic)</h1>
  <p><strong>功能丰富的 Bilibili 终端命令行客户端</strong></p>

  <p>
    <a href="https://rubygems.org/gems/bilibili_console">
      <img src="https://img.shields.io/gem/v/bilibili_console.svg" alt="Gem Version" />
    </a>
    <img src="https://img.shields.io/badge/ruby-%3E%3D%203.2-CC342D?logo=ruby&logoColor=white" alt="Ruby >= 3.2" />
    <img src="https://img.shields.io/badge/license-MIT-blue.svg" alt="MIT License" />
  </p>

  <p>
    <strong>简体中文</strong> | <a href="README_EN.md">English</a>
  </p>
</div>

---

## 简介

`bilibili-console`（CLI 命令为 `bilic`）是一个基于 Ruby 开发的 Bilibili 命令行客户端。它把日常使用 B 站的高频操作带入终端：扫码登录、视频检索与播放、任务化断点续传下载、收藏夹与观看历史管理、评论抓取、漫画每日签到以及以图搜图等。

同时，仓库在 `agent-harness/` 下提供了基于 Python Click 的 `cli-anything-bilic` 封装，便于 AI Agent 以 `--json` 结构化格式安全调用 `bilic`。

## 核心特性

- **账号与鉴权**：终端二维码扫码登录，自动持久化 Cookie，支持查看用户信息（UID、昵称、等级、硬币、道德值）。
- **视频搜索与播放**：支持关键词/BV/AV 搜索、排序、封面保存；支持自动解析播放流并调用本地播放器（`mpv` / `vlc` / `xdg-open`），自动注入防盗链 `Referer`。
- **任务化断点续传下载**：基于 `~/.bc/tasks.json` 管理下载任务，支持指定分 P 或分 P 范围、清晰度选择（最高支持 4K / HDR）、多并发 `workers`、失败重试、任务取消与 `ffmpeg` 自动合并。
- **社区与个人数据**：查看与检索个人收藏夹、浏览观看历史、获取视频评论区及评论配图。
- **实用扩展**：哔哩哔哩漫画每日签到、SauceNAO 以图搜图、运行环境诊断（`doctor`）与统一配置管理（`config`）。

---

## 环境要求

- **Ruby**：`>= 3.2`
- **可选外部工具**（按需安装，可通过 `bilic doctor` 检测）：
  - `wget` / `aria2c`：视频分片下载
  - `ffmpeg`：多分段视频合并
  - `mpv` / `vlc`：本地视频播放

## 安装

### 方式一：从 RubyGems 安装

```bash
gem install bilibili_console
```

### 方式二：从源码构建安装

```bash
git clone https://github.com/leejoker/bilibili-console.git
cd bilibili-console
gem build bilibili_console.gemspec
gem install --local ./bilibili_console-*.gem
```

安装完成后即可在终端使用 `bilic` 命令；开发调试期间也可直接通过 `bundle exec ruby bin/bilic <command>` 运行。

### 可选：安装 Agent Harness（Python）

```bash
pip install -e agent-harness
```

---

## 配置说明

配置文件位于 `~/.bc/bilic.conf`（JSON 格式），启动时会自动与默认配置合并。可通过 `bilic config` 或 `bilic config --json` 查看当前生效配置。

```json
{
  "proxy": "127.0.0.1:7890",
  "proxy_type": "http",
  "player": "mpv",
  "download_dir": "~/.bc/downloads",
  "video_qn": "720",
  "enable_aria2": false,
  "aria_thread_num": 3,
  "saucenao_api_key": "your_api_key"
}
```

| 配置项 | 默认值 | 说明 |
|---|---|---|
| `proxy` | `null` | HTTP / SOCKS 代理地址（例如 `"127.0.0.1:7890"`），直连受限时建议配置 |
| `proxy_type` | `"http"` | 代理协议类型，支持 `"http"` / `"socks"` |
| `player` | `null` | 自定义播放器路径或命令；留空按 `mpv` -> `vlc` -> `xdg-open` 顺序探测 |
| `download_dir` | `~/.bc/downloads` | 视频下载存储目录 |
| `video_qn` | `"720"` | 默认清晰度（`240`、`360`、`480`、`720`、`720P60`、`1080`、`1080+`、`1080P60`、`4K`、`HDR`） |
| `enable_aria2` | `false` | 是否启用 `aria2c` 进行下载 |
| `aria_thread_num` | `3` | `aria2c` 并发下载线程数 |
| `saucenao_api_key` | `null` | SauceNAO API Key（也可通过环境变量 `SAUCENAO_API_KEY` 提供） |
| `log_level` | `"debug"` | 日志级别，日志写入 `~/.bc/bilic.log` |

---

## 命令参考

| 命令 | 说明 |
|---|---|
| `bilic tree` | 树形列出所有可用子命令 |
| `bilic doctor` | 检测运行环境与外部依赖（`aria2c`、`wget`、`ffmpeg`） |
| `bilic config [--json]` | 查看当前生效配置（支持 `--json` 输出） |
| `bilic login` | 终端打印二维码并轮询扫码登录，成功后持久化 Cookie |
| `bilic user` | 查看当前登录用户的 UID、昵称、等级、硬币与道德值 |
| `bilic search KEYWORD` | 搜索视频（`--page`, `--bv`, `--av`, `--pic`, `--sort`） |
| `bilic play BVID` | 启动本地播放器播放视频（`-p/--page`, `-q/--qn`, `--player`, `--no_launch`） |
| `bilic down BVID` | 任务化断点续传下载（`-s`, `-e`, `-p`, `-q`, `-r/--rename`, `-w/--workers`, `-l/--list`, `-R/--remove`） |
| `bilic tasks [ID]` | 管理下载任务（详情查看、`--retry`, `--cancel`, `--remove`） |
| `bilic fav` | 查看收藏夹列表，或使用 `-s/--search` 在收藏夹内检索视频 |
| `bilic history` | 查看观看历史记录（`-p/--page`, `-c/--count`） |
| `bilic vc BVID` | 获取视频评论区内容（`-p/--page`, `--pic` 下载评论图片） |
| `bilic manga [-i/--info]` | 哔哩哔哩漫画每日签到（`-i` 仅查看签到状态） |
| `bilic saucenao TARGET` | SauceNAO 以图搜图，支持图片 URL 或本地文件路径（`--db`） |
| `bilic version` / `-v` | 查看当前 `bilic` 版本 |

---

## 常用示例

### 1. 登录与账号信息

```bash
# 二维码扫码登录
bilic login

# 查看当前登录用户信息
bilic user
```

### 2. 搜索与在线播放

```bash
# 关键词搜索第 2 页
bilic search --page 2 av170001

# 精确查看指定 BV 并保存封面
bilic search BV1zL411L75A --bv --pic

# 调用本地播放器播放第 2 分P（480P）
bilic play BV1zL411L75A --page 2 --qn 480

# 仅输出直链地址，不启动播放器
bilic play BV1zL411L75A --no_launch
```

### 3. 视频下载与任务管理

```bash
# 下载全部分 P（默认 720P，支持断点续传）
bilic down BV1zL411L75A

# 下载指定分 P 范围并重命名，启用 2 个并发 worker（1–8）
bilic down BV1zL411L75A -s 1 -e 5 --rename "demo" --workers 2

# 列出已下载的视频（按体积排序）
bilic down --list

# 删除指定 BV 的已下载目录（--yes 跳过确认）
bilic down BV1zL411L75A --remove --yes
```

下载按任务执行，状态持久化在 `~/.bc/tasks.json`：

```bash
# 列出所有下载任务
bilic tasks

# 查看单个任务各分片状态
bilic tasks <task-id>

# 重试失败分片（或安装 ffmpeg 后重新合并）
bilic tasks <task-id> --retry

# 取消正在运行的任务 / 删除任务记录（保留已下载文件）
bilic tasks <task-id> --cancel
bilic tasks <task-id> --remove
```

### 4. 收藏夹、历史记录与评论

```bash
# 列出收藏夹 / 在收藏夹内搜索
bilic fav
bilic fav --search "Ruby"
bilic fav --fav <fav_id> --page_size 20 --page_num 1 --all

# 查看最近观看历史
bilic history --page 1 --count 20

# 获取视频评论（或下载评论图片）
bilic vc BV1zL411L75A --page 1
bilic vc BV1zL411L75A --pic
```

### 5. 漫画签到与以图搜图

```bash
# 漫画每日签到 / 仅查看签到状态
bilic manga
bilic manga --info

# SauceNAO 以图搜图（需配置 saucenao_api_key）
bilic saucenao https://i0.hdslb.com/bfs/archive/xxx.jpg
bilic saucenao ./cover.jpg --db 999
```

---

## 更新日志

### 0.0.4
- 新增 `doctor` 环境诊断命令
- 支持 `aria2c` 下载与下载文件重命名
- 支持获取视频评论区内容及下载评论图片
- 支持已下载项管理（`--list` / `--remove`）
- 新增观看历史记录查询（`history`）
- 新增本地播放器播放（`play`）
- 新增 SauceNAO 以图搜图（`saucenao`）
- 下载全面任务化（断点续传、失败重试、取消、并发 workers）

### 0.0.3
- 哔哩哔哩漫画每日签到
- B 站终端二维码扫码登录与个人信息查看
- 按 BV 下载视频（指定分 P、范围选择、分片合并）
- 个人收藏夹查看与检索
- 全局视频搜索与视频封面提取

---

## 依赖与致谢

### 核心 Gem 依赖
- [thor](https://github.com/rails/thor)
- [nokogiri](https://github.com/sparklemotion/nokogiri)
- [rqrcode](https://github.com/whomwah/rqrcode/)
- [rubyzip](https://github.com/rubyzip/rubyzip)
- [socksify](https://github.com/astro/socksify-ruby)

### 参考项目
- [bilibili-API-collect](https://github.com/SocialSisterYi/bilibili-API-collect) — 感谢详尽的 B 站接口文档支持
- [Bilibili-Manga](https://github.com/xkk2333/Bilibili-Manga) — 参考了 B 站漫画签到接口

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。
