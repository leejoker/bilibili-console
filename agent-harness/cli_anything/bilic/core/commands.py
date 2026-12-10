"""Command layer: build bilic argv, invoke the real CLI, parse its text output.

Every public function returns one JSON-ready envelope:

    {"ok": bool, "command": str, "dry_run": bool,
     "upstream": {"binary", "argv", "exit_code", "executed", ...},
     "data": {...}}                 # when ok
    {"ok": False, "error": {"kind", "message", ...}}   # on failure

Mutating commands (login, down, manga without --info, and the picture-download
variants) are never executed under --dry-run: the only thing dry-run can prove
is the exact argv that would have run.
"""

from ..utils import bilic_backend
from . import config_view as config_view_mod
from . import parsers

import json

DRY_RUN_NOTE = "dry-run: bilic was not invoked and no session state was written"


def _tail(text, limit=2000):
    text = text or ""
    if len(text) <= limit:
        return text
    return text[-limit:]


def _upstream(result):
    return {
        "binary": result["binary"],
        "argv": result["argv"],
        "exit_code": result["exit_code"],
        "executed": True,
        "duration_ms": result["duration_ms"],
        "stdout_bytes": len(result["stdout"].encode("utf-8")),
        "stderr_tail": _tail(result["stderr"]),
    }


def _dry_run(command, args):
    binary = bilic_backend.find_bilic()
    return {
        "ok": True,
        "command": command,
        "dry_run": True,
        "upstream": {
            "binary": binary,
            "argv": [binary, *args],
            "executed": False,
            "exit_code": None,
        },
        "note": DRY_RUN_NOTE,
    }


def _execute(command, args, parser=None, timeout=bilic_backend.DEFAULT_TIMEOUT, mutating=False, dry_run=False):
    if dry_run and mutating:
        return _dry_run(command, args)

    result = bilic_backend.run_bilic(args, timeout=timeout)
    payload = {
        "ok": result["ok"],
        "command": command,
        "dry_run": bool(dry_run),
        "upstream": _upstream(result),
    }
    if result["ok"]:
        payload["data"] = parser(result["stdout"]) if parser else {"stdout": result["stdout"]}
    else:
        payload["error"] = {
            "kind": result["error_kind"],
            "message": result["error"],
            "stdout_excerpt": _tail(result["stdout"], 1000),
        }
    return payload


def tree(dry_run=False):
    """Thor command tree (introspection - no network, no account needed)."""
    return _execute("tree", ["tree"], parser=parsers.parse_tree, dry_run=dry_run)


def doctor(dry_run=False):
    """Environment check.

    bilic's doctor only verifies the wget/aria2 download helpers and is a no-op
    off Windows, so the honest payload records the real invocation plus the
    effective application config.
    """
    payload = _execute("doctor", ["doctor"], parser=parsers.parse_doctor, dry_run=dry_run)
    payload["environment"] = {
        "config": config_view_mod.config_view(),
        "note": (
            "bilic doctor only checks the wget/aria2 download helpers "
            "(lib/bilibili_console/util/doctor_utils.rb) and does nothing on Linux; "
            "an empty output list with exit code 0 is the real result."
        ),
    }
    return payload


def login(timeout=180, dry_run=False):
    """Login with a QR code. Blocks until the code is scanned."""
    return _execute(
        "login",
        ["login"],
        parser=parsers.parse_login,
        timeout=timeout,
        mutating=True,
        dry_run=dry_run,
    )


def user(dry_run=False):
    """Account profile (needs a valid cookie in ~/.bc/cookie.json)."""
    return _execute("user", ["user"], parser=parsers.parse_user, dry_run=dry_run)


def search(keyword, page=None, sort=None, bv=False, av=False, pic=False, dry_run=False):
    """Search bilibili videos."""
    args = ["search", str(keyword)]
    if page is not None:
        args += ["--page", str(page)]
    if sort:
        args += ["--sort", str(sort)]
    if bv:
        args.append("--bv")
    if av:
        args.append("--av")
    if pic:
        args.append("--pic")
    return _execute(
        "search",
        args,
        parser=lambda text: {"results": parsers.parse_search(text)},
        timeout=300,
        mutating=bool(pic),
        dry_run=dry_run,
    )


def down(
    video_id,
    start=None,
    end=None,
    page=None,
    qn=None,
    fmt=None,
    rename=None,
    danmaku=False,
    subtitle=False,
    audio_only=False,
    list_downloads=False,
    dry_run=False,
):
    """Download a video by BV/av id (or list downloads with --list)."""
    args = ["down", str(video_id)]
    if start is not None:
        args += ["--start", str(start)]
    if end is not None:
        args += ["--end", str(end)]
    if page is not None:
        args += ["--page", str(page)]
    if qn is not None:
        args += ["--qn", str(qn)]
    if fmt is not None:
        args += ["--format", str(fmt)]
    if rename:
        args += ["--rename", str(rename)]
    if danmaku:
        args.append("--danmaku")
    if subtitle:
        args.append("--subtitle")
    if audio_only:
        args.append("--audio-only")
    if list_downloads:
        args.append("--list")
    return _execute(
        "down",
        args,
        parser=lambda text: {"output_lines": [line for line in (text or "").splitlines() if line.strip()]},
        timeout=1800,
        mutating=not list_downloads,
        dry_run=dry_run,
    )


def fav(search=None, favorite=None, page_size=None, page_num=None, all_fav=False, dry_run=False):
    """Favourite folders, or media inside them."""
    args = ["fav"]
    if search:
        args += ["--search", str(search)]
    if favorite:
        args += ["--fav", str(favorite)]
    if page_size is not None:
        args += ["--page-size", str(page_size)]
    if page_num is not None:
        args += ["--page-num", str(page_num)]
    if all_fav:
        args.append("--all")
    return _execute("fav", args, parser=parsers.parse_fav, timeout=300, dry_run=dry_run)


def vc(oid, page=None, root=None, pic=False, dry_run=False):
    """Video comments (or download the pictures inside them)."""
    args = ["vc", str(oid)]
    if page is not None:
        args += ["--page", str(page)]
    if root is not None:
        args += ["--root", str(root)]
    if pic:
        args.append("--pic")
    return _execute(
        "vc",
        args,
        parser=parsers.parse_vc,
        timeout=300,
        mutating=bool(pic),
        dry_run=dry_run,
    )


def comment(action, target, content, root=None, parent=None, undo=False, dry_run=False):
    """Add, reply to, like, or delete a video comment (mutating)."""
    args = ["comment", str(action), str(target), str(content), "--json"]
    if root is not None:
        args += ["--root", str(root)]
    if parent is not None:
        args += ["--parent", str(parent)]
    if undo:
        args.append("--undo")
    return _execute("comment", args, parser=_parse_json_output, timeout=60, mutating=True, dry_run=dry_run)


def manga(info=False, dry_run=False):
    """Manga check-in (mutates the remote account) or its status with --info."""
    args = ["manga"]
    if info:
        args.append("--info")
    return _execute(
        "manga",
        args,
        parser=parsers.parse_manga,
        mutating=not info,
        dry_run=dry_run,
    )


def _parse_json_output(text):
    text = (text or "").strip()
    if not text:
        return {}
    return json.loads(text)


def play(
    video_id,
    page=None,
    qn=None,
    player=None,
    fmt=None,
    danmaku=False,
    subtitle=False,
    audio_only=False,
    report=False,
    no_launch=False,
    dry_run=False,
):
    """Resolve playable stream URL(s) and optionally launch a local player."""
    args = ["play", str(video_id), "--json"]
    if page is not None:
        args += ["--page", str(page)]
    if qn is not None:
        args += ["--qn", str(qn)]
    if player:
        args += ["--player", str(player)]
    if fmt:
        args += ["--format", str(fmt)]
    if danmaku:
        args.append("--danmaku")
    if subtitle:
        args.append("--subtitle")
    if audio_only:
        args.append("--audio-only")
    if report:
        args.append("--report")
    if no_launch:
        args.append("--no-launch")
    return _execute(
        "play",
        args,
        parser=_parse_json_output,
        timeout=120,
        mutating=not no_launch,
        dry_run=dry_run,
    )


def tasks(task_id=None, retry=False, cancel=False, remove=False, yes=False, workers=None, dry_run=False):
    """List, inspect, retry, cancel, or remove download tasks."""
    args = ["tasks"]
    if task_id is not None:
        args.append(str(task_id))
    if retry:
        args.append("--retry")
    if cancel:
        args.append("--cancel")
    if remove:
        args.append("--remove")
    if yes:
        args.append("--yes")
    if workers is not None:
        args += ["--workers", str(workers)]
    args.append("--json")
    mutating = bool(retry or cancel or remove)
    return _execute(
        "tasks",
        args,
        parser=_parse_json_output,
        timeout=1800 if retry else 120,
        mutating=mutating,
        dry_run=dry_run,
    )


def history(page=None, count=None, report=None, progress=None, cid=None, dry_run=False):
    """Fetch watch history records or report playback progress."""
    args = ["history", "--json"]
    if page is not None:
        args += ["--page", str(page)]
    if count is not None:
        args += ["--count", str(count)]
    if report:
        args += ["--report", str(report)]
    if progress is not None:
        args += ["--progress", str(progress)]
    if cid is not None:
        args += ["--cid", str(cid)]
    return _execute("history", args, parser=_parse_json_output, timeout=120, mutating=bool(report), dry_run=dry_run)


def saucenao(target, db=None, dry_run=False):
    """Reverse image search via SauceNAO."""
    args = ["saucenao", str(target), "--json"]
    if db is not None:
        args += ["--db", str(db)]
    return _execute("saucenao", args, parser=_parse_json_output, timeout=120, dry_run=dry_run)


def feed(feed_type=None, page=None, offset=None, dry_run=False):
    """Fetch dynamic feed of followed uploaders."""
    args = ["feed", "--json"]
    if feed_type:
        args += ["--type", str(feed_type)]
    if page is not None:
        args += ["--page", str(page)]
    if offset:
        args += ["--offset", str(offset)]
    return _execute("feed", args, parser=_parse_json_output, timeout=120, dry_run=dry_run)


def toview(action="list", target=None, viewed=False, dry_run=False):
    """List or manage watch-later (toview) entries."""
    args = ["toview", str(action)]
    if target is not None:
        args.append(str(target))
    if viewed:
        args.append("--viewed")
    args.append("--json")
    mutating = action != "list"
    return _execute("toview", args, parser=_parse_json_output, timeout=120, mutating=mutating, dry_run=dry_run)


def bangumi(bangumi_id, info=False, page=None, qn=None, fmt=None, player=None, danmaku=False, subtitle=False, no_launch=False, dry_run=False):
    """Inspect or play a bangumi season/episode (epXXX / ssXXX)."""
    args = ["bangumi", str(bangumi_id), "--json"]
    if info:
        args.append("--info")
    if page is not None:
        args += ["--page", str(page)]
    if qn is not None:
        args += ["--qn", str(qn)]
    if fmt:
        args += ["--format", str(fmt)]
    if player:
        args += ["--player", str(player)]
    if danmaku:
        args.append("--danmaku")
    if subtitle:
        args.append("--subtitle")
    if no_launch:
        args.append("--no-launch")
    mutating = not (info or no_launch)
    return _execute("bangumi", args, parser=_parse_json_output, timeout=120, mutating=mutating, dry_run=dry_run)


def like(bvid, undo=False, dry_run=False):
    """Like (or unlike) a video."""
    args = ["like", str(bvid), "--json"]
    if undo:
        args.append("--undo")
    return _execute("like", args, parser=_parse_json_output, timeout=60, mutating=True, dry_run=dry_run)


def coin(bvid, num=1, select_like=False, dry_run=False):
    """Give 1 or 2 coins to a video."""
    args = ["coin", str(bvid), "--num", str(num), "--json"]
    if select_like:
        args.append("--like")
    return _execute("coin", args, parser=_parse_json_output, timeout=60, mutating=True, dry_run=dry_run)


def triple(bvid, dry_run=False):
    """Like + coin + favourite a video."""
    return _execute("triple", ["triple", str(bvid), "--json"], parser=_parse_json_output, timeout=60, mutating=True, dry_run=dry_run)


def checkin(share=None, dry_run=False):
    """Show daily experience reward status or report daily share."""
    args = ["checkin", "--json"]
    if share:
        args += ["--share", str(share)]
    return _execute("checkin", args, parser=_parse_json_output, timeout=60, mutating=bool(share), dry_run=dry_run)


def config():
    """Read-only view of ~/.bc/bilic.conf (no bilic invocation)."""
    view = config_view_mod.config_view()
    return {"ok": True, "command": "config", "dry_run": False, "data": view}
