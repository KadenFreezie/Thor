"""python3 -m unittest, in this folder. Nothing here asks TheSportsDB."""
import json
import re
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
from pathlib import Path

import thor_scores as ts

START = ts.when("2026-10-04T17:00:00")


def event(**more):
    return {"idEvent": "1", "idLeague": "4391", "strEvent": "Houston Texans vs Dallas Cowboys", "strTimestamp": "2026-10-04T17:00:00", "dateEvent": "2026-10-04",
            "strHomeTeam": "Houston Texans", "strAwayTeam": "Dallas Cowboys", "idHomeTeam": "134926", "idAwayTeam": "134934", "intHomeScore": None, "intAwayScore": None,
            "strStatus": "NS", "strPostponed": "no", "strVenue": "NRG Stadium", "strCity": "Houston, TX", "strResult": "", **more}


def made(one, now=START, live=None, tv=()):
    return ts.game(one, live, {}, list(tv), now)


class Games(unittest.TestCase):
    def test_before_during_after(self):
        path, day, one = made(event(), START - 60)
        self.assertEqual((path, day, one["state"], one["id"]), ("football/nfl", "20261004", "pre", "t1"))
        self.assertEqual((one["home"]["short"], one["home"]["others"], one["away"]["code"]), ("Texans", ["Houston", "Texans"], "DC"))
        self.assertNotIn("score", one["home"])
        live = {"strStatus": "Q3", "strProgress": "4:12", "intHomeScore": "17", "intAwayScore": "10"}
        one = made(event(), START + 7200, live)[2]
        self.assertEqual((one["state"], one["status"], one["home"]["score"], one["away"]["score"]), ("in", "Q3 4:12", "17", "10"))
        # Live data that lags behind must not reopen a game that is over.
        done = event(strStatus="AOT", intHomeScore="30", intAwayScore="34",
                     strResult=" Houston Texans Quarter 1:<br>10 3 <br>Quarter 2<br>6 3 <br>Quarter 3<br>7 14 <br>Quarter 4<br>7 14 <br>Overtime<br>0 0")
        one = made(done, START + 9999, live)[2]
        self.assertEqual((one["state"], one["status"], one["away"].get("win"), one["home"].get("win")), ("post", "Final/OT", True, None))
        self.assertEqual((one["home"]["line"], one["away"]["line"]), (["10", "6", "7", "7", "0"], ["3", "3", "14", "14", "0"]))

    def test_nobody_says_how_it_stands(self):
        one = made(event(intHomeScore="0", intAwayScore="0"), START + 3600)[2]
        self.assertEqual((one["state"], one["status"]), ("in", ""))
        self.assertNotIn("score", one["home"])
        self.assertEqual(made(event(), START + 5 * 3600)[2]["state"], "post")
        # A game stuck in its third quarter since yesterday isn't on.
        self.assertEqual(made(event(strStatus="Q3"), START + 20 * 3600)[2]["state"], "post")

    def test_the_nfl_says_it_in_words(self):
        def on(said, status=None, day="NS", at=5400):
            live = {"strStatus": status, "strProgress": said, "intHomeScore": "14", "intAwayScore": "0"}
            one = made(event(strStatus=day), START + at, live)[2]
            return one["state"], one["status"], one["home"].get("score"), one["away"].get("score")
        # As it came on 28 December 2026, when no NFL game had a score.
        self.assertEqual(on("2:52 - 3rd"), ("in", "Q3 2:52", "14", "0"))
        self.assertEqual(on(":41 - 4th"), ("in", "Q4 :41", "14", "0"))
        self.assertEqual(on("End of 1st"), ("in", "Q1", "14", "0"))
        self.assertEqual(on("Halftime"), ("in", "Halftime", "14", "0"))
        self.assertEqual(on("5:21 - OT"), ("in", "Overtime", "14", "0"))
        self.assertEqual(on("Final"), ("post", "Final", "14", "0"))
        self.assertEqual(on("Final/OT"), ("post", "Final/OT", "14", "0"))
        self.assertEqual(on("Postponed"), ("post", "Postponed", None, None))
        # Words nobody has seen before cost the words, and not the score.
        self.assertEqual(on("Injury timeout"), ("in", "", "14", "0"))
        self.assertEqual(on("12/28 - 8:15 PM EST", at=-600), ("pre", "", None, None))
        # An empty live entry, or one that waits for the start, doesn't hide what the game itself says.
        for said, status in ((None, None), (None, "NS")):
            self.assertEqual(made(event(strStatus="HT", intHomeScore="14", intAwayScore="0"), START + 5400, {"strStatus": status, "strProgress": said, "intHomeScore": None, "intAwayScore": None})[2]["home"]["score"], "14")

    def test_postponed_and_final_words(self):
        one = made(event(strStatus="PST", intHomeScore="0", intAwayScore="0"))[2]
        self.assertEqual((one["state"], one["status"], one["home"].get("score")), ("post", "Postponed", None))
        # The NFL's live feed ends without a status.
        one = made(event(), START + 9000, {"strStatus": None, "strProgress": "Final", "intHomeScore": "3", "intAwayScore": "0"})[2]
        self.assertEqual((one["status"], one["home"]["score"]), ("Final", "3"))

    def test_days(self):
        # Eight in the evening in New York is already tomorrow in UTC.
        self.assertEqual(made(event(strTimestamp="2026-10-05T00:20:00"))[1], "20261004")
        golf = event(idLeague="4425", strEvent="Some Open", strTimestamp="2026-10-04T00:00:00", strHomeTeam=None, strAwayTeam=None, strStatus="")
        path, day, one = made(golf, START)
        self.assertEqual((path, day, one["on"], one["state"]), ("golf/pga", "20261004", "2026-10-04", "in"))
        self.assertIsNone(made(event(idLeague="4444")))

    def test_periods(self):
        innings = " Milwaukee Brewers Innings:<br>0 0 2 0 0 0 1 0  <br>Hits: 7 - Errors: 0<br><br>San Diego Padres Innings:<br>0 2 0 0 0 0 0 0 0 <br>Hits: 9"
        self.assertEqual(ts.periods(innings, "3", "2"), (["0", "0", "2", "0", "0", "0", "1", "0"], ["0", "2"] + ["0"] * 7))
        self.assertEqual(ts.periods(innings, "9", "2"), ([], []))
        self.assertEqual(ts.periods(None, "9", "2"), ([], []))

    def test_words(self):
        for sport, status, clock, words in [("Soccer", "2H", "78", "78'"), ("Soccer", "HT", "45+4", "Halftime"), ("Baseball", "IN7", "", "Inning 7"),
                                            ("Basketball", "Q3", "4", "Q3"), ("Ice Hockey", "P2", "19", "P2"), ("Soccer", "NS", None, None)]:
            self.assertEqual(ts.progress(sport, status, clock or ""), words)


class Teams(unittest.TestCase):
    def test_names_and_colours(self):
        t = ts.team_record("baseball/mlb", "1", "Boston Red Sox", {"strTeamShort": "BOS", "strColour1": "#FFFFFF", "strColour2": "#BD3039", "idESPN": "2"})
        self.assertEqual((t["short"], t["others"], t["code"], t["color"], t["was"]), ("Red Sox", ["Boston", "Red Sox"], "BOS", "bd3039", "2"))
        t = ts.team_record("soccer/eng.1", "2", "Arsenal", {"strTeamAlternate": "Arsenal Football Club, AFC, Arsenal FC", "idESPN": "0"})
        self.assertEqual((t["short"], t["others"], t["code"]), ("Arsenal", ["Arsenal Football Club", "Arsenal FC"], "ARS"))
        self.assertNotIn("was", t)

    def test_networks(self):
        def on(*pairs):
            return ts.networks([{"strCountry": c, "strChannel": n} for c, n in pairs])
        us = "United States"
        self.assertEqual(on(("Norway", "V Sport"), (us, "MLB.tv"), (us, "WBAL TV"), (us, "Fox Sports 1 US"), (us, "NHL Network USA"), ("Canada", "TSN 1")),
                         ["FS1", "NHL Network", "WBAL TV", "MLB.TV"])
        self.assertEqual(on(("Canada", "TSN 1"), ("Norway", "V Sport")), ["TSN 1"])
        self.assertEqual(on((us, "NBC (WCAU Philadelphia only)"), (us, "ESPN +")), ["NBC", "ESPN+"])


def ended(number, home, away, at="2026-10-01T20:00:00", status="FT", stage="1", teams=(("1", "Houston Texans"), ("2", "Tennessee Titans"))):
    """A game that is over, as a season lists it."""
    (h, hn), (a, an) = teams
    return {"idEvent": number, "idHomeTeam": h, "strHomeTeam": hn, "idAwayTeam": a, "strAwayTeam": an, "intHomeScore": str(home), "intAwayScore": str(away),
            "strStatus": status, "intRound": stage, "strTimestamp": at}


class Records(unittest.TestCase):
    NOW = ts.when("2026-12-27T00:00:00")

    def tally(self, path, *events):
        return ts.tally(path, [r for r in (ts.result(e, self.NOW) for e in events) if r])

    def test_what_counts(self):
        nfl = self.tally("football/nfl", ended("1", 20, 3, stage="500"), ended("2", 20, 3), ended("3", 10, 10, "2026-10-08T20:00:00", "AOT"), ended("4", 3, 9, "2026-10-15T20:00:00"),
                         ended("5", 30, 0, "2026-10-22T20:00:00", stage="160"), ended("6", 0, 0, status="PST"), {**ended("7", 0, 0), "intHomeScore": None}, ended("8", 9, 0, status="Q3"))
        self.assertEqual((ts.record_text("football/nfl", nfl["1"]), ts.record_text("football/nfl", nfl["2"])), ("1-1-1", "1-1-1"))
        self.assertEqual((nfl["1"]["for"], nfl["1"]["run"]), (33, ["L", 1]))
        # A bowl game counts for a college.
        college = self.tally("football/college-football", ended("1", 20, 3), ended("2", 20, 3, stage="160"))
        self.assertEqual(ts.record_text("football/college-football", college["1"]), "2-0")
        ice = self.tally("hockey/nhl", ended("1", 2, 1, status="AOT"), ended("2", 1, 2, status="AP"), ended("3", 1, 4))
        self.assertEqual([ts.record_text("hockey/nhl", ice[n]) for n in "12"], ["1-1-1", "2-0-1"])
        self.assertEqual(self.tally("basketball/nba", ended("1", 90, 90)), {})
        ball = self.tally("soccer/eng.2", ended("1", 1, 1), ended("2", 2, 0))
        self.assertEqual(ts.record_text("soccer/eng.2", ball["1"]), "1-1-0")

    def test_divisions(self):
        nfl = {"1": "Houston Texans", "2": "Tennessee Titans", "3": "Buffalo Bills", "4": "Green Bay Packers"}
        events = [ended(str(i), 20, 10, f"2026-10-{i:02}T20:00:00", teams=((h, nfl[h]), (a, nfl[a]))) for i, (h, a) in enumerate((("1", "2"), ("1", "3"), ("3", "4"), ("2", "4")), 1)]
        groups = ts.tally_groups("football/nfl", self.tally("football/nfl", *events), {}, nfl)
        self.assertEqual([g["name"] for g in groups], ["AFC East", "AFC South", "NFC North"])
        south = groups[1]["rows"]
        self.assertEqual([r["team"]["short"] for r in south], ["Texans", "Titans"])
        self.assertEqual({k: south[1]["stats"][k] for k in ("wins", "losses", "winpercent", "gamesbehind", "streak", "pointsfor")},
                         {"wins": "1", "losses": "1", "winpercent": ".500", "gamesbehind": "1", "streak": "W1", "pointsfor": "30"})
        self.assertEqual((south[0]["stats"]["winpercent"], south[0]["stats"]["gamesbehind"]), ("1.000", "-"))
        # A team nobody has heard of: better one long list than a team left out.
        odd = {**nfl, "4": "London Monarchs"}
        with self.assertLogs(ts.log):
            self.assertEqual([g["name"] for g in ts.tally_groups("football/nfl", self.tally("football/nfl", *events), {}, odd)], ["NFL"])
        self.assertEqual((ts.season_before("2026-2027"), ts.season_before("2026")), ("2025-2026", "2025"))


    def test_listed_twice(self):
        games = [ts.result(ended(str(i), 20, 3, at), START + 200 * 86400) for i, at in enumerate(("2026-10-10T20:00:00", "2026-10-11T00:30:00", "2026-11-21T20:00:00"))]
        self.assertEqual(len(ts.once(ts.COLLEGE, games)), 2)
        # In baseball the same two play three days in a row.
        self.assertEqual(len(ts.once("baseball/mlb", games)), 3)

    def test_one_table_for_a_cup(self):
        cup = "soccer/uefa.champions"
        games = [ts.result(ended(str(i), 2, 1, at), START + 300 * 86400) for i, at in enumerate(("2026-07-14T18:00:00", "2026-08-26T19:00:00", "2026-09-08T19:00:00", "2027-01-27T20:00:00", "2027-02-17T20:00:00"))]
        self.assertEqual(ts.record_text(cup, ts.tally(cup, games)["1"]), "2-0-0")
        # Level on points and on the difference: whoever scored more comes first.
        level = ts.tally(cup, [[START, "1", "2", 3, 3, False, 1], [START, "3", "4", 1, 1, False, 1]])
        self.assertEqual([r["team"]["id"] for r in ts.tally_groups(cup, level, {}, {n: n for n in "1234"})[0]["rows"]], ["t1", "t2", "t3", "t4"])

    def test_conferences(self):
        teams = {ts.COLLEGE: {f"t{n}": {"id": f"t{n}", "name": name, "short": name} for n, name in {"1": "Tennessee", "2": "Texas", "3": "Notre Dame", "4": "Furman", "5": "Texas A&M"}.items()}}
        season = [ended("1", 20, 3, "2026-10-10T20:00:00"), ended("2", 20, 3, "2026-10-17T20:00:00"), ended("3", 20, 3, "2026-12-05T20:00:00")]
        for event, (home, away) in zip(season, (("2", "1"), ("1", "4"), ("1", "2"))):
            event.update(idHomeTeam=home, idAwayTeam=away)
        season.append({**ended("4", 20, 3, "2026-09-12T20:00:00"), "idHomeTeam": "3", "idAwayTeam": "5"})
        results = [ts.result(e, START + 200 * 86400) for e in season]
        with self.assertLogs(ts.log):
            groups = ts.tally_groups(ts.COLLEGE, ts.tally(ts.COLLEGE, results), teams, {}, results)
        self.assertEqual([g["name"] for g in groups], ["SEC", "Independents"])
        sec = [(r["team"]["name"], r["stats"]["conference"], r["stats"]["wins"], r["stats"]["losses"]) for r in groups[0]["rows"]]
        # The title game counts for the season and not for the conference. Furman plays a level below.
        self.assertEqual(sec, [("Texas", "1-0", "1", "1"), ("Tennessee", "0-1", "2", "1"), ("Texas A&M", None, "0", "1")])
        self.assertIsNone(groups[1]["rows"][0]["stats"]["conference"])
        members = [m.strip() for group in ts.CONFERENCES.values() for m in group.split(",")]
        self.assertEqual((len(members), len(set(members))), (138, 138))


class Fake:
    """TheSportsDB, as far as the store can tell."""
    free, calls, resting = False, [], 0

    def __init__(self):
        self.broken = False

    def answer(self, rows):
        if self.broken:
            raise OSError("gone")
        return rows

    def day(self, day, sport):
        return self.answer([event()] if (day.isoformat(), sport) == ("2026-10-04", "American Football") else [])

    def tv(self, day, sport): return self.answer([{"idEvent": "1", "strCountry": "United States", "strChannel": "CBS"}] if (day.isoformat(), sport) == ("2026-10-04", "American Football") else [])
    def live(self): return self.answer([{**event(), "strStatus": "Q2", "strProgress": "", "intHomeScore": "7", "intAwayScore": "3"}])
    def teams(self, path): return self.answer([{"idTeam": "134926", "strTeam": "Houston Texans", "strTeamShort": "HOU", "strColour1": "#03202F"}] if path == "football/nfl" else [])
    def season_name(self, path): return self.answer("2026" if path == "football/nfl" else None)
    def season(self, path, name): return self.answer([ended("50", 7, 3, "2026-09-10T20:00:00")] if name == "2026" else [])
    def table(self, path): return self.answer([{"idTeam": "9", "strTeam": "Arsenal", "intRank": "1", "intGoalDifference": "4", "intPoints": "12"}] if path == "soccer/eng.1" else [])


class Keeping(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.addCleanup(self.folder.cleanup)
        self.now, self.source = START + 3600, Fake()
        self.store = ts.Store(self.source, self.folder.name, lambda: self.now)

    def page(self, address):
        return json.loads(self.store.pages[address][1])

    def test_a_round(self):
        self.store.refresh()
        self.store.write()
        day = self.page("/v1/day/20261004.json")
        one = day["leagues"]["football/nfl"][0]
        self.assertEqual((day["scores"], one["status"], one["tv"], one["home"]["code"], one["home"]["score"]), ("ok", "Q2", ["CBS"], "HOU", "7"))
        self.assertEqual(self.page("/v1/teams/football/nfl.json")["teams"][0]["name"], "Houston Texans")
        self.assertEqual(self.page("/v1/table/soccer/eng.1.json")["groups"][0]["rows"][0]["stats"]["pointdifferential"], "+4")
        self.assertIn("soccer/eng.1", self.page("/v1/tables.json")["tables"])
        self.assertEqual(self.page("/v1/day/20261012.json")["leagues"], {})

    def test_losing_the_source(self):
        self.store.refresh()
        self.source.broken = True
        self.now += 700
        self.store.refresh()
        self.store.write()
        day = self.page("/v1/day/20261004.json")
        # The games stay, and Thor learns that the scores can't be trusted.
        self.assertEqual((day["scores"], len(day["leagues"]["football/nfl"])), ("down", 1))
        self.source.broken = False
        self.now += 61
        self.store.refresh()
        self.store.write()
        self.assertEqual(self.page("/v1/day/20261004.json")["scores"], "ok")

    def test_restart_and_notice(self):
        self.store.refresh()
        self.store.save()
        with open(self.folder.name + "/notice.txt", "w") as f:
            f.write("Back at 5\n")
        again = ts.Store(self.source, self.folder.name, lambda: self.now)
        again.write()
        day = json.loads(again.pages["/v1/day/20261004.json"][1])
        self.assertEqual((day["scores"], day["notice"], len(day["leagues"])), ("down", "Back at 5", 1))
        self.assertLess(again.refresh(), 5)

    def test_every_team_of_a_league(self):
        source = ts.Source("a-paid-key")
        source.v1 = lambda name, **query: [{"idTeam": "1", "strTeam": "Tuskegee", "idLeague": "4479", "strColour1": "", "strTeamAlternate": "Golden Tigers"}]
        source.v2 = lambda path: [{"idTeam": "1", "strTeam": "Tuskegee", "strColour1": "#990000"}, {"idTeam": "2", "strTeam": "Texas A and M"}] if path == "list/teams/4479" else []
        found = {t["idTeam"]: t for t in source.teams("football/college-football")}
        self.assertEqual((found["1"]["strColour1"], found["1"]["strTeamAlternate"]), ("#990000", "Golden Tigers"))
        self.assertEqual(ts.team_record("football/college-football", "2", found["2"]["strTeam"])["name"], "Texas A&M")

    def test_colleges(self):
        made = lambda path, name, more=None: ts.team_record(path, "1", name, more)
        self.assertEqual(made("football/college-football", "Tennessee")["color"], "ff8200")
        self.assertEqual(made("football/college-football", "Clemson", {"strColour1": "#F56601"})["color"], "f56601")
        women = made("basketball/womens-college-basketball", "Texas A and M Women")
        self.assertEqual((women["name"], women["color"]), ("Texas A&M", "660000"))
        self.assertEqual(made("basketball/mens-college-basketball", "North Carolina A and T")["name"], "North Carolina A&T")
        self.assertNotIn("color", made("soccer/usa.1", "Tennessee"))
        self.assertTrue(all(re.fullmatch("[0-9a-f]{6}", c) for c in ts.SCHOOLS.values()))

    def test_records_on_the_cards(self):
        self.store.refresh()
        self.store.write()
        self.assertEqual(self.store.results["football/nfl"]["50"][3:5], [7, 3])
        table = self.page("/v1/table/football/nfl.json")["groups"]
        self.assertEqual([r["team"]["name"] for r in table[0]["rows"]], ["Houston Texans", "Tennessee Titans"])
        self.assertEqual(self.page("/v1/table/soccer/eng.1.json")["groups"][0]["rows"][0]["team"]["name"], "Arsenal")
        home = event()["idHomeTeam"]
        self.store.note("football/nfl", [ended("51", 1, 0, teams=((home, "Houston Texans"), ("2", "Tennessee Titans")))])
        self.store.write()
        self.assertEqual(self.page("/v1/day/20261004.json")["leagues"]["football/nfl"][0]["home"]["rec"], "1-0")

    def test_paid_key_asks_again(self):
        self.store.refresh()
        self.store.save()
        kept = Path(self.folder.name) / "kept.json"
        saved = json.loads(kept.read_text())
        self.assertFalse(saved["free"])
        self.assertTrue(ts.Store(self.source, self.folder.name, lambda: self.now).asked)
        # What was saved with the free key, or by a version that didn't note which, is asked for again. The games stay meanwhile.
        for before in ({**saved, "free": True}, {k: v for k, v in saved.items() if k != "free"}):
            kept.write_text(json.dumps(before))
            again = ts.Store(self.source, self.folder.name, lambda: self.now)
            self.assertEqual(again.asked, {})
            self.assertTrue(again.days)

    def test_teams_made_anew(self):
        self.store.refresh()
        self.store.save()
        kept = Path(self.folder.name) / "kept.json"
        kept.write_text(json.dumps({**json.loads(kept.read_text()), "teams_by": 0}))
        again = ts.Store(self.source, self.folder.name, lambda: self.now)
        self.assertFalse([k for k in again.asked if k.startswith("teams ") or k == "live"])
        self.assertIn("season football/nfl", again.asked)

    def test_one_odd_answer(self):
        self.source.tv = lambda day, sport: ["not a record"]
        self.store.refresh()
        self.assertIn("tv 2026-10-04 Basketball", self.store.failed)
        self.assertTrue(self.store.teams)

    def test_answers(self):
        self.store.refresh()
        self.store.write()
        server = ts.Server(("127.0.0.1", 0), ts.handler(self.store))
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        base = f"http://127.0.0.1:{server.server_address[1]}"
        with urllib.request.urlopen(base + "/v1/day/20261004.json") as answer:
            tag = answer.headers["ETag"]
            self.assertIn("leagues", json.load(answer))
        for path, headers, code in [("/status", {"Cf-Connecting-Ip": "203.0.113.9"}, 404), ("/status", {"X-Forwarded-For": "203.0.113.9"}, 404),
                                    ("/v1/day/20261004.json", {"If-None-Match": tag}, 304), ("/v1/../etc/passwd", {}, 404), ("/v1/day/20200101.json", {}, 404)]:
            with self.assertRaises(urllib.error.HTTPError) as caught:
                urllib.request.urlopen(urllib.request.Request(base + path, headers=headers))
            self.assertEqual(caught.exception.code, code)
            caught.exception.close()
        with urllib.request.urlopen(base + "/status") as answer:
            self.assertEqual(json.load(answer)["key"], "paid")


class Asking(unittest.TestCase):
    def test_every_league_once(self):
        self.assertEqual(len(ts.PATHS), len(ts.LEAGUES))

    def test_the_same_leagues_as_the_app(self):
        sports = (Path(__file__).parent.parent / "Core" / "Sports.swift").read_text()
        known = set(re.findall(r'League\(path: "([^"\\]+)"', sports)) | {"soccer/" + c for c in re.findall(r'club\("([^"]+)"', sports)}
        self.assertEqual(known, set(ts.LEAGUES))

    def test_the_key_stays_out_of_messages(self):
        source = ts.Source("secret99", base="http://127.0.0.1:9")
        with self.assertRaises(OSError) as caught:
            source.v1("eventsday", d="2026-10-04")
        self.assertNotIn("secret99", str(caught.exception))


class SlowDown(unittest.TestCase):
    def test_a_429_stops_everything_for_a_while(self):
        asked = []

        class Tired(ts.BaseHTTPRequestHandler):
            def do_GET(self):
                asked.append(self.path)
                self.send_response(429 if len(asked) > 2 else 200)
                self.end_headers()
                self.wfile.write(b'{"events":null}')

            def log_message(self, *_): pass

        server = ts.Server(("127.0.0.1", 0), Tired)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        source = ts.Source("paid", 6000, f"http://127.0.0.1:{server.server_address[1]}")
        with tempfile.TemporaryDirectory() as folder:
            store = ts.Store(source, folder)
            for _ in range(5):
                store.refresh()
            self.assertEqual(len(asked), 3)
            self.assertGreater(store.status()["resting"], 60)
            # Two of them worked, and the rest is still due.
            self.assertEqual(len(store.asked), 2)
            source.resting = 0
            store.refresh()
            self.assertEqual((len(asked), source.pause), (4, 180))

    def test_no_bursts(self):
        source = ts.Source("paid", 600)
        began = ts.time.monotonic()
        for _ in range(4):
            source.wait()
        self.assertGreater(ts.time.monotonic() - began, 0.28)


if __name__ == "__main__":
    unittest.main()
