<div align="center">
  <img src="docs/assets/icon.jpg" width="120" alt="bilibili-console icon" />
  <h1>bilibili-console (bilic)</h1>
  <p><strong>A feature-rich Bilibili CLI client written in Ruby</strong></p>

  <p>
    <a href="https://rubygems.org/gems/bilibili_console">
      <img src="https://img.shields.io/gem/v/bilibili_console.svg" alt="Gem Version" />
    </a>
    <img src="https://img.shields.io/badge/ruby-%3E%3D%203.2-CC342D?logo=ruby&logoColor=white" alt="Ruby >= 3.2" />
    <img src="https://img.shields.io/badge/license-MIT-blue.svg" alt="MIT License" />
  </p>

  <p>
    <a href="README.md">简体中文</a> | <strong>English</strong>
  </p>
</div>

---

## Overview

`bilibili-console` (`bilic`) is a terminal client for Bilibili built with Ruby. It brings everyday Bilibili workflows straight to your shell: QR code login, video search and local playback, resumable task-based video downloads, favorites and watch history browsing, comment extraction, daily Bilibili Manga check-in, and reverse image search via SauceNAO.

The repository also includes a Python/Click agent harness under `agent-harness/` (`cli-anything-bilic`), exposing structured `--json` output and session state management for AI agents.

## Features

- **Authentication & Account**: Terminal QR code login with automatic cookie persistence, plus user profile inspection (UID, username, level, coins, moral score).
- **Search & Local Playback**: Search videos by keyword, BV, or AV ID with sorting and cover extraction; resolve stream URLs and launch local players (`mpv`, `vlc`, or `xdg-open`) with the required anti-hotlink `Referer` header.
- **Task-Based Resumable Downloads**: Persistent task tracking in `~/.bc/tasks.json` with part selection, quality options (up to 4K / HDR), concurrent `workers`, retry/cancel controls, and automatic `ffmpeg` segment merging.
- **Favorites, History & Comments**: List and search personal favorite folders, inspect watch history, and fetch video comments or download comment images.
- **Utilities**: Daily Bilibili Manga check-in, SauceNAO reverse image search, environment diagnostics (`doctor`), and unified configuration (`config`).

---

## Requirements

- **Ruby**: `>= 3.2`
- **Optional external tools** (checked via `bilic doctor`):
  - `wget` or `aria2c` for downloading video segments
  - `ffmpeg` for merging multi-segment parts
  - `mpv` or `vlc` for local playback

## Installation

### From RubyGems

```bash
gem install bilibili_console
```

### From Source

```bash
git clone https://github.com/leejoker/bilibili-console.git
cd bilibili-console
gem build bilibili_console.gemspec
gem install --local ./bilibili_console-*.gem
```

Once installed, invoke `bilic` directly. During local development, you can also run `bundle exec ruby bin/bilic <command>`.

### Optional: Agent Harness (Python)

```bash
pip install -e agent-harness
```

---

## Configuration

Configuration is stored in `~/.bc/bilic.conf` (JSON) and merged with built-in defaults. Run `bilic config` or `bilic config --json` to inspect the active settings.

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

| Key | Default | Description |
|---|---|---|
| `proxy` | `null` | HTTP / SOCKS proxy address (e.g. `"127.0.0.1:7890"`) when direct access is restricted |
| `proxy_type` | `"http"` | Proxy protocol (`"http"` or `"socks"`) |
| `player` | `null` | Custom media player executable; auto-probes `mpv` -> `vlc` -> `xdg-open` when unset |
| `download_dir` | `~/.bc/downloads` | Target directory for downloaded videos |
| `video_qn` | `"720"` | Default quality (`240`, `360`, `480`, `720`, `720P60`, `1080`, `1080+`, `1080P60`, `4K`, `HDR`) |
| `enable_aria2` | `false` | Use `aria2c` for downloading |
| `aria_thread_num` | `3` | Number of concurrent `aria2c` download threads |
| `saucenao_api_key` | `null` | SauceNAO API key (can also be supplied via `SAUCENAO_API_KEY` env var) |
| `log_level` | `"debug"` | Logger verbosity; logs are written to `~/.bc/bilic.log` |

---

## Command Reference

| Command | Description |
|---|---|
| `bilic tree` | Print all available subcommands in a tree view |
| `bilic doctor` | Check runtime environment and external tools (`aria2c`, `wget`, `ffmpeg`) |
| `bilic config [--json]` | Display active configuration (supports `--json`) |
| `bilic login` | Render login QR code in terminal and poll until confirmed |
| `bilic user` | Show current user's UID, username, level, coins, and moral score |
| `bilic search KEYWORD` | Search videos (`--page`, `--bv`, `--av`, `--pic`, `--sort`) |
| `bilic play BVID` | Play video in a local player (`-p/--page`, `-q/--qn`, `--player`, `--no_launch`) |
| `bilic down BVID` | Task-based resumable download (`-s`, `-e`, `-p`, `-q`, `-r/--rename`, `-w/--workers`, `-l/--list`, `-R/--remove`) |
| `bilic tasks [ID]` | Manage download tasks (inspect, `--retry`, `--cancel`, `--remove`) |
| `bilic fav` | List favorite folders or search within them (`-s/--search`, `-m/--fav`, `-a/--all`) |
| `bilic history` | View watch history (`-p/--page`, `-c/--count`) |
| `bilic vc BVID` | Fetch video comments (`-p/--page`, `--pic` to download comment images) |
| `bilic manga [-i/--info]` | Daily Bilibili Manga check-in (`-i` to check status only) |
| `bilic saucenao TARGET` | Reverse image search via SauceNAO for a URL or local file (`--db`) |
| `bilic version` / `-v` | Print current `bilic` version |

---

## Usage Examples

### 1. Authentication & Profile

```bash
# Scan QR code to log in
bilic login

# Inspect current account details
bilic user
```

### 2. Search & Playback

```bash
# Search page 2 for a keyword
bilic search --page 2 av170001

# Filter by exact BV ID and save cover image
bilic search BV1zL411L75A --bv --pic

# Play part 2 at 480p in your local player
bilic play BV1zL411L75A --page 2 --qn 480

# Print stream URL only without launching a player
bilic play BV1zL411L75A --no_launch
```

### 3. Downloading & Task Management

```bash
# Download all parts (720p default, resumable)
bilic down BV1zL411L75A

# Download parts 1–5 with custom prefix and 2 concurrent workers (1–8)
bilic down BV1zL411L75A -s 1 -e 5 --rename "demo" --workers 2

# List downloaded videos sorted by size
bilic down --list

# Remove downloaded files for a BV ID (--yes skips confirmation)
bilic down BV1zL411L75A --remove --yes
```

Downloads are tracked per segment in `~/.bc/tasks.json`:

```bash
# List all tasks
bilic tasks

# Inspect per-segment status and size for a task
bilic tasks <task-id>

# Retry failed segments (or merge after installing ffmpeg)
bilic tasks <task-id> --retry

# Cancel a running task / remove task record (keeps downloaded files)
bilic tasks <task-id> --cancel
bilic tasks <task-id> --remove
```

### 4. Favorites, Watch History & Comments

```bash
# List favorite folders or search inside them
bilic fav
bilic fav --search "Ruby"
bilic fav --fav <fav_id> --page_size 20 --page_num 1 --all

# View recent watch history
bilic history --page 1 --count 20

# Fetch video comments or download comment images
bilic vc BV1zL411L75A --page 1
bilic vc BV1zL411L75A --pic
```

### 5. Manga Check-in & SauceNAO

```bash
# Perform daily manga check-in / check status only
bilic manga
bilic manga --info

# Reverse image search (requires saucenao_api_key)
bilic saucenao https://i0.hdslb.com/bfs/archive/xxx.jpg
bilic saucenao ./cover.jpg --db 999
```

---

## Release Notes

### 0.0.4
- Added `doctor` environment diagnostics
- Added `aria2c` download support and custom filename prefix (`--rename`)
- Added video comment fetching (`vc`) and comment image downloading (`--pic`)
- Added downloaded item management (`--list` / `--remove`)
- Added watch history (`history`), local player playback (`play`), and SauceNAO search (`saucenao`)
- Added task-based downloads with resume, retry, cancel, and concurrent workers

### 0.0.3
- Daily Bilibili Manga check-in
- Terminal QR code login and user profile inspection
- BV video download with part selection and segment merging
- Favorite folder listing and search
- Global video search and cover extraction

---

## Dependencies & Acknowledgments

### Ruby Gems
- [thor](https://github.com/rails/thor)
- [nokogiri](https://github.com/sparklemotion/nokogiri)
- [rqrcode](https://github.com/whomwah/rqrcode/)
- [rubyzip](https://github.com/rubyzip/rubyzip)
- [socksify](https://github.com/astro/socksify-ruby)

### References
- [bilibili-API-collect](https://github.com/SocialSisterYi/bilibili-API-collect) — Comprehensive Bilibili API documentation
- [Bilibili-Manga](https://github.com/xkk2333/Bilibili-Manga) — Reference for the Bilibili Manga check-in endpoint

## License

Released under the [MIT License](LICENSE).
