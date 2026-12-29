# Sync

Keeps favorites, styles, profiles and the like the same on every Apple TV with the same sync code. It runs on Cloudflare Workers with a D1 database, and the free plan is enough for thousands of devices.

Thor encrypts everything on the Apple TV with a key made from the code. The server gets a number that stands for the box, a second one that allows changing it, and the encrypted box. It never sees the code, the key or what is inside, and writes down no addresses. A box that nobody has opened for 400 days is deleted.

## Setting it up

The workflow **Sync** puts it online whenever something in this folder changes. It needs a domain on Cloudflare, and three things on GitHub, under **Settings > Secrets and variables > Actions**.

1. **Token.** In Cloudflare, open **My Profile > API Tokens > Create Token** and use the template **Edit Cloudflare Workers**. Add the permission **Account, D1, Edit**. Under **Zone Resources** pick your domain. On GitHub, add it as the secret `CLOUDFLARE_API_TOKEN`.
2. **Account ID.** It is on the right of **Workers & Pages** in Cloudflare. Add it as the secret `CLOUDFLARE_ACCOUNT_ID`.
3. **Address.** On the tab **Variables**, add `SYNC_URL` with a name that isn't in use yet, such as `https://sync.example.com`. Cloudflare makes the DNS entry by itself.

Then run **Actions > Sync > Run workflow**. The next build of Thor has sync. Without `SYNC_URL`, Thor leaves it out of Settings.

## What keeps it free

On the free plan Cloudflare stops answering when a day's limit is used up. It never sends a bill. Thor then goes on as usual and syncs later.

- Thor asks when it opens, every half hour while it is open, and three minutes apart at most after changes.
- One address gets 30 calls a minute and 3 new boxes. Everyone together gets 500 new boxes a day.
- A box holds a million letters at most, and goes away after 400 days without a visit.

## What it answers

Everything is at `/v1/box/<32 hex digits>`, with `Authorization: Bearer <64 hex digits>`.

| | Sends | Gets |
|---|---|---|
| `GET` | `Thor-Version: 7`, or nothing | The box with its version in `Thor-Version`, 204 if that is still 7, or 404 |
| `PUT` | `Thor-Version: 7`, or 0 for a new box, and the box as Base64 | The new version in `Thor-Version`, or 409 if another device was quicker |
| `DELETE` | | 204 |

Tests: `node --test --experimental-sqlite`, in this folder.
