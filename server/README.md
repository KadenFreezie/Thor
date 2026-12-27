# Scores server

Thor's scores, schedules and tables come from [TheSportsDB](https://www.thesportsdb.com). This small server is the only one that asks it. It holds the key, keeps the answers, and hands the same ones to every Apple TV, so the number of viewers doesn't matter to the plan's limit.

It is one Python file without dependencies, for Ubuntu 22.04 or later.

## Install

Point a domain such as `scores.example.com` to the server, then:

```
git clone --depth 1 -b dev https://github.com/KadenFreezie/Thor
cd Thor/server
sudo ./install.sh scores.example.com
```

That sets up the service and Caddy with a certificate. If something else already has port 443, the script leaves it alone. Pass the domain on to `http://127.0.0.1:8377` there, in nginx for example:

```
location / { proxy_pass http://127.0.0.1:8377; }
```

On a home network, leave the domain off: `sudo ./install.sh`. Apple TVs elsewhere then reach it through a Cloudflare Tunnel whose public hostname leads to `http://127.0.0.1:8377`. That needs no open ports and doesn't show your home's address.

To update, run `git pull` and the same script again. The settings stay.

## The key

```
sudo nano /etc/thor-scores.env
sudo systemctl restart thor-scores
```

Put it after `SPORTSDB_KEY=`. It starts with the free key, which gives 3 games per sport and day. An app in the store needs a paid plan. Never put the key in this repository.

## Tell Thor where it is

On GitHub, under **Settings > Secrets and variables > Actions > Variables**, add `SCORES_URL` with `https://scores.example.com`. The next build uses it. Without it, Thor reads the old feeds.

## When something is down

| What happens | What viewers see |
|---|---|
| This server doesn't answer | Games from the last visit without live scores, and a line on the Sports page that says so |
| TheSportsDB doesn't answer, or the key ran out | The same. The server keeps the games and says that the scores are old |
| You plan maintenance | Your own words: `sudo thor-scores-notice "Maintenance until 5 PM"`, and without words to take it away |

Finding channels, the guide and playback never depend on this server. A restart loses nothing, and the service comes back by itself after a crash or a reboot.

## Look inside

- `https://scores.example.com/status` says how old everything is and which kind of key is in use.
- `journalctl -u thor-scores -f` shows what went wrong. Keys and viewers are never logged.
- `python3 -m unittest` in this folder runs the tests.
