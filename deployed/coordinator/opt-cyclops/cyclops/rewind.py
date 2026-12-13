"""Rewind window over MediaMTX's HLS ring (scrub-back without any recorder).

MediaMTX runs with `hlsAlwaysRemux` so every cam_<name> path continuously
writes ~1.5 s mpegts segments into a tmpfs ring (see mediamtx.server.yml:
`hlsDirectory: /dev/shm/mediamtx-hls`, `hlsSegmentCount: 20`). Nothing reads
the ring until a viewer scrubs back — then we assemble a short VOD playlist
from the ring's own in-flight segments, covering the time window

    [offset + duration, offset] seconds back from the newest complete segment

and terminated with `#EXT-X-ENDLIST`, so any HLS client plays it as a fixed
clip. `offset=0&duration=12` = replay the last 12 seconds. "Jump back to
live" is exactly that: drop the clip, re-attach the live feed. No recorder,
no disk beyond the tmpfs ring, no eye-side changes.

MediaMTX's `index.m3u8` is a master playlist; the real segments live in the
variant playlist it references (`main_stream.m3u8`). Segment filenames carry
a session-prefix (e.g. 02664237f627_main_seg25.ts) and rotate out with the
ring, so URLs are only minted from whatever the live playlist lists.
"""
from __future__ import annotations

import math
import os
import re

RING_ROOT = "/dev/shm/mediamtx-hls"
SEG_NAME_RE = re.compile(r"^[A-Za-z0-9_.-]+$")


def _ring_dir(name: str) -> str:
    return os.path.join(RING_ROOT, f"cam_{name}")


def _read(path: str) -> str | None:
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as f:
            return f.read()
    except OSError:
        return None


def live_playlist(name: str) -> str | None:
    """The ring's media playlist text (master → variant followed), or None
    while the ring is cold."""
    master = _read(os.path.join(_ring_dir(name), "index.m3u8"))
    if not master:
        return None
    if "#EXT-X-STREAM-INF" in master:
        for line in master.splitlines():
            line = line.strip()
            if line and not line.startswith("#"):
                # stay inside the ring dir: only ever follow a sibling file
                return _read(os.path.join(
                    _ring_dir(name), os.path.basename(line)))
        return None
    return master


def _parse(playlist: str) -> tuple[int, list[tuple[str, float]]]:
    """(media_sequence, [(uri, duration_s), ...]) for a media playlist."""
    media_seq = 0
    entries: list[tuple[str, float]] = []
    pending_dur: float | None = None
    for line in playlist.splitlines():
        line = line.strip()
        if not line:
            continue
        if line.startswith("#EXT-X-MEDIA-SEQUENCE:"):
            try:
                media_seq = int(line.split(":", 1)[1])
            except ValueError:
                pass
        elif line.startswith("#EXTINF:"):
            try:
                pending_dur = float(line.split(":", 1)[1].rstrip(","))
            except ValueError:
                pending_dur = None
        elif not line.startswith("#") and pending_dur is not None:
            entries.append((line, pending_dur))
            pending_dur = None
    return media_seq, entries


def build_window(name: str, offset_s: int, duration_s: int,
                 base_url: str) -> str | None:
    """VOD playlist for [offset+duration, offset] seconds back, by wall-clock
    segment overlap. Returns None while the ring is cold or empty in range."""
    live = live_playlist(name)
    if not live:
        return None
    media_seq, entries = _parse(live)
    if not entries:
        return None

    # Walk newest→oldest accumulating how many seconds each segment lies
    # before the end of the newest one; keep segments overlapping the window.
    elapsed = 0.0
    kept: list[tuple[int, str, float]] = []   # (index, uri, dur)
    for i in range(len(entries) - 1, -1, -1):
        uri, dur = entries[i]
        seg_end = elapsed + dur
        if elapsed >= offset_s + duration_s:
            break                      # this segment is entirely older than the window
        if seg_end > offset_s:
            kept.append((i, uri, min(dur, max(dur, 0.001))))
        elapsed = seg_end
    if not kept:
        return None
    kept.reverse()                     # oldest→newest

    base = base_url.rstrip("/")
    out = ["#EXTM3U", "#EXT-X-VERSION:3"]
    target_dur = max(1, math.ceil(max(d for _, _, d in kept)))
    out.append(f"#EXT-X-TARGETDURATION:{target_dur}")
    out.append(f"#EXT-X-MEDIA-SEQUENCE:{media_seq + kept[0][0]}")
    out.append("#EXT-X-PLAYLIST-TYPE:VOD")
    for _idx, uri, dur in kept:
        out.append(f"#EXTINF:{dur:.3f},")
        seg = os.path.basename(uri)
        out.append(uri if "://" in uri else f"{base}/seg/{seg}")
    out.append("#EXT-X-ENDLIST")
    return "\n".join(out) + "\n"


def segment_path(name: str, fname: str) -> str | None:
    """Filesystem path for one ring segment, or None if the name is unsafe."""
    if fname.startswith(".") or not SEG_NAME_RE.match(fname):
        return None
    path = os.path.join(_ring_dir(name), fname)
    if not os.path.isfile(path):
        return None
    return path