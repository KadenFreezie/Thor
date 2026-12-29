#!/usr/bin/env python3
"""The scores server for Thor.

It alone talks to TheSportsDB, holds the key, and keeps the answers. Every Apple TV reads those saved answers, so
TheSportsDB is asked just as often for one viewer as for ten thousand. Needs Python 3.9 or later and nothing else.

    GET /v1/day/20261227.json                 every league's games on that day, on the American east coast
    GET /v1/teams/football/nfl.json           the teams of a league
    GET /v1/table/soccer/eng.1.json           its table
    GET /v1/tables.json                       the leagues that have one
    GET /status                               how it is doing, for the server itself only

Settings come from the environment, which on Ubuntu is /etc/thor-scores.env. See README.md.
"""
import gzip
import hashlib
import json
import logging
import os
import re
import signal
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from collections import deque
from datetime import date, datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from zoneinfo import ZoneInfo

log = logging.getLogger("thor-scores")
EAST = ZoneInfo("America/New_York")
FREE_KEYS = {"123", "3"}

# Thor's name for a league, and TheSportsDB's number, name and sport for it.
LEAGUES = {
    "football/nfl": (4391, "NFL", "American Football"),
    "football/college-football": (4479, "NCAA Division 1 Football", "American Football"),
    "football/ufl": (5434, "UFL", "American Football"),
    "football/cfl": (4405, "CFL", "American Football"),
    "basketball/nba": (4387, "NBA", "Basketball"),
    "basketball/wnba": (4516, "WNBA", "Basketball"),
    "basketball/mens-college-basketball": (4607, "NCAA Division I Basketball Mens", "Basketball"),
    "basketball/womens-college-basketball": (5789, "NCAA Division I Basketball Women", "Basketball"),
    "basketball/nba-development": (4388, "NBA G League", "Basketball"),
    "basketball/nbl": (4434, "Australian NBL", "Basketball"),
    "basketball/fiba": (4549, "FIBA Basketball World Cup", "Basketball"),
    "hockey/nhl": (4380, "NHL", "Ice Hockey"),
    "hockey/pwhl": (5928, "American PWHL", "Ice Hockey"),
    "hockey/mens-college-hockey": (5346, "NCAA Division 1 Ice Hockey", "Ice Hockey"),
    "baseball/mlb": (4424, "MLB", "Baseball"),
    "baseball/world-baseball-classic": (5755, "World Baseball Classic", "Baseball"),
    "baseball/caribbean-series": (5833, "Caribbean Series", "Baseball"),
    "soccer/usa.1": (4346, "American Major League Soccer", "Soccer"),
    "soccer/eng.1": (4328, "English Premier League", "Soccer"),
    "soccer/uefa.champions": (4480, "UEFA Champions League", "Soccer"),
    "soccer/uefa.europa": (4481, "UEFA Europa League", "Soccer"),
    "soccer/esp.1": (4335, "Spanish La Liga", "Soccer"),
    "soccer/ita.1": (4332, "Italian Serie A", "Soccer"),
    "soccer/ger.1": (4331, "German Bundesliga", "Soccer"),
    "soccer/fra.1": (4334, "French Ligue 1", "Soccer"),
    "soccer/mex.1": (4350, "Mexican Liga MX", "Soccer"),
    "soccer/usa.nwsl": (4521, "American NWSL", "Soccer"),
    "soccer/concacaf.leagues.cup": (5281, "Leagues Cup", "Soccer"),
    "soccer/concacaf.champions": (4721, "CONCACAF Champions Cup", "Soccer"),
    "soccer/concacaf.gold": (4873, "CONCACAF Gold Cup", "Soccer"),
    "soccer/concacaf.nations.league": (5280, "CONCACAF Nations League", "Soccer"),
    "soccer/fifa.world": (4429, "FIFA World Cup", "Soccer"),
    "soccer/fifa.wwc": (4565, "FIFA Womens World Cup", "Soccer"),
    "soccer/fifa.friendly": (4562, "International Friendlies", "Soccer"),
    "soccer/uefa.euro": (4502, "UEFA European Championships", "Soccer"),
    "soccer/conmebol.america": (4499, "Copa America", "Soccer"),
    "soccer/uefa.europa.conf": (5071, "UEFA Conference League", "Soccer"),
    "soccer/uefa.wchampions": (4889, "UEFA Womens Champions League", "Soccer"),
    "soccer/eng.2": (4329, "English League Championship", "Soccer"),
    "soccer/eng.3": (4396, "English League 1", "Soccer"),
    "soccer/eng.4": (4397, "English League 2", "Soccer"),
    "soccer/eng.fa": (4482, "FA Cup", "Soccer"),
    "soccer/eng.league_cup": (4570, "EFL Cup", "Soccer"),
    "soccer/esp.copa_del_rey": (4483, "Copa del Rey", "Soccer"),
    "soccer/ita.coppa_italia": (4506, "Coppa Italia", "Soccer"),
    "soccer/ger.2": (4399, "German 2. Bundesliga", "Soccer"),
    "soccer/ger.dfb_pokal": (4485, "DFB-Pokal", "Soccer"),
    "soccer/fra.coupe_de_france": (4484, "Coupe de France", "Soccer"),
    "soccer/sco.1": (4330, "Scottish Premier League", "Soccer"),
    "soccer/ned.1": (4337, "Dutch Eredivisie", "Soccer"),
    "soccer/por.1": (4344, "Portuguese Primeira Liga", "Soccer"),
    "soccer/bel.1": (4338, "Belgian Pro League", "Soccer"),
    "soccer/sui.1": (4675, "Swiss Super League", "Soccer"),
    "soccer/tur.1": (4339, "Turkish Super Lig", "Soccer"),
    "soccer/gre.1": (4336, "Greek Super League 1", "Soccer"),
    "soccer/ksa.1": (4668, "Saudi-Arabian Pro League", "Soccer"),
    "soccer/bra.1": (4351, "Brazilian Serie A", "Soccer"),
    "soccer/arg.1": (4406, "Argentinian Primera Division", "Soccer"),
    "soccer/col.1": (4497, "Colombian Liga DIMAYOR", "Soccer"),
    "soccer/conmebol.libertadores": (4501, "Copa Libertadores", "Soccer"),
    "soccer/conmebol.sudamericana": (4724, "Copa Sudamericana", "Soccer"),
    "soccer/jpn.1": (4633, "Japanese J1 League", "Soccer"),
    "soccer/aus.1": (4356, "Australian A-League", "Soccer"),
    "mma/ufc": (4443, "UFC", "Fighting"),
    "mma/pfl": (5430, "Professional Fighters League", "Fighting"),
    "racing/f1": (4370, "Formula 1", "Motorsport"),
    "racing/nascar-premier": (4393, "NASCAR Cup Series", "Motorsport"),
    "racing/irl": (4373, "IndyCar Series", "Motorsport"),
    "racing/nascar-secondary": (4573, "NASCAR O'Reilly Auto Parts Series", "Motorsport"),
    "racing/nascar-truck": (5093, "NASCAR Truck Series", "Motorsport"),
    "golf/pga": (4425, "PGA Tour", "Golf"),
    "golf/lpga": (4553, "LPGA Tour", "Golf"),
    "golf/liv": (5329, "LIV Golf", "Golf"),
    "golf/eur": (4426, "European Tour", "Golf"),
    "golf/champions-tour": (4864, "PGA Tour Champions", "Golf"),
    "golf/ntw": (4763, "Korn Ferry Tour", "Golf"),
    "tennis/atp": (4464, "ATP World Tour", "Tennis"),
    "tennis/wta": (4517, "WTA Tour", "Tennis"),
    "lacrosse/pll": (5337, "Premier Lacrosse League", "Lacrosse"),
    "lacrosse/nll": (5338, "National Lacrosse League", "Lacrosse"),
    "rugby/164205": (4574, "Rugby World Cup", "Rugby"),
    "rugby/180659": (4714, "Six Nations Championship", "Rugby"),
    "rugby/244293": (4986, "Rugby Championship", "Rugby"),
    "rugby/289234": (5479, "Rugby Union International Friendlies", "Rugby"),
    "rugby/289262": (5070, "Major League Rugby", "Rugby"),
    "rugby/242041": (4551, "Super Rugby", "Rugby"),
    "rugby/267979": (4414, "English Prem Rugby", "Rugby"),
    "rugby/270557": (4446, "United Rugby Championship", "Rugby"),
    "rugby/270559": (4430, "French Top 14", "Rugby"),
    "rugby/271937": (4550, "European Rugby Champions Cup", "Rugby"),
    "rugby-league/3": (4416, "Australian National Rugby League", "Rugby"),
    "cricket/8048": (4460, "Indian Premier League", "Cricket"),
    "cricket/8044": (4461, "Australian Big Bash League", "Cricket"),
    "cricket/21266": (5401, "Major League Cricket", "Cricket"),
    "cricket/21275": (5532, "SA20", "Cricket"),
    "cricket/8623": (5176, "Caribbean Premier League", "Cricket"),
    "australian-football/afl": (4456, "Australian AFL", "Australian Football"),
}
PATHS = {str(number): path for path, (number, _, _) in LEAGUES.items()}
SPORTS = sorted({sport for _, _, sport in LEAGUES.values()})
EVENT_SPORTS = {"Fighting", "Motorsport", "Golf", "Tennis"}
LIVE_SPORTS = ["American Football", "Basketball", "Ice Hockey", "Baseball", "Soccer"]
# Here a team's last word is its nickname, except for these.
NICKNAMED = {"football/nfl", "basketball/nba", "basketball/wnba", "hockey/nhl", "baseball/mlb"}
TWO_WORDS = ("Red Sox", "White Sox", "Blue Jays", "Trail Blazers", "Maple Leafs", "Golden Knights", "Red Wings", "Blue Jackets")


# --- Reading TheSportsDB's records --------------------------------------------------------------------------------

def text(value):
    """Blank strings mean "nothing" there, and numbers come as text or not."""
    value = str(value).strip() if value is not None else ""
    return value or None


def when(stamp):
    """ "2026-10-04T17:00:00", which is UTC, as seconds."""
    try:
        moment = datetime.fromisoformat((stamp or "").replace(" ", "T").replace("Z", "")[:19])
        return int(moment.replace(tzinfo=timezone.utc).timestamp())
    except ValueError:
        return None


def colour(team):
    """Its first colour that isn't about white or black, which make no badge."""
    found = [c for c in ((text(team.get(f"strColour{i}")) or "").lstrip("#").lower() for i in (1, 2, 3)) if re.fullmatch(r"[0-9a-f]{6}", c)]
    for c in found:
        r, g, b = (int(c[i:i + 2], 16) for i in (0, 2, 4))
        if 20 < 0.3 * r + 0.59 * g + 0.11 * b < 225:
            return c
    return found[0] if found else None


def schools(text):
    return {name.strip(): line.split()[0] for line in text.strip().splitlines() for name in line.strip()[7:].split(",")}


# TheSportsDB has the colours of few colleges. These are what they wear, by any name it knows them.
SCHOOLS = schools("""
00263a charleston southern
002664 kent state
00274c michigan
002855 west virginia
002d72 dayton, duquesne, eastern illinois, georgia state, middle tennessee, murray state, rhode island, saint louis
003087 air force, north carolina a&t
003366 cal state-fullerton, maine, marquette, new hampshire, north florida, old dominion, quinnipiac, toledo
0033a0 boise state, creighton, drake, florida, hampton, kansas, memphis, seton hall, tennessee state
00356b yale
003594 duke
00386b chattanooga, georgia southern, indiana state, rice
003b7f drexel, jackson state, louisiana tech, montana state, morehead state, nevada, northern arizona, northern colorado, san jose state, south alabama, south dakota state, southern, tulsa, uc davis, uc irvine, uc riverside, utah state
005035 charlotte, george mason, north texas, ohio, tulane, utah valley
005a3c loyola-maryland
005bbb buffalo, delaware, hofstra, pittsburgh
005eb8 depaul, kentucky, uc santa barbara, uc-santa barbara
00693e dartmouth, eastern michigan, marshall
006f71 coastal carolina
00843d north dakota, southeastern louisiana
00853e san francisco
041e42 akron, butler, byu, california, georgetown, georgetown university, navy, penn state
046a38 cal poly, cleveland state, florida a&m, green bay, hawaii, manhattan, michigan state, mississippi valley state, norfolk state, portland state, sacramento state, south florida, stetson, uab, wagner, wisconsin-green bay, wright state
081e3f fiu, florida international
0c2340 auburn, connecticut, george washington, howard, liberty, monmouth, notre dame, richmond, saint mary's, saint marys-california, uconn, utsa, villanova, xavier
14213d mississippi, ole miss
154733 oregon
154734 baylor, usf, vermont
1e4d2b colorado state, north dakota state, siena, william and mary
232d4b virginia
2d68c4 ucla
492f91 northwestern state
4b9cd3 north carolina
4f2984 tennessee tech
501214 texas state
592a8a albany, east carolina, evansville, furman, grand canyon, high point, holy cross, james madison, kansas state, lsu, northern iowa, northwestern, stephen f austin, stephen f. austin, tcu, ualbany, washington, weber state, western illinois
592c88 western carolina
653819 lehigh, st bonaventure, valparaiso, western michigan, wyoming
660000 alabama a&m, east texas a&m, elon, mississippi state, texas a&m, texas a&m commerce
6a0032 central michigan, loyola marymount, montana, southern illinois, virginia tech
73000a eastern kentucky, south carolina, south carolina state
75aadb columbia
782f40 florida state
7a0019 college of charleston, fordham, minnesota, umass
841617 oklahoma
872434 winthrop
886e4c wofford
8a1538 north carolina central
8a2432 troy
8a8d8f providence
8c0b42 texas southern
8c1d40 arizona state, boston college, loyola-chicago
981e32 washington state
990000 penn, saint joseph's, saint josephs, temple, usc
9d2235 arkansas
9e1b32 alabama
9e7e38 wake forest
a51c30 harvard
aa0000 seattle
b31b1b cornell, lafayette
b3a369 georgia tech, prairie view a&m, ucf, ucf knights
ba0c2f ball state, cincinnati, davidson, denver, georgia, houston, illinois state, louisville, new mexico
bf5700 texas
c8102e iowa state, marist
cc0000 boston university, florida atlantic, illinois-chicago, incarnate word, louisiana, louisiana-lafayette, sacred heart, southern utah, stanford, texas tech, uic, unlv, utah, wisconsin
cc0033 arizona, rutgers
cc0035 smu, southern methodist
cc092f arkansas state, austin peay, sam houston
ceb888 purdue
cf0a2c bradley, eastern washington, fairfield, fresno state, gonzaga, indiana, jacksonville state, lamar, maryland, miami (oh), miami university, miami-ohio, nc state, nebraska, new mexico state, nicholls, nicholls state, north carolina state, ohio state, san diego state, south dakota, southeast missouri state, st johns, st. john's, stony brook, western kentucky, youngstown state
cfae70 vanderbilt
cfb87c colorado
d4bf91 army
e84a27 illinois, morgan state, princeton, sam houston state, tennessee-martin, ut martin, utep
ecaa00 long beach state
f1b300 idaho
f1b82d missouri
f47321 bethune-cookman, miami, miami (fl)
f47920 idaho state, pacific
f56600 clemson
f58025 texas-arlington, ut arlington
f8b800 vcu
fe5000 bowling green, bucknell, campbell, mercer, oklahoma state, oregon state, pepperdine, syracuse
ff8200 tennessee
ffbb00 towson
ffc20e umbc
ffcc00 appalachian state
ffcd00 alcorn state, arkansas-pine bluff, grambling state, iowa, kennesaw state, southern miss, southern mississippi, wichita state
""")


def letters(name):
    """Three letters for a team that comes without: "Cal Poly" is CP, "Hawaii" HAW."""
    words = re.findall(r"[^\W\d_]+|\d+", name)
    return ("".join(w[0] for w in words)[:3] if len(words) > 1 else name[:3]).upper()


def split_name(path, name):
    """("Boston", "Red Sox") where nicknames count, otherwise (None, None)."""
    if path not in NICKNAMED or " " not in name:
        return None, None
    for nick in TWO_WORDS:
        if name.endswith(" " + nick):
            return name[:-len(nick) - 1], nick
    return tuple(name.rsplit(" ", 1))


# Count this up with every change to what follows, or the teams stay as they were for a week.
TEAMS_BY = 2


def team_record(path, number, name, more=None):
    more = more or {}
    name = re.sub(r"\b([A-Z]) and ([A-Z])\b", r"\1&\2", name)
    if "womens-" in path:
        name = name.removesuffix(" Women")  # The league says so already, and guides leave it out.
    city, nick = split_name(path, name)
    code = text(more.get("strTeamShort"))
    others = [city, nick] if nick else []
    if path.startswith("soccer/"):
        # "Arsenal FC" helps to find a game in a guide. "AFC" would find the wrong one.
        others = [o for o in (o.strip() for o in (text(more.get("strTeamAlternate")) or "").split(",")) if len(o) > 4 and not o.isupper()][:4]
    record = {"id": f"t{number}", "name": name, "short": nick or name, "code": code[:4].upper() if code else letters(name)}
    if others:
        record["others"] = others
    own = colour(more) or (SCHOOLS.get(name.lower()) if "college" in path else None)
    if own:
        record["color"] = own
    if text(more.get("idESPN")) not in (None, "0"):
        # What Thor called it before, so that nobody has to pick their teams again.
        record["was"] = text(more["idESPN"])
    return record


ENDED = {"FT": "Final", "AOT": "Final/OT", "AET": "After extra time", "PEN": "Final, penalties", "AP": "Final/SO", "AWD": "Awarded", "AW": "Awarded", "WO": "Walkover",
         "PST": "Postponed", "POST": "Postponed", "CANC": "Canceled", "ABD": "Abandoned"}
PLAYING = {"HT": "Halftime", "BT": "Break", "ET": "Extra time", "P": "Penalties", "PT": "Penalties", "SO": "Shootout", "OT": "Overtime",
           "SUSP": "Suspended", "INT": "Interrupted", "INTR": "Interrupted", "LIVE": ""}
NO_SCORE = {"PST", "POST", "CANC"}


def progress(sport, status, clock):
    """What stands on a game's card, or None for a code that says nothing about play."""
    if status in PLAYING:
        return PLAYING[status]
    if status in ("1H", "2H"):
        return f"{clock}'" if clock and clock[0].isdigit() else {"1H": "1st half", "2H": "2nd half"}[status]
    part = re.fullmatch(r"(Q|P|IN|S)(\d+)", status)
    if not part:
        return None
    kind, number = part[1], int(part[2])
    label = {"Q": f"Q{number}", "P": f"P{number}", "IN": f"Inning {number}", "S": f"Set {number}"}[kind]
    # A bare number may count up or down, depending on the sport. Only a real clock is clear.
    return f"{label} {clock}" if clock and ":" in clock else label


def with_live(event, live):
    """The game with its live entry laid over it. The NFL's entries have no status, and say it all in words such as "2:52 - 3rd"."""
    if not live or (text(event.get("strStatus")) or "").upper() in ENDED:
        return event
    status, said = (text(live.get("strStatus")) or "").upper(), text(live.get("strProgress")) or ""
    if not status or status not in ENDED and said.lower().startswith("final"):
        status, said = in_words(said)
    # An entry that knows nothing yet must not hide what the game itself says.
    if status in ("", "NS"):
        return event
    return {**event, "strStatus": status, "strProgress": said, **{k: live[k] for k in ("intHomeScore", "intAwayScore") if k in live}}


def in_words(said):
    """(status, clock) out of the NFL's words. ("", "") for a game that is still to come."""
    words = said.lower()
    if over := re.match(r"final(.*)", words):
        return "AOT" if "ot" in over[1] else "FT", ""
    if words.startswith("half"):
        return "HT", ""
    for word, status in (("postponed", "PST"), ("cancel", "CANC"), ("suspended", "SUSP")):
        if word in words:
            return status, ""
    if part := re.search(r"\b(\d)(?:st|nd|rd|th)\b", words):
        clock = re.search(r"\d*:\d\d", words)
        return f"Q{part[1]}", clock[0] if clock else ""
    if re.search(r"\bot\b|overtime", words):
        return "OT", ""
    # "12/28 - 8:15 PM EST" is when it begins. Anything else is about a game that is on, also in words nobody here has seen.
    return ("", "") if not words or re.search(r"\d/\d|\b[ap]m\b", words) else ("LIVE", "")


def state(event, sport, start, now):
    """(state, words, whether its score counts). Many leagues have no live scores: there the clock says whether a game is on."""
    status, clock = (text(event.get("strStatus")) or "").upper(), text(event.get("strProgress")) or ""
    if (text(event.get("strPostponed")) or "").lower() == "yes":
        return "post", "Postponed", False
    if status in ENDED:
        return "post", ENDED[status], status not in NO_SCORE
    length = {"Cricket": 5, "Fighting": 6, "Baseball": 5}.get(sport, 4) * 3600
    words = progress(sport, status, clock)
    if words is not None and now < start + 2 * length:
        return "in", words, True
    if now < start:
        return "pre", "", False
    # It began, and nobody says how it stands.
    return ("in" if now < start + length else "post"), "", now >= start + length


def periods(result, home, away):
    """Points per quarter or inning out of a text such as "Texans Quarter 1:<br>10 3 <br>Quarter 2<br>6 3". Only when they add up."""
    result = result or ""
    pairs = re.findall(r"(?:Quarter|Period|Half) ?\d:?\s*<br>\s*(\d+)\s+(\d+)", result) + re.findall(r"Overtime:?\s*<br>\s*(\d+)\s+(\d+)", result)
    if pairs:
        one, two = [a for a, _ in pairs], [b for _, b in pairs]
    else:
        rows = re.findall(r"(?:Quarters|Periods|Innings|Halves):?\s*<br>\s*((?:\d+\s+)*\d+)", result)
        if len(rows) != 2:
            return [], []
        one, two = rows[0].split(), rows[1].split()
    try:
        if sum(map(int, one)) == int(home) and sum(map(int, two)) == int(away):
            return one, two
    except (TypeError, ValueError):
        pass
    return [], []


SHORT_NETWORKS = {"fox sports 1": "FS1", "fox sports 2": "FS2", "espn +": "ESPN+", "mlb.tv": "MLB.TV", "nfl network": "NFL Net", "nba tv": "NBA TV", "abc tv": "ABC"}
PASSES = ("mlb.tv", "sunday ticket", "league pass", "center ice", "espn+", "peacock", "prime", "paramount", "apple tv", "fubo", "dazn", "youtube", "max")
COUNTRIES = ["United States", "Canada", "United Kingdom"]


def networks(listings):
    """What a TV has first: the whole country's channels, then local stations, and apps and season passes last."""
    ranked, seen = [], set()
    for at, one in enumerate(listings):
        country, name = text(one.get("strCountry")), text(one.get("strChannel"))
        if country not in COUNTRIES or not name:
            continue
        name = re.sub(r"\s*\([^)]*\bonly\)$", "", name)
        name = re.sub(r"\s+(?:US|USA|UK|CA)$", "", name).strip()
        name = SHORT_NETWORKS.get(name.lower(), name)
        if name.lower() in seen:
            continue
        seen.add(name.lower())
        low = name.lower()
        rank = 2 if any(p in low for p in PASSES) else 1 if re.match(r"[WK][A-Z]{2,3}\b", name) else 0
        ranked.append((COUNTRIES.index(country), rank, at, name))
    # Somebody else's channels only help when there are none at home.
    best = min((r[0] for r in ranked), default=0)
    return [name for country, _, _, name in sorted(ranked) if country == best][:8]


def game(event, live, teams, listings, now, records=None):
    """One of TheSportsDB's events the way Thor reads it, and the day it belongs to."""
    path = PATHS.get(text(event.get("idLeague")) or "")
    start = when(event.get("strTimestamp")) or when(f"{event.get('dateEvent')}T{event.get('strTime') or '00:00:00'}")
    if not path or start is None:
        return None
    sport, whole_day = LEAGUES[path][2], None
    event = with_live(event, live)
    if sport in ("Golf", "Tennis", "Motorsport") and (event.get("strTimestamp") or "").endswith("00:00:00"):
        # Known by its day only. Midnight in London would be the evening before in America.
        whole_day = event.get("dateEventLocal") or event["dateEvent"]
        start = int(datetime.fromisoformat(whole_day).replace(tzinfo=EAST).timestamp())
    kind, words, counts = state(event, sport, start, now)
    if whole_day and words not in ENDED.values():
        kind = "pre" if now < start else "in" if now < start + 86400 else "post"
    out = {"id": f"t{event['idEvent']}", "name": text(event.get("strEvent")) or LEAGUES[path][1], "start": start, "state": kind, "status": words}
    if whole_day:
        out["on"] = whole_day
    home, away = text(event.get("strHomeTeam")), text(event.get("strAwayTeam"))
    if home and away and sport not in EVENT_SPORTS:
        hs, as_ = text(event.get("intHomeScore")), text(event.get("intAwayScore"))
        if not counts or hs is None or as_ is None:
            hs = as_ = None
        hp, ap = periods(event.get("strResult"), hs, as_)

        def side(number, name, score, other, line):
            known = teams.get(path, {}).get(f"t{number}") or team_record(path, number, name)
            one = {k: v for k, v in known.items() if k != "was"}
            if records and records.get(path, {}).get(number):
                one["rec"] = records[path][number]
            if score is not None:
                one["score"] = score
                if kind == "post" and score.isdigit() and other.isdigit() and int(score) > int(other):
                    one["win"] = True
            if line:
                one["line"] = line
            return one
        out["home"] = side(text(event.get("idHomeTeam")) or home, home, hs, as_, hp)
        out["away"] = side(text(event.get("idAwayTeam")) or away, away, as_, hs, ap)
    elif sport not in EVENT_SPORTS:
        return None
    channels = networks(listings)
    if channels:
        out["tv"] = channels
    place, city = text(event.get("strVenue")), text(event.get("strCity"))
    if place:
        out["venue"] = f"{place}, {city}" if city and city not in place else place
    return path, datetime.fromtimestamp(start, EAST).strftime("%Y%m%d"), out


def table_rows(rows, path, teams):
    groups = {}
    for row in sorted(rows, key=lambda r: int(text(r.get("intRank")) or 999)):
        name, number = text(row.get("strTeam")), text(row.get("idTeam"))
        if not name or not number:
            continue
        gap = int(text(row.get("intGoalDifference")) or 0)
        known = teams.get(path, {}).get(f"t{number}") or team_record(path, number, name)
        groups.setdefault(text(row.get("strGroup")) or LEAGUES[path][1], []).append({
            "team": {k: v for k, v in known.items() if k != "was"},
            "stats": {"gamesplayed": text(row.get("intPlayed")), "wins": text(row.get("intWin")), "ties": text(row.get("intDraw")),
                      "losses": text(row.get("intLoss")), "pointdifferential": f"{gap:+d}" if gap else "0", "points": text(row.get("intPoints"))}})
    return [{"name": name, "rows": rows} for name, rows in groups.items()]


# --- Records and tables from a season's results --------------------------------------------------------------------
# TheSportsDB has no records, and tables for the big soccer leagues only. Both follow from how the games ended.

# Leagues where everyone plays everyone. In a cup or a season in two halves, a plain count would be wrong.
ROUND_ROBIN = {"soccer/" + slug for slug in ("usa.1", "usa.nwsl", "eng.1", "esp.1", "ita.1", "ger.1", "fra.1", "eng.2", "eng.3", "eng.4", "ger.2", "ned.1", "por.1", "tur.1", "ksa.1", "bra.1", "jpn.1", "aus.1")}
# UEFA's cups open with one table for everyone. The qualifying before it is listed with the same round numbers, so the months tell them apart.
LEAGUE_PHASE = {"soccer/uefa.champions": (9, 10, 11, 12, 1), "soccer/uefa.europa": (9, 10, 11, 12, 1), "soccer/uefa.europa.conf": (9, 10, 11, 12),
                "soccer/uefa.wchampions": (10, 11, 12)}
TALLIED = [path for path, (_, _, sport) in LEAGUES.items() if path in ROUND_ROBIN or path in LEAGUE_PHASE or sport in ("American Football", "Basketball", "Ice Hockey", "Baseball", "Lacrosse")
           and path not in ("basketball/fiba", "baseball/world-baseball-classic", "baseball/caribbean-series",
                            # Too many games are missing or wrong there. On 27 December 2026 it had Tennessee at 9-4 instead of 10-3.
                            "basketball/mens-college-basketball", "basketball/womens-college-basketball")]
QUALIFIER, PRESEASON, KNOCKOUT = 400, 500, {125, 150, 160, 170, 180, 200}

# Conferences as of the 2026 season. The FCS isn't in here, and so isn't in the table.
CONFERENCES = {
    "SEC": "Alabama, Arkansas, Auburn, Florida, Georgia, Kentucky, LSU, Mississippi State, Missouri, Oklahoma, Ole Miss, South Carolina, Tennessee, Texas, Texas A&M, Vanderbilt",
    "Big Ten": "Illinois, Indiana, Iowa, Maryland, Michigan, Michigan State, Minnesota, Nebraska, Northwestern, Ohio State, Oregon, Penn State, Purdue, Rutgers, UCLA, USC, Washington, Wisconsin",
    "Big 12": "Arizona, Arizona State, Baylor, BYU, Cincinnati, Colorado, Houston, Iowa State, Kansas, Kansas State, Oklahoma State, TCU, Texas Tech, UCF, Utah, West Virginia",
    "ACC": "Boston College, California, Clemson, Duke, Florida State, Georgia Tech, Louisville, Miami (FL), NC State, North Carolina, Pittsburgh, SMU, Stanford, Syracuse, Virginia, Virginia Tech, Wake Forest",
    "Pac-12": "Boise State, Colorado State, Fresno State, Oregon State, San Diego State, Texas State, Utah State, Washington State",
    "American": "Army, Charlotte, East Carolina, Florida Atlantic, Memphis, Navy, North Texas, Rice, South Florida, Temple, Tulane, Tulsa, UAB, UTSA",
    "Mountain West": "Air Force, Hawaii, Nevada, New Mexico, North Dakota State, Northern Illinois, San Jose State, UNLV, UTEP, Wyoming",
    "Sun Belt": "Appalachian State, Arkansas State, Coastal Carolina, Georgia Southern, Georgia State, James Madison, Louisiana, Louisiana Tech, Louisiana-Monroe, Marshall, Old Dominion, South Alabama, Southern Miss, Troy",
    "Conference USA": "Delaware, FIU, Jacksonville State, Kennesaw State, Liberty, Middle Tennessee, Missouri State, New Mexico State, Sam Houston State, Western Kentucky",
    "MAC": "Akron, Ball State, Bowling Green, Buffalo, Central Michigan, Eastern Michigan, Kent State, Miami (OH), Ohio, Sacramento State, Toledo, UMass, Western Michigan",
    "Independents": "Notre Dame, UConn",
}
COLLEGE = "football/college-football"
DIVISIONS = {path: {nick.strip().lower(): name for name, nicks in groups.items() for nick in nicks.split(",")} for path, groups in {
    COLLEGE: CONFERENCES,
    "football/nfl": {
        "AFC East": "Bills, Dolphins, Patriots, Jets", "AFC North": "Bengals, Browns, Ravens, Steelers", "AFC South": "Texans, Colts, Jaguars, Titans", "AFC West": "Broncos, Chiefs, Raiders, Chargers",
        "NFC East": "Cowboys, Giants, Eagles, Commanders", "NFC North": "Bears, Lions, Packers, Vikings", "NFC South": "Falcons, Panthers, Saints, Buccaneers", "NFC West": "Cardinals, Rams, 49ers, Seahawks"},
    "basketball/nba": {
        "Atlantic": "Celtics, Nets, Knicks, 76ers, Raptors", "Central": "Bulls, Cavaliers, Pistons, Pacers, Bucks", "Southeast": "Hawks, Hornets, Heat, Magic, Wizards",
        "Northwest": "Nuggets, Timberwolves, Thunder, Trail Blazers, Jazz", "Pacific": "Warriors, Clippers, Lakers, Suns, Kings", "Southwest": "Mavericks, Rockets, Grizzlies, Pelicans, Spurs"},
    "hockey/nhl": {
        "Atlantic": "Bruins, Sabres, Red Wings, Panthers, Canadiens, Senators, Lightning, Maple Leafs", "Metropolitan": "Hurricanes, Blue Jackets, Devils, Islanders, Rangers, Flyers, Penguins, Capitals",
        "Central": "Blackhawks, Avalanche, Stars, Wild, Predators, Blues, Mammoth, Jets", "Pacific": "Ducks, Flames, Oilers, Kings, Sharks, Kraken, Canucks, Golden Knights"},
    "baseball/mlb": {
        "AL East": "Orioles, Red Sox, Yankees, Rays, Blue Jays", "AL Central": "White Sox, Guardians, Tigers, Royals, Twins", "AL West": "Astros, Angels, Athletics, Mariners, Rangers",
        "NL East": "Braves, Marlins, Mets, Phillies, Nationals", "NL Central": "Cubs, Reds, Brewers, Pirates, Cardinals", "NL West": "Diamondbacks, Rockies, Dodgers, Padres, Giants"},
}.items()}


def result(event, now):
    """[start, home, away, their scores, whether it took longer, stage] of a game that is over. None for any other."""
    hs, as_, home, away = (text(event.get(k)) for k in ("intHomeScore", "intAwayScore", "idHomeTeam", "idAwayTeam"))
    if not home or not away or not (hs or "").isdigit() or not (as_ or "").isdigit():
        return None
    status = (text(event.get("strStatus")) or "").upper()
    start = when(event.get("strTimestamp")) or when(f"{event.get('dateEvent')}T{event.get('strTime') or '00:00:00'}")
    # Some have a score and nothing else to say that they ended.
    if start is None or not (status in ("FT", "AOT", "AET", "AP", "PEN", "MATCH FINISHED") or not status and start < now - 8 * 3600):
        return None
    stage = text(event.get("intRound")) or "0"
    return [start, home, away, int(hs), int(as_), status in ("AOT", "AET", "AP", "PEN"), int(stage) if stage.isdigit() else 0]


def once(path, results):
    """Some football games are listed twice, mostly with another kickoff. No two teams play each other again within days."""
    if LEAGUES[path][2] != "American Football":
        return list(results)
    kept, last = [], {}
    for one in sorted(results):
        pair = frozenset(one[1:3])
        if pair in last and one[0] - last[pair] < 5 * 86400:
            continue
        last[pair] = one[0]
        kept.append(one)
    return kept


def tally(path, results):
    """What each team has won and lost, by its number."""
    sport, teams = LEAGUES[path][2], {}
    for start, home, away, hs, as_, longer, stage in sorted(results):
        # A college's record counts every game of the season. A professional table ends with the regular one.
        if stage in (QUALIFIER, PRESEASON) or stage in KNOCKOUT and "college" not in path:
            continue
        if path in LEAGUE_PHASE and datetime.fromtimestamp(start, timezone.utc).month not in LEAGUE_PHASE[path]:
            continue
        if hs == as_ and sport in ("Basketball", "Baseball"):
            continue  # There is no such thing.
        for me, mine, theirs in ((home, hs, as_), (away, as_, hs)):
            t = teams.setdefault(me, {"w": 0, "l": 0, "t": 0, "otl": 0, "for": 0, "against": 0, "run": ["", 0]})
            t["for"] += mine
            t["against"] += theirs
            how = "w" if mine > theirs else "t" if mine == theirs else "otl" if longer and sport == "Ice Hockey" else "l"
            t[how] += 1
            letter = {"w": "W", "t": "D" if sport == "Soccer" else "T", "l": "L", "otl": "L"}[how]
            t["run"] = [letter, t["run"][1] + 1 if t["run"][0] == letter else 1]
    return teams


def within(results, group_of):
    """What each team has won and lost against its own conference. The title game in December and the bowls don't count for that."""
    teams = {}
    for start, home, away, hs, as_, *_ in results:
        group = group_of.get(home)
        if group in (None, "Independents") or group != group_of.get(away) or datetime.fromtimestamp(start, EAST).month in (12, 1):
            continue
        for me, won in ((home, hs > as_), (away, as_ > hs)):
            teams.setdefault(me, [0, 0])[0 if won else 1] += 1
    return teams


def record_text(path, t):
    if LEAGUES[path][2] == "Soccer":
        return f"{t['w']}-{t['t']}-{t['l']}"
    if LEAGUES[path][2] == "Ice Hockey":
        return f"{t['w']}-{t['l']}-{t['otl'] + t['t']}"
    return f"{t['w']}-{t['l']}" + (f"-{t['t']}" if t["t"] else "")


def tally_groups(path, tallied, teams, names, results=()):
    """The table, by division where a league has them."""
    sport, rows = LEAGUES[path][2], []
    played = lambda t: t["w"] + t["l"] + t["t"] + t["otl"]
    most = max(map(played, tallied.values()), default=0)
    for number, t in tallied.items():
        games = played(t)
        # An all-star team plays once.
        if most >= 8 and games * 4 < most:
            continue
        known = teams.get(path, {}).get(f"t{number}") or team_record(path, number, names.get(number) or "?")
        share, points = (t["w"] + t["t"] / 2) / games, t["w"] * 3 + t["t"] if sport == "Soccer" else t["w"] * 2 + t["otl"] + t["t"]
        gap = t["for"] - t["against"]
        rows.append((known, t, games, share, points, gap))
    by_points = sport in ("Soccer", "Ice Hockey")
    rows.sort(key=lambda r: ((-r[4], -r[5], -r[1]["for"]) if by_points else (-r[3], -r[1]["w"], -r[5]), r[0]["name"]))
    divisions, groups, own = DIVISIONS.get(path, {}), {}, {}
    if path == COLLEGE:
        rows = [r for r in rows if r[0]["short"].lower() in divisions]
        lost = set(divisions) - {r[0]["short"].lower() for r in rows}
        if lost:
            log.warning("%s: nothing of %s", path, sorted(lost))
        own = within(results, {r[0]["id"][1:]: divisions[r[0]["short"].lower()] for r in rows})
        rows.sort(key=lambda r: -(lambda w, l: w / (w + l) if w + l else 0)(*own.get(r[0]["id"][1:], (0, 0))))
    if divisions and not all((r[0].get("short") or "").lower() in divisions for r in rows):
        log.warning("%s: no division for %s", path, [r[0]["name"] for r in rows if (r[0].get("short") or "").lower() not in divisions])
        divisions = {}
    for row in rows:
        groups.setdefault(divisions.get(row[0]["short"].lower()) if divisions else LEAGUES[path][1], []).append(row)
    order = {name: i for i, name in enumerate(dict.fromkeys(divisions.values()))}
    out = []
    for name in sorted(groups, key=lambda n: order.get(n, 0)):
        top = groups[name][0][1]
        lines = []
        for known, t, games, share, points, gap in groups[name]:
            inside = own.get(known["id"][1:])
            behind = ((top["w"] - t["w"]) + (t["l"] - top["l"])) / 2
            lines.append({"team": {k: v for k, v in known.items() if k != "was"},
                          "stats": {"gamesplayed": str(games), "wins": str(t["w"]), "losses": str(t["l"]), "ties": str(t["t"]), "otlosses": str(t["otl"]), "points": str(points),
                                    "winpercent": f"{share:.3f}".removeprefix("0"), "pointsfor": str(t["for"]), "pointsagainst": str(t["against"]),
                                    "pointdifferential": f"{gap:+d}" if gap else "0", "gamesbehind": f"{behind:g}" if behind else "-", "streak": f"{t['run'][0]}{t['run'][1]}", "conference": f"{inside[0]}-{inside[1]}" if inside else None}})
        out.append({"name": name, "rows": lines})
    return out


def season_before(name):
    """"2026-2027" follows "2025-2026"."""
    return "-".join(str(int(year) - 1) for year in name.split("-"))


# --- Asking TheSportsDB -------------------------------------------------------------------------------------------

class Busy(OSError):
    """TheSportsDB wants to be left alone for a while. Asking on would only make it longer."""


class Source:
    """TheSportsDB, never asked more often than the plan allows."""

    def __init__(self, key, per_minute=None, base="https://www.thesportsdb.com"):
        self.key, self.base = key, base
        self.free = key in FREE_KEYS
        self.per_minute = per_minute or (20 if self.free else 80)
        self.resting, self.pause, self.last = 0, 0, 0
        self.calls, self.lock = deque(), threading.Lock()
        self.stopped = threading.Event()

    def wait(self):
        while True:
            with self.lock:
                now = time.monotonic()
                while self.calls and now - self.calls[0] > 60:
                    self.calls.popleft()
                # Spread over the minute: a burst counts against you too.
                gap = self.last + 60 / self.per_minute - now
                if len(self.calls) < self.per_minute and gap <= 0:
                    self.calls.append(now)
                    self.last = now
                    return
                pause = gap if len(self.calls) < self.per_minute else 60 - (now - self.calls[0])
            if self.stopped.wait(max(pause, 0.05)):
                raise OSError("stopping")

    def rows(self, address, headers=None):
        """The records of an answer. No records at all come in several forms, and a refusal comes as text in their place."""
        left = self.resting - time.monotonic()
        if left > 0:
            raise Busy(f"resting for {int(left)} more seconds")
        self.wait()
        request = urllib.request.Request(self.base + address, headers={"User-Agent": "ThorScores/1.0", "Accept": "application/json", **(headers or {})})
        try:
            with urllib.request.urlopen(request, timeout=25) as answer:
                body = answer.read()
        except urllib.error.HTTPError as error:
            if error.code == 429:
                self.pause = min(max(self.pause * 2, 90), 900)
                self.resting = time.monotonic() + self.pause
                raise Busy(f"TheSportsDB says to slow down, so nothing is asked for {self.pause} seconds") from None
            # The key is part of a v1 address, so an address never goes into a message.
            raise OSError(f"TheSportsDB answered {error.code}") from None
        except urllib.error.URLError as error:
            raise OSError(f"TheSportsDB can't be reached: {error.reason}") from None
        self.pause = 0
        if not body.strip():
            return []
        try:
            found = json.loads(body)
        except ValueError:
            raise OSError("TheSportsDB sent something that isn't data") from None
        if not isinstance(found, dict):
            raise OSError("TheSportsDB sent something else")
        if "Message" in found:
            if "no data" in str(found["Message"]).lower():
                return []
            raise OSError("TheSportsDB refused: " + str(found["Message"])[:80])
        value = next(iter(found.values()), None)
        if isinstance(value, str):
            raise OSError("TheSportsDB refused: " + value[:80])
        return [row for row in value or [] if isinstance(row, dict)]

    def v1(self, name, **query):
        return self.rows(f"/api/v1/json/{urllib.parse.quote(self.key, safe='')}/{name}.php?" + urllib.parse.urlencode(query))

    def v2(self, path):
        return self.rows(f"/api/v2/json/{path}", {"X-API-KEY": self.key})

    def day(self, day, sport):
        return self.v1("eventsday", d=day.isoformat(), s=sport.replace(" ", "_"))

    def tv(self, day, sport):
        # Everything of a day in one answer ends after some 300 lines, which is before the evening games in America begin.
        return [row for country in COUNTRIES for row in self.v1("eventstv", d=day.isoformat(), a=country, s=sport)]

    def live(self):
        if not self.free:
            return self.v2("livescore/all")
        return [row for sport in LIVE_SPORTS for row in self.v1("livescore", s=sport)]

    def teams(self, path):
        number, name, _ = LEAGUES[path]
        found = [t for t in self.v1("search_all_teams", l=name) if str(number) in {text(t.get("idLeague" + n)) for n in ("", "2", "3", "4", "5", "6", "7")}]
        if self.free:
            return found
        # Asking by name misses every team that is still filed under a league's former name, such as most of college football.
        # The list by number has them all, with fewer details.
        every = {text(t.get("idTeam")): t for t in self.v2(f"list/teams/{number}")}
        for t in found:
            every[text(t.get("idTeam"))] = {**every.get(text(t.get("idTeam")), {}), **{k: v for k, v in t.items() if v not in (None, "")}}
        return list(every.values())

    def table(self, path):
        return self.v1("lookuptable", l=LEAGUES[path][0])

    def season_name(self, path):
        return next((text(row.get("strCurrentSeason")) for row in self.v1("lookupleague", id=LEAGUES[path][0])), None)

    def season(self, path, name):
        return self.v1("eventsseason", id=LEAGUES[path][0], s=name)


# --- Keeping the answers ------------------------------------------------------------------------------------------

class Store:
    def __init__(self, source, folder, clock=time.time):
        self.source, self.folder, self.clock = source, Path(folder), clock
        self.lock = threading.RLock()
        self.days = {}      # (UTC day, sport) -> events
        self.listings = {}  # UTC day -> TV listings
        self.live = {}      # event number -> its live entry
        self.teams = {}     # path -> {number: team}
        self.tables = {}    # path -> groups
        self.results = {}   # path -> event number -> how it ended, see result()
        self.names = {}     # path -> team number -> name, for the teams in there
        self.past = {}      # path -> whether those are of the season before, as the new one hasn't begun
        self.asked = {}     # what was asked for, and when it last worked
        self.failed = {}    # and when it last didn't
        self.live_at = 0
        self.days_at = 0
        self.pages = {}     # address -> (tag, plain, gzipped)
        self.folder.mkdir(parents=True, exist_ok=True)
        self.load()

    # What a restart shouldn't lose.
    def load(self):
        try:
            saved = json.loads((self.folder / "kept.json").read_text())
            self.days = {tuple(k.split("|")): v for k, v in saved["days"].items()}
            # An older version kept them by day alone, and cut off.
            self.listings = {k: v for k, v in saved["listings"].items() if " " in k}
            self.teams, self.tables = saved["teams"], saved["tables"]
            self.results, self.names, self.past = ({k: v for k, v in saved.get(part, {}).items() if k in TALLIED} for part in ("results", "names", "past"))
            self.asked, self.days_at = saved["asked"], saved["days_at"]
            if not self.source.free and saved.get("free", True):
                # The free key gave a few of everything. With the paid one all of it is worth asking for again, right away.
                self.asked = {}
            if saved.get("teams_by") != TEAMS_BY:
                self.asked = {k: v for k, v in self.asked.items() if not k.startswith("teams ")}
            # Live scores aren't kept, so after a restart they come first. Until then every Thor would say they are down.
            self.asked.pop("live", None)
        except (OSError, ValueError, KeyError, AttributeError):
            pass

    def save(self):
        with self.lock:
            kept = json.dumps({"days": {"|".join(k): v for k, v in self.days.items()}, "listings": self.listings, "teams": self.teams, "tables": self.tables,
                               "asked": self.asked, "days_at": self.days_at, "free": self.source.free, "teams_by": TEAMS_BY,
                               "results": self.results, "names": self.names, "past": self.past})
        new = self.folder / "kept.new"
        new.write_text(kept)
        os.replace(new, self.folder / "kept.json")

    KEEP = ("idEvent", "idLeague", "strEvent", "strTimestamp", "dateEvent", "dateEventLocal", "strTime", "strHomeTeam", "strAwayTeam", "idHomeTeam", "idAwayTeam",
            "intHomeScore", "intAwayScore", "strStatus", "strPostponed", "strVenue", "strCity", "strResult", "intRound")

    def due(self, name, every):
        now = self.clock()
        return now - self.asked.get(name, 0) >= every and now - self.failed.get(name, 0) >= 60

    def attempt(self, name, ask):
        """Asks, and keeps what was there before when it fails."""
        try:
            ask()
        except Busy:
            raise
        except Exception as error:  # One odd record must not hold up everything that comes after it.
            log.warning("%s: %s", name, error if isinstance(error, OSError) else repr(error))
            with self.lock:
                self.failed[name] = self.clock()
            return False
        with self.lock:
            self.asked[name] = self.clock()
            self.failed.pop(name, None)
        return True

    def refresh(self, stop=lambda: False):
        try:
            return self.round(stop)
        except Busy as error:
            # Whatever wasn't asked for is still due, with the live scores first.
            if "says to slow down" in str(error):
                log.warning("%s", error)
            return 1

    def round(self, stop):
        """One round: live scores first, then whatever is due, the nearest days before the rest. Returns how much was asked for."""
        count, misses = 0, 0
        # The free key has five requests to make for the live scores and few to spare.
        live, near = (150, 1200) if self.source.free else (55, 300)
        if self.due("live", live):
            count += 1
            self.attempt("live", self.ask_live)
        today = datetime.fromtimestamp(self.clock(), timezone.utc).date()
        # A day in America reaches into the next one in UTC.
        for offset in (0, 1, -1, 2, 3, 4, 5, 6, 7):
            day = today + timedelta(days=offset)
            for sport in SPORTS:
                if stop():
                    return count
                if self.due(f"day {day} {sport}", near if -1 <= offset <= 1 else 3 * 3600):
                    count += 1
                    misses = 0 if self.attempt(f"day {day} {sport}", lambda: self.ask_day(day, sport)) else misses + 1
                    if misses == 3:
                        return count  # That is not one sport's trouble.
                if self.due(f"tv {day} {sport}", 3 * 3600):
                    count += 1
                    self.attempt(f"tv {day} {sport}", lambda: self.ask_tv(day, sport))
                if self.due("live", live):
                    count += 1
                    self.attempt("live", self.ask_live)
        for path in LEAGUES:
            if stop() or self.due("live", live):
                return count
            if LEAGUES[path][2] not in EVENT_SPORTS and self.due(f"teams {path}", 7 * 86400):
                count += 1
                self.attempt(f"teams {path}", lambda: self.ask_teams(path))
            if path.startswith("soccer/") and self.due(f"table {path}", 6 * 3600):
                count += 1
                self.attempt(f"table {path}", lambda: self.ask_table(path))
        # A few games of a season say nothing about a record, and the free key gives no more.
        for path in [] if self.source.free else TALLIED:
            if stop() or self.due("live", live):
                return count
            if self.due(f"season {path}", 12 * 3600):
                count += 1
                self.attempt(f"season {path}", lambda: self.ask_season(path))
        self.forget(today)
        return count

    def forget(self, today):
        old = (today - timedelta(days=3)).isoformat()
        with self.lock:
            self.days = {k: v for k, v in self.days.items() if k[0] >= old}
            self.listings = {k: v for k, v in self.listings.items() if k >= old}
            self.asked = {k: v for k, v in self.asked.items() if not re.match(r"(day|tv) (\S+)", k) or k.split(" ")[1] >= old}

    def ask_live(self):
        rows = self.source.live()
        now = self.clock()
        with self.lock:
            # The feed keeps games around for a day after they ended.
            self.live = {text(r.get("idEvent")): r for r in rows if now - (when(r.get("strTimestamp")) or 0) < 14 * 3600}
            self.live_at = now
        self.write()

    def ask_day(self, day, sport):
        rows = [{k: r.get(k) for k in self.KEEP} for r in self.source.day(day, sport) if text(r.get("idLeague")) in PATHS]
        with self.lock:
            self.days[(day.isoformat(), sport)] = rows
            self.days_at = self.clock()

    def ask_tv(self, day, sport):
        found = {}
        for row in self.source.tv(day, sport):
            if row.get("strCountry") in COUNTRIES:
                found.setdefault(text(row.get("idEvent")), []).append({k: row.get(k) for k in ("strCountry", "strChannel")})
        with self.lock:
            self.listings[f"{day.isoformat()} {sport}"] = found

    def ask_teams(self, path):
        found = {}
        for t in self.source.teams(path):
            if text(t.get("idTeam")) and text(t.get("strTeam")):
                record = team_record(path, text(t["idTeam"]), text(t["strTeam"]), t)
                found[record["id"]] = record
        with self.lock:
            # The free key hands out a few teams only. Better those than none.
            if found or path not in self.teams:
                self.teams[path] = found

    def note(self, path, rows):
        """Keeps how these games ended."""
        now = self.clock()
        with self.lock:
            results, names = self.results.setdefault(path, {}), self.names.setdefault(path, {})
            for event in rows:
                number, ended = text(event.get("idEvent")), result(event, now)
                if number and ended:
                    results[number] = ended
                    names[ended[1]], names[ended[2]] = text(event.get("strHomeTeam")) or "?", text(event.get("strAwayTeam")) or "?"

    def ask_season(self, path):
        name = self.source.season_name(path)
        if not name or not re.fullmatch(r"\d{4}(-\d{4})?", name):
            return
        rows = self.source.season(path, name)
        begun = any((r := result(e, self.clock())) and r[6] not in (PRESEASON, QUALIFIER) for e in rows)
        if not begun:
            rows = self.source.season(path, season_before(name))
        if len(rows) >= 3000:
            log.warning("%s: %d games are more than one answer holds, so its table may be short", path, len(rows))
        with self.lock:
            self.results[path], self.names[path], self.past[path] = {}, {}, not begun
        self.note(path, rows)

    def standings(self):
        """Everyone's record and the tables, with the games that ended since the season was last asked for."""
        now, records, tables = self.clock(), {}, {}
        for path in TALLIED:
            if path not in self.results:
                continue
            ended = dict(self.results[path])
            names = dict(self.names.get(path, {}))
            for rows in self.days.values():
                for event in rows:
                    if not self.past.get(path) and text(event.get("idLeague")) == str(LEAGUES[path][0]) and (one := result(event, now)):
                        ended[text(event.get("idEvent"))] = one
                        names[one[1]], names[one[2]] = text(event.get("strHomeTeam")) or "?", text(event.get("strAwayTeam")) or "?"
            ended = once(path, ended.values())
            tallied = tally(path, ended)
            if not tallied:
                continue
            if not self.past.get(path):
                records[path] = {number: record_text(path, t) for number, t in tallied.items()}
            if "college" not in path or path in DIVISIONS:
                tables[path] = tally_groups(path, tallied, self.teams, names, ended)
        return records, tables

    def ask_table(self, path):
        rows = self.source.table(path)
        with self.lock:
            self.tables[path] = table_rows(rows, path, self.teams)

    # What the Apple TVs are given.

    def health(self):
        """ "ok", or "down" when what is here is too old to be called a score."""
        now = self.clock()
        return "ok" if now - self.live_at < 600 and now - self.days_at < 1800 else "down"

    def notice(self):
        """A line of your own for everyone's Sports page: see `thor-scores-notice`."""
        try:
            return text((self.folder / "notice.txt").read_text()[:200].replace("\n", " "))
        except OSError:
            return None

    def write(self):
        now, days = self.clock(), {}
        with self.lock:
            channels = {}
            for day in self.listings.values():
                for number, found in day.items():
                    channels.setdefault(number, []).extend(found)
            records, tables = self.standings()
            # Their own table knows the finer rules, such as points that were taken away.
            tables.update({path: groups for path, groups in self.tables.items() if groups})
            seen = set()
            for rows in self.days.values():
                for event in rows:
                    number = text(event.get("idEvent"))
                    if number in seen:
                        continue
                    seen.add(number)
                    try:
                        made = game(event, self.live.get(number), self.teams, channels.get(number, []), now, records)
                    except (KeyError, TypeError, ValueError) as error:
                        log.warning("event %s left out: %r", number, error)
                        continue
                    if made:
                        path, day, one = made
                        days.setdefault(day, {}).setdefault(path, []).append(one)
            today = datetime.fromtimestamp(now, EAST).date()
            health, notice, pages = self.health(), self.notice(), {}
            for offset in range(-2, 9):
                day = (today + timedelta(days=offset)).strftime("%Y%m%d")
                leagues = {path: sorted(games, key=lambda g: (g["start"], g["id"])) for path, games in sorted(days.get(day, {}).items())}
                page = {"v": 1, "scores": health, "leagues": leagues}
                if notice:
                    page["notice"] = notice
                pages[f"/v1/day/{day}.json"] = page
            for path, teams in self.teams.items():
                pages[f"/v1/teams/{path}.json"] = {"v": 1, "teams": sorted(teams.values(), key=lambda t: t["name"])}
            for path, groups in tables.items():
                if groups:
                    pages[f"/v1/table/{path}.json"] = {"v": 1, "groups": groups}
            pages["/v1/tables.json"] = {"v": 1, "tables": sorted(path for path, groups in tables.items() if groups)}
            self.pages = {address: self.packed(address, page) for address, page in pages.items()}

    def packed(self, address, page):
        plain, before = json.dumps(page, ensure_ascii=False, separators=(",", ":")).encode(), self.pages.get(address)
        if before and before[1] == plain:
            return before
        return '"' + hashlib.sha256(plain).hexdigest()[:20] + '"', plain, gzip.compress(plain, 6, mtime=0)

    def status(self):
        now = self.clock()
        return {"scores": self.health(), "live_age": int(now - self.live_at) if self.live_at else None, "schedule_age": int(now - self.days_at) if self.days_at else None,
                "key": "free, 3 games per sport and day" if self.source.free else "paid", "asked_last_minute": sum(1 for c in list(self.source.calls) if time.monotonic() - c < 60),
                "resting": max(0, int(self.source.resting - time.monotonic())),
                "games": sum(len(v) for v in self.days.values()), "leagues_with_teams": sum(1 for t in self.teams.values() if t), "results": sum(len(v) for v in self.results.values()), "notice": self.notice()}


# --- Answering the Apple TVs --------------------------------------------------------------------------------------

def handler(store):
    class Answer(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"
        server_version, sys_version = "ThorScores", ""
        timeout = 20

        def do_GET(self, body=True):
            path = self.path.split("?")[0]
            # Only for whoever sits at the server itself. Whatever comes through a tunnel or a proxy says so.
            forwarded = any(self.headers.get(h) for h in ("Cf-Connecting-Ip", "Cf-Ray", "X-Forwarded-For", "X-Real-Ip", "Forwarded"))
            if path == "/status" and not forwarded and self.client_address[0] in ("127.0.0.1", "::1"):
                return self.reply(200, json.dumps(store.status()).encode(), {"Cache-Control": "no-store"}, body)
            page = store.pages.get(urllib.parse.unquote(path))
            if not page:
                return self.reply(404 if store.pages else 503, b"{}", {}, body)
            tag, plain, small = page
            headers = {"ETag": tag, "Cache-Control": "public, max-age=20", "Vary": "Accept-Encoding"}
            if tag in (self.headers.get("If-None-Match") or "").replace("W/", ""):
                return self.reply(304, b"", headers, False)
            if "gzip" in (self.headers.get("Accept-Encoding") or ""):
                return self.reply(200, small, {**headers, "Content-Encoding": "gzip"}, body)
            self.reply(200, plain, headers, body)

        def do_HEAD(self):
            self.do_GET(False)

        def reply(self, code, data, headers, body):
            self.send_response(code)
            for name, value in headers.items():
                self.send_header(name, value)
            if code != 304:
                self.send_header("Content-Type", "application/json; charset=utf-8")
                self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            if body:
                self.wfile.write(data)

        def log_message(self, *_):
            """Who watches what is nobody's business."""

    return Answer


class Server(ThreadingHTTPServer):
    daemon_threads = True
    request_queue_size = 256

    def handle_error(self, request, client_address):
        """An Apple TV that hangs up halfway is no news."""


def main():
    logging.basicConfig(level=logging.INFO, format="%(message)s", stream=sys.stdout)
    key = os.environ.get("SPORTSDB_KEY", "").strip() or "123"
    host, _, port = os.environ.get("LISTEN", "127.0.0.1:8377").rpartition(":")
    folder = os.environ.get("STATE_DIRECTORY") or os.environ.get("DATA") or "./data"
    source = Source(key, int(os.environ.get("CALLS_PER_MINUTE") or 0) or None)
    store = Store(source, folder)
    store.write()
    server = Server((host or "127.0.0.1", int(port)), handler(store))
    threading.Thread(target=server.serve_forever, daemon=True).start()
    log.info("Answering on %s, with the %s key", server.server_address, "free" if source.free else "paid")
    if source.free:
        log.info("The free key gives 3 games per sport and day. It is for trying things out, not for an app in the store.")

    ended = source.stopped
    for name in (signal.SIGTERM, signal.SIGINT):
        signal.signal(name, lambda *_: ended.set())
    saved = time.time()
    while not ended.is_set():
        try:
            asked = store.refresh(ended.is_set)
            # Also without news: a game that begins, and a server that lost its source, are both news to Thor.
            store.write()
            if asked and time.time() - saved > 120:
                store.save()
                saved = time.time()
        except Exception:  # Whatever it is, the next round may work, and the pages from before are still there.
            log.exception("This round failed")
        ended.wait(10)
    store.save()
    server.shutdown()


if __name__ == "__main__":
    main()
