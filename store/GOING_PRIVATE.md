# Making this repository private

It stays public while Thor is in development. Do these steps in order. Making it private is step 7, not step 1:
until then everything keeps working as it does today.

## What stops working once it is private

| What | Where it is used |
|---|---|
| Privacy policy and support addresses | `store/APP_STORE.md`, the contact in `docs/PRIVACY.md` |
| Demo playlist and its guide for Apple's reviewer and testers | `Account.demo` in `Core/Models.swift`, `demo/make.py`, `.github/workflows/demo.yml`, `store/APP_STORE.md` |
| What's New, and the update notice in sideloaded versions | `App/NewVersionPage.swift` |
| "Report a problem" | `Core/TestLog.swift`, `.github/ISSUE_TEMPLATE/` |
| The source of the LGPL libraries | `Licenses/NOTICE.txt`, `App/LicenseRows.swift`, `.github/workflows/sources.yml` |
| Updates of the scores server | `server/thor-scores-update`, `server/README.md` |
| Thor.ipa for atvloadly and everyone else who sideloads | `.github/workflows/build.yml`, `stable.yml`, `README.md` |
| Free Macs | `.github/workflows/build.yml`, `pictures.yml` |

## The public repository

`KadenFreezie/thor-app`, public, with Issues on. It never holds Thor's own code.

| In it | Comes from |
|---|---|
| `README.md`: what Thor is, how to get help, the contact address | written once |
| `PRIVACY.md` | `docs/PRIVACY.md` |
| `.github/ISSUE_TEMPLATE/` | the same folder here |
| `scores/thor_scores.py` | `server/thor_scores.py`, from stable only |
| `libraries/`: `AetherEngine/`, `Engine/`, `engine.sh`, `vlc-lgpl.py`, `Licenses/` | the same files here |
| `demo/` and its weekly workflow | moves there completely, so it needs no key |
| Release `demo` | that workflow |
| Release `sources-...` | `sources.yml` |
| Releases `v...` with Thor.ipa and the notes | `build.yml` and `stable.yml` |

`libraries/` is not optional. ThorEngine.framework has AetherEngine built in, and the LGPL 3 lets everyone change
AetherEngine and use their own version with Thor. That takes its source and what compiles that framework.

## Steps

1. **Kaden:** create `KadenFreezie/thor-app`, public. Create a fine-grained token that can only reach `thor-app`,
   with Contents set to read and write, and add it to this repository as the Actions secret `PUBLIC_REPO_TOKEN`.
   Note when it expires: releases stop on that day.
2. **Kaden:** a contact address that isn't on kadenfreezie.com, because that domain leads to the home server.
   Cloudflare's Email Routing can forward one at vesprsecurity.com.
3. **Fill the public repository:** a workflow `public.yml` here copies the files in the table on every push to stable.
   The demo and the library sources are published there once by hand. Nothing in Thor changes yet.
4. **Point everything there, in one build:** every address in the first table, `gh release` in `build.yml` and `stable.yml` with
   `--repo KadenFreezie/thor-app` and the new secret (without `--target`: the commit doesn't exist there), and the tag
   lookup for the release notes. Keep a tag here for each version too, because stable.yml works with those.
   Add a test that no file of the app still says `KadenFreezie/Thor`.
5. **Release that build to stable while this repository is still public.** Older versions only look here, so this is how
   sideloaded ones find the new address. Point atvloadly to `thor-app` and let it install one version from there.
6. **Kaden, on the scores server:** `cd Thor && git pull && cd server && sudo ./install.sh`, then `sudo thor-scores-update`.
   This has to happen before step 7. The updater never replaces itself, and the clone can't be pulled afterwards.
7. **Get ready for paid Macs, then make it private.** Only the Apple Mac in `build.yml`, no Intel one. `retention-days: 1` on
   the uploaded Thor.ipa, and delete the old artifacts: the free plan holds 500 MB for a private repository.
8. **Check while signed out of GitHub:** both addresses for Apple, the demo playlist and its guide in Thor, What's New,
   Report a problem, the library sources, `sudo thor-scores-update`, and an update through atvloadly.

If a check fails, make this repository public again. Everything works from here as before while it gets fixed.

## Costs

A private repository on the free plan has $12 of GitHub Actions a month, and a Mac takes $0.062 a minute (December 2026).
A build today takes about 4 minutes on the Apple Mac and 7 to 12 on the Intel one.

- Both Macs: roughly $0.80 a build, so about 15 builds a month
- The Apple Mac alone: roughly $0.30 a build with the Linux jobs, so about 40 builds a month

`release` keeps a Linux machine waiting for the Mac. With one Mac it can simply come after it with `needs`.
