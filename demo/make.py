#!/usr/bin/env python3
"""A playlist for trying Thor without a TV provider, for Apple's reviewers above all: python3 demo/make.py FOLDER

It holds only video that anyone may use, and a guide for the next three weeks. A stream that doesn't play is left out.
Its sports channels play the same films, with made-up games in the guide: those that Core/SampleGames.swift shows in Sports.
"""
import sys
import urllib.request
from datetime import datetime, timedelta, timezone
from pathlib import Path
from urllib.parse import urljoin
from xml.sax.saxutils import escape, quoteattr

HOME = "https://github.com/KadenFreezie/Thor/releases/download/demo"
OPEN = "Short films by Blender Studio, free to share under Creative Commons Attribution: Big Buck Bunny, Sintel, Tears of Steel, Cosmos Laundromat and others."
CHANNELS = [
    # A channel around the clock, by iReplay.tv: https://ireplay.tv/blog/hls-streams-examples-streams-continuous-discontinuity-vod2live-test-video-players-app-websites/
    ("open.movies", "Open Movies", "Movies", "https://ireplay.tv/test/blender.m3u8", "Blender Open Movies", OPEN),
    ("open.movies.hd", "Open Movies 1080p", "Movies", "https://ireplay.tv/test/hd_blender.m3u8", "Blender Open Movies", OPEN),
    ("bunny", "Big Buck Bunny", "Family", "https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8", "Big Buck Bunny",
     "A giant rabbit takes on three rodents. By the Blender Foundation, Creative Commons Attribution 3.0."),
    ("steel", "Tears of Steel", "Family", "https://demo.unified-streaming.com/k8s/features/stable/video/tears-of-steel/tears-of-steel.ism/.m3u8", "Tears of Steel",
     "Warriors and scientists try to save the world in Amsterdam. By the Blender Foundation, Creative Commons Attribution 3.0."),
]
# The teams and channels of Core/SampleGames.swift: league, channel, and who meets first. A test there compares them.
CLUBS = ["Harbor City Gulls", "Ridgeline Yaks", "Copper Bay Miners", "Northfield Owls", "Red Mesa Herons", "Lakeshore Pilots", "Stonebridge Stags", "Palm Point Comets"]
SERIES = [("NFL", "Summit Sports", 0, 1), ("NBA", "Arena One", 3, 4), ("NHL", "Rink TV", 6, 7), ("Premier League", "Pitch TV", 2, 5)]


def answers(address):
    """Follows the stream down to its first piece of video. A list can still be there after the film behind it is gone."""
    here = address
    try:
        for _ in range(4):
            with urllib.request.urlopen(urllib.request.Request(here, headers={"User-Agent": "Thor/1.0"}), timeout=20) as answer:
                start = answer.read(1 << 20)
                if not start.startswith(b"#EXTM3U"):
                    # The first answer has to be a list, the last one has to be video.
                    return here != address and len(start) > 1000 and not start.lstrip().startswith(b"<")
                lines = [line.strip() for line in start.decode("utf-8", "replace").splitlines()]
                here = urljoin(answer.geturl(), next(line for line in lines if line and not line.startswith("#")))
    except (OSError, ValueError, StopIteration) as error:
        print(f"{address}: {error!r}")
    return False


def main(folder, check=answers, now=None):
    now = now or datetime.now(timezone.utc)
    folder = Path(folder)
    folder.mkdir(parents=True, exist_ok=True)
    working = [c for c in CHANNELS if check(c[3])]
    print(f"{len(working)} of {len(CHANNELS)} channels work")
    if len(working) < 2:
        sys.exit("Too few. The files stay as they were.")
    sports = []
    for i, (league, channel, away, home) in enumerate(SERIES):
        # Whichever film works.
        address = working[(i + 1) % len(working)][3]
        sports.append((channel.lower().replace(" ", "."), channel, "Sports", address, league, (away, home)))
    channels = working + sports
    lines = [f'#EXTM3U x-tvg-url="{HOME}/guide.xml"']
    for number, name, group, address, _, _ in channels:
        lines += [f'#EXTINF:-1 tvg-id="{number}" tvg-name="{name}" group-title="{group}",{name}', address]
    (folder / "thor.m3u").write_text("\n".join(lines) + "\n")

    guide = ['<?xml version="1.0" encoding="UTF-8"?>', '<tv generator-info-name="Thor demo">']
    guide += [f"<channel id={quoteattr(c[0])}><display-name>{escape(c[1])}</display-name></channel>" for c in channels]
    first = now.replace(minute=0, second=0, microsecond=0, hour=0) - timedelta(days=1)
    for number, _, _, _, title, about in channels:
        for i in range(22 * 12):
            start = first + timedelta(hours=2 * i)
            show, text = title, about
            if isinstance(about, tuple):
                on = 2 * (int(start.timestamp()) // 7200 % 4)
                away, home = (CLUBS[(club + on) % 8] for club in about)
                show, text = f"{title}: {away} at {home}", "A sample game with made-up teams. A free film by Blender Studio plays in its place."
            guide.append(f'<programme start="{start:%Y%m%d%H%M%S} +0000" stop="{start + timedelta(hours=2):%Y%m%d%H%M%S} +0000" channel={quoteattr(number)}>'
                         f"<title>{escape(show)}</title><desc>{escape(text)}</desc></programme>")
    (folder / "guide.xml").write_text("\n".join(guide + ["</tv>"]) + "\n")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "build/demo")
