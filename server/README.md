# Scores server

Thor's scores, schedules and tables come from [TheSportsDB](https://www.thesportsdb.com). This small server is the only one that asks it. It holds the key, keeps the answers, and hands the same ones to every Apple TV, so the number of viewers doesn't matter to the plan's limit.

It is one Python file without dependencies, for Ubuntu 22.04 or later.

## Install

```
git clone --depth 1 -b dev https://github.com/KadenFreezie/Thor
cd Thor/server
sudo ./install.sh
```

The service starts with the machine and comes back by itself. It answers `127.0.0.1:8377` only, so nothing on the internet or the home network reaches it yet. 
Every hour it looks at the `stable` branch of this repository and updates itself, so a new version arrives with a release of Thor. If the new one doesn't answer, the one before comes back. Only `thor_scores.py` is replaced that way. It runs as a user without rights, sees no files of yours, and can't reach your home network. For the rest, run `git pull` and the same script again. The settings stay.

- `sudo thor-scores-update` looks right now.
- `sudo systemctl disable --now thor-scores-update.timer` turns it off.

## Let Apple TVs reach it

**On a home server, always through a Cloudflare Tunnel.** The address in the app is one that everyone who has the app can read. With a tunnel it leads to Cloudflare, and the home address appears nowhere. No port is opened in the router either.

1. Have a domain on Cloudflare.
2. In Cloudflare's Zero Trust dashboard, create a tunnel and run the command it gives you on this server.
3. Give the tunnel one public hostname, such as `scores.example.com`, that leads to `http://127.0.0.1:8377`. Nothing else.
4. In DNS, no record of that domain may point to the home address.

Thor ignores an address that is a bare number, a home name or not HTTPS, and the build stops when the hostname isn't behind Cloudflare.

A rented server can go without: `sudo ./install.sh scores.example.com` sets up Caddy, and the domain then shows that server's address. The check in `build.yml` has to go for that.

## The key

```
sudo nano /etc/thor-scores.env
sudo systemctl restart thor-scores
```

Put it after `SPORTSDB_KEY=`. It starts with the free key, which gives 3 games per sport and day. An app in the store needs a paid plan. Never put the key in this repository.

## Records and tables

TheSportsDB has tables for the big soccer leagues only, and no records such as 11-3. With a paid key the server reads each league's season twice a day and counts them itself, by division for the NFL, NBA, NHL and MLB, by conference for college football, and as one table for the Champions League and the other UEFA cups. The conferences are written down in `CONFERENCES` and need a look before each season. Teams that are level may stand in another order than in the official table, which has more rules for that. Games of the last days count within minutes.

## Tell Thor where it is

On GitHub, under **Settings > Secrets and variables > Actions > Variables**, add `SCORES_URL` with `https://scores.example.com`. The next build uses it. Without it there are no games to show, so nothing is published.

## When something is down

| What happens | What viewers see |
|---|---|
| This server doesn't answer | Games from the last visit without live scores, and a line on the Sports page that says so |
| TheSportsDB doesn't answer, or the key ran out | The same. The server keeps the games and says that the scores are old |
| You plan maintenance | Your own words: `sudo thor-scores-notice "Maintenance until 5 PM"`, and without words to take it away |

Finding channels, the guide and playback never depend on this server. A restart loses nothing, and the service comes back by itself after a crash or a reboot.

## Look inside

- `curl http://127.0.0.1:8377/status` on the server says how old everything is and which kind of key is in use. Nobody else gets to see it.
- `journalctl -u thor-scores -f` shows what went wrong. Keys and viewers are never logged.
- `python3 -m unittest` in this folder runs the tests.
