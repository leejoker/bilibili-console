# bilibili-console Agent Guide

Ruby gem + Thor CLI (`bilic`) for bilibili, plus an agent harness under `agent-harness/` (Python/Click) that drives the real `bilic`.

## Environment
- Ruby 4.0.10 (mise) / Bundler 4.0.20; gems resolve from `https://rubygems.org` (`.bundle/config` only sets `BUNDLE_WITHOUT`).
- Python 3.14 with `click`, `prompt_toolkit`, `pytest` for the harness.
- This host cannot reach bilibili directly. `~/.bc/bilic.conf` must hold the proxy, e.g. `{"proxy": "127.0.0.1:7890"}`; `bilic config --json` / `cli-anything-bilic --json config` prints the effective value.

## Build & run
- From source: `bundle exec ruby bin/bilic <command>` (no install needed while iterating).
- Build/install the gem: `gem build bilibili_console.gemspec && gem install --local ./bilibili_console-0.0.3.gem && rm ./bilibili_console-0.0.3.gem`.
- After changing `lib/`, reinstall the gem — the `bilic` on `PATH` keeps running the previously installed copy.
- File permissions: Ensure repo files are world-readable (`chmod -R a+r agent-harness lib`) to avoid `not world-readable` warnings during `gem build`.
- Harness install: `pip install -e agent-harness --user --break-system-packages` (Debian Python is EXTERNALLY-MANAGED).

## Test & lint
- Ruby test suite is empty: `bundle exec rake spec` → `0 examples, 0 failures`. Do not claim behavioural coverage from it.
- Lint: `bundle exec rubocop lib`. Caveat: the repo ships `rubocop.yml`, but RuboCop only auto-loads `.rubocop.yml`, so the shipped config is ignored and the run uses defaults (~131 offenses, mostly `Style/FrozenStringLiteralComment`).
- Syntax check any edited file: `ruby -c <file>`.
- Harness tests: `cd agent-harness && CLI_ANYTHING_FORCE_INSTALLED=1 python3 -m pytest cli_anything/bilic/tests -v --tb=short` (82 cases: 63 offline unit tests + 19 real-backend/installed-CLI tests).

## Configuration (`~/.bc/bilic.conf`)
Configuration defaults merge with `~/.bc/bilic.conf` (JSON format). Run `bilic config` or `bilic config --json` to inspect effective settings.
- `proxy`: HTTP/SOCKS 代理地址（例如 `"127.0.0.1:7890"`）。
- `proxy_type`: 代理协议类型，默认 `'http'`（支持 `'socks'`）。
- `player`: 自定义播放器可执行程序路径或名称。未配置时按 `mpv` -> `vlc` -> `xdg-open` 顺序探测。
- `download_dir`: 视频下载存储目录（默认 `~/.bc/downloads`）。
- `video_qn`: 默认清晰度标识（默认 `'720'`，可选 `'240'`, `'360'`, `'480'`, `'720'`, `'720P60'`, `'1080'`, `'1080+'`, `'1080P60'`, `'4K'`, `'HDR'`）。
- `saucenao_api_key`: SauceNAO 图像检索 API Key（供 `bilic saucenao` 使用）。
- `enable_aria2`: 是否启用 aria2 进行下载（布尔值，默认 `false`）。
- `aria_thread_num`: aria2 并发下载线程数（默认 `3`）。
- `log_level`: 日志输出级别（默认 `'debug'`，日志写入 `~/.bc/bilic.log`）。

## Command Reference
| 命令 | 描述与关键参数 |
|---|---|
| `bilic tree` | 树形列出所有可用子命令 |
| `bilic doctor` | 检测运行环境与外部工具（aria2c, wget, ffmpeg） |
| `bilic login` | 终端输出二维码字符并轮询扫码登录，登录成功后持久化 cookie |
| `bilic user` | 查看当前登录用户的 UID、昵称、等级、硬币及道德值 |
| `bilic config [--json]` | 查看当前生效配置（支持 `--json` 输出） |
| `bilic search KEYWORD` | 搜索视频，可选 `--page`, `--bv`, `--av`, `--pic`, `--sort` |
| `bilic play BVID` | 启动本地播放器播放指定视频，支持 `-p/--page`, `-q/--qn`, `--player`, `--no-launch` |
| `bilic down BVID` | 断点续传任务化下载，支持 `-s/--start`, `-e/--end`, `-p/--page`, `-q/--qn`, `-w/--workers`, `-l/--list`, `-R/--remove` |
| `bilic tasks [ID]` | 任务管理，支持列表查看、单个详情、`--retry`, `--cancel`, `--remove` |
| `bilic fav` | 查看用户收藏夹列表，或使用 `-s/--search` 在收藏夹内搜索视频 |
| `bilic history` | 查看观看历史记录，支持 `-p/--page`, `-c/--count` |
| `bilic vc BVID` | 获取指定视频评论区，支持 `-p/--page`, `--pic` |
| `bilic saucenao TARGET` | SauceNAO 以图搜图，参数为图片 URL 或本地路径，支持 `--db` |
| `bilic manga [-i/--info]` | 哔哩哔哩漫画每日签到，`-i` 仅查看签到状态 |
| `bilic version` / `-v` | 查看当前 gem 版本 |

## Layout
- `bin/bilic` — Thor 入口，声明所有 CLI 命令与参数选项。
- `lib/bilibili_console/`:
  - `http/http.rb` — Net::HTTP 客户端封装、代理通道装配、反爬风控拦截与自定义异常处理。
  - `api.rb` — B 站各业务接口 URL 常量与参数构建。
  - `config.rb` — 默认配置定义、`~/.bc` 路径初始化及 `$log` Logger 配置。
  - `download_task.rb` — 下载任务模型与管理器，处理 `~/.bc/tasks.json` 文件锁、多分片断点续传（wget）与 ffmpeg 合并。
  - `local_player.rb` — 本地播放器发现与调用逻辑，负责注入必须的 `Referer: https://www.bilibili.com/` 防盗链标头。
  - `history.rb` / `video_history.rb` — 观看历史记录数据模型与 API 查询。
  - `saucenao.rb` — SauceNAO 搜图 API 请求封装与结果解析。
  - `login.rb` — 二维码生成、终端打印及登录轮询状态机。
  - `search.rb` — 关键词搜索及结果结构体包装。
  - `video.rb` / `video_comment.rb` — 视频详情、播放流提取及评论区解析。
  - `fav.rb` — 收藏夹信息获取与收藏夹内检索。
  - `manga.rb` — 漫画签到业务。
  - `base/` — 实体基类（`BiliObject`）。
- `agent-harness/` — `cli_anything/bilic/{bilic_cli.py, core/, utils/, tests/}`；基于 Click 的 Agent Harness，驱动宿主 `bilic` 二进制提供结构化 JSON 输出与会话状态管理。

## Conventions
- Ruby: two-space indent, single quotes, `# frozen_string_literal: true` at the top of `lib/` files, `$log` (Logger) for diagnostics.
- Upstream failures raise typed errors: `BiliHttp::RequestBlockedError` (risk control) or `BiliHttp::ApiError` (non-zero business code). Do not let raw `JSON::ParserError`/`NoMethodError` escape.
- Never redefine `Kernel#raise`/`fail` in `bin/bilic` — it masks real exceptions (this bit us once).
- Harness: PEP 420 namespace (`cli_anything/` has no `__init__.py`), every command supports `--json`, mutating commands support `--dry-run` and write session state through `core/session.py` (flock). `--dry-run` on mutations must execute nothing.
- No `preview` group: the target owns no local renderable state; documented in `agent-harness/README` and `SKILL.md`.
- Commit messages: Chinese, `<type>: <subject>` with feat/fix/docs/style/refactor/test/chore, subject ≤50 chars, no trailing period.

## Known gotchas
- bilibili risk control answers either an HTML challenge page or JSON `{"code":-412,"message":"request was banned"}`. The HTTP client retries 2× (3 s) then raises `RequestBlockedError`. Bursts of requests get banned for minutes — probe with single calls, not loops.
- Requests need the full browser header set (modern UA + `Accept`/`Accept-Language`/`sec-ch-ua*`/`sec-fetch-*`, `Origin`, `Referer` with trailing slash). Changing only the UA does not help.
- Login polling codes: `0` success, `86101` 未扫码, `86090` 已扫码未确认, `86038` 过期. Cookies are saved only after a confirmed login; the QR poster is spawned in the background so polling starts immediately.
- rubyzip 3.x removed `Zip::InputStream#glob`; iterate `get_next_entry` and match `entry.name`.
- Ruby 4.0 no longer ships `logger` as a default gem — it is an explicit gemspec dependency.
- `https_proxy`/`HTTPS_PROXY` env vars are ignored by the current `Net::HTTP.start` call path; only the `proxy` key in `~/.bc/bilic.conf` is honoured.
- B站 CDN 播放直链必须带 `Referer: https://www.bilibili.com/`，裸 GET 一律 403（实测 471 字节 edge 错误页）。`bilibili_console/local_player.rb` 给 mpv/vlc 注入该头，其它播放器只拿到裸地址。
- `bilic play` 默认依次找 `mpv` / `vlc` / `xdg-open`，Windows 上没有 `xdg-open`，所以要么装 mpv/vlc，要么在 `~/.bc/bilic.conf` 里配 `"player"`。
- Downloads are task-based: state lives in `~/.bc/tasks.json` (locked writes, see `download_task.rb`), segments resume with `wget -c`, and multi-segment pages merge with `ffmpeg` — missing ffmpeg raises a clear error instead of silently producing nothing. Task management: `bilic tasks [<id>] [--retry|--cancel|--remove]`.

## Verify before claiming done
1. `ruby -c` on every changed Ruby file.
2. `bundle exec ruby bin/bilic tree` — offline smoke test of the CLI wiring.
3. Network paths (`search`, `user`, `fav`): one call through the configured proxy; treat `-412` as rate limiting, not as a code bug.
4. Harness changes: run the pytest command above with `CLI_ANYTHING_FORCE_INSTALLED=1`.
