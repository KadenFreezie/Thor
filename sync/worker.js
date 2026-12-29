// Keeps one encrypted box for each sync code. Thor encrypts it before it leaves the Apple TV, and the code itself never comes here:
// a box is known by a number made from the code, and opened to writing with a second one. Neither leads back to the code.
// Addresses aren't written down.
//
// A username and password are a second way to the same code. The Apple TV makes two keys from the password: one shows that it is
// the right one, the other locks the code. Only the first comes here, so the code stays unread.

import page from "./page.js";
import shield from "./shield.js";

const MOST = 1_000_000; // Letters. Most boxes need a few thousand, profile pictures the rest.
const NEW_A_DAY = 500; // Boxes, from everyone together, so that nobody can fill the database in an afternoon.
// Text rather than bytes: the database hands bytes over one number at a time, which takes longer than a free plan allows.
const TEXT = /^[A-Za-z0-9+/]{40,}={0,2}$/;
const ID = /^[0-9a-f]{32}$/;
const TOKEN = /^Bearer ([0-9a-f]{64})$/;
const NAME = /^[a-z0-9._-]{3,24}$/;
const AUTH = /^[0-9a-f]{64}$/;
const LOCKED = /^[A-Za-z0-9+/]{40,200}={0,2}$/; // A sync code, locked.

const answer = (status, headers = {}, body = null) => new Response(body, { status, headers: { "Cache-Control": "no-store", ...headers } });
const number = (text) => (/^\d{1,12}$/.test(text ?? "") ? Number(text) : null);

async function hash(text) {
  const sum = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return [...new Uint8Array(sum)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

/** Takes as long for a wrong one as for the right one. */
function same(a, b) {
  let differs = a.length ^ b.length;
  for (let i = 0; i < a.length; i++) differs |= a.charCodeAt(i) ^ b.charCodeAt(i % b.length);
  return differs === 0;
}

/**
 * Throws away what nobody has opened for 400 days. An account is there for as long as its box is, so it goes first. Only the rows
 * that go are looked at: the free plan counts every row the database reads.
 */
async function expire(env, day) {
  await env.DB.prepare("DELETE FROM accounts WHERE box IN (SELECT id FROM boxes WHERE seen < ?)").bind(day - 400).run();
  await env.DB.prepare("DELETE FROM boxes WHERE seen < ?").bind(day - 400).run();
}

/**
 * GET with the key from the password hands out the locked code. PUT sets the name and the password, and is for whoever
 * has the code already: that is how an account is made and how a forgotten password is replaced.
 */
async function account(request, env, name, token) {
  if (request.method === "GET") {
    // Guessing one person's password is slow from any number of places.
    if (env.GUESS && !(await env.GUESS.limit({ key: name })).success) return answer(429, { "Retry-After": "60" });
    const found = await env.DB.prepare("SELECT owner, code FROM accounts WHERE name = ?").bind(name).first();
    // A wrong password looks the same as a name that isn't there.
    if (!found || !same(await hash(token), found.owner)) return answer(404);
    return answer(200, { "Content-Type": "text/plain" }, found.code);
  }
  if (request.method !== "PUT") return answer(405, { Allow: "GET, PUT" });
  const id = request.headers.get("Thor-Box") ?? "", auth = request.headers.get("Thor-Auth") ?? "";
  if (!ID.test(id) || !AUTH.test(auth)) return answer(400);
  if (Number(request.headers.get("Content-Length") ?? 0) > 300) return answer(413);
  const code = await request.text();
  if (!LOCKED.test(code)) return answer(400);
  const box = await env.DB.prepare("SELECT owner FROM boxes WHERE id = ?").bind(id).first();
  if (!box || !same(await hash(token), box.owner)) return answer(404);
  const saved = await env.DB.prepare("INSERT INTO accounts (name, owner, box, code) VALUES (?, ?, ?, ?) ON CONFLICT (name) DO UPDATE SET owner = excluded.owner, code = excluded.code WHERE box = excluded.box")
    .bind(name, await hash(auth), id, code).run();
  if (saved.meta.changes !== 1) return answer(409);
  // One name for each box: the one before is free again.
  await env.DB.prepare("DELETE FROM accounts WHERE box = ? AND name <> ?").bind(id, name).run();
  return answer(204);
}

/** What a phone hands to the TV whose code it scanned, locked with a key from that code. It is there for ten minutes, and read once. */
async function pair(request, env, id) {
  const now = Math.floor(Date.now() / 1000);
  await env.DB.prepare("DELETE FROM pairs WHERE made < ?").bind(now - 600).run();
  if (request.method === "GET") {
    const found = await env.DB.prepare("DELETE FROM pairs WHERE id = ? RETURNING body").bind(id).first();
    return found ? answer(200, { "Content-Type": "text/plain" }, found.body) : answer(204);
  }
  if (request.method !== "PUT") return answer(405, { Allow: "GET, PUT" });
  if (Number(request.headers.get("Content-Length") ?? 0) > 300) return answer(413);
  const body = await request.text();
  if (!LOCKED.test(body)) return answer(400);
  const saved = await env.DB.prepare("INSERT INTO pairs (id, made, body) VALUES (?, ?, ?) ON CONFLICT DO NOTHING").bind(id, now, body).run();
  return answer(saved.meta.changes === 1 ? 204 : 409);
}

/** The page takes a password, so it runs only what it came with and talks only to here. */
const PAGE = {
  "Content-Type": "text/html; charset=utf-8",
  "Content-Security-Policy": "default-src 'none'; script-src 'unsafe-inline'; img-src data:; style-src 'unsafe-inline'; connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
  "Referrer-Policy": "no-referrer",
  "X-Content-Type-Options": "nosniff",
};

export default {
  async fetch(request, env, context) {
    const path = new URL(request.url).pathname.split("/").filter(Boolean);
    if (path.length === 0 && request.method === "GET") return answer(200, PAGE, page.replace("SHIELD", shield));
    const kind = path[1], id = path[2];
    if (path.length !== 3 || path[0] !== "v1" || !((kind === "box" && ID.test(id)) || (kind === "account" && NAME.test(id)) || (kind === "pair" && ID.test(id)))) return answer(404);
    const token = TOKEN.exec(request.headers.get("Authorization") ?? "")?.[1];
    if (!token) return answer(401);
    const asker = request.headers.get("CF-Connecting-IP") ?? "";
    if (env.CALLS && !(await env.CALLS.limit({ key: asker })).success) return answer(429, { "Retry-After": "60" });
    if (kind === "account") return account(request, env, id, token);
    if (kind === "pair") return pair(request, env, id);

    const day = Math.floor(Date.now() / 86_400_000);
    const box = await env.DB.prepare("SELECT owner, version, seen FROM boxes WHERE id = ?").bind(id).first();
    const owner = await hash(token);
    // A wrong key looks the same as a box that isn't there.
    if (box && !same(owner, box.owner)) return answer(404);

    switch (request.method) {
      case "GET": {
        if (!box) return answer(404);
        // Boxes nobody opens any more are thrown away some day. Once a week is enough to know.
        if (day - box.seen > 7) await env.DB.prepare("UPDATE boxes SET seen = ? WHERE id = ?").bind(day, id).run();
        if (number(request.headers.get("Thor-Version")) === box.version) return answer(204, { "Thor-Version": String(box.version) });
        const { body } = await env.DB.prepare("SELECT body FROM boxes WHERE id = ?").bind(id).first();
        return answer(200, { "Thor-Version": String(box.version), "Content-Type": "text/plain" }, body);
      }
      case "PUT": {
        // The version this one was made from. 0 is for a new box.
        const from = number(request.headers.get("Thor-Version"));
        if (from === null) return answer(400);
        if (Number(request.headers.get("Content-Length") ?? 0) > MOST) return answer(413);
        const body = await request.text();
        if (body.length > MOST) return answer(413);
        if (!TEXT.test(body)) return answer(400);
        if (!box) {
          if (from !== 0) return answer(404);
          if (env.NEW && !(await env.NEW.limit({ key: asker })).success) return answer(429, { "Retry-After": "60" });
          const room = await env.DB.prepare("INSERT INTO days (day, made) VALUES (?, 1) ON CONFLICT (day) DO UPDATE SET made = made + 1 WHERE made < ?")
            .bind(day, NEW_A_DAY).run();
          if (room.meta.changes !== 1) return answer(429, { "Retry-After": "3600" });
          const made = await env.DB.prepare("INSERT INTO boxes (id, owner, version, seen, body) VALUES (?, ?, 1, ?, ?) ON CONFLICT DO NOTHING")
            .bind(id, owner, day, body).run();
          // A good moment to clear out. Whoever waits for the answer doesn't wait for this.
          context.waitUntil(expire(env, day));
          return made.meta.changes === 1 ? answer(201, { "Thor-Version": "1" }) : answer(409);
        }
        const saved = await env.DB.prepare("UPDATE boxes SET body = ?, version = version + 1, seen = ? WHERE id = ? AND version = ?")
          .bind(body, day, id, from).run();
        return saved.meta.changes === 1 ? answer(200, { "Thor-Version": String(from + 1) }) : answer(409, { "Thor-Version": String(box.version) });
      }
      case "DELETE":
        if (box) {
          await env.DB.prepare("DELETE FROM accounts WHERE box = ?").bind(id).run();
          await env.DB.prepare("DELETE FROM boxes WHERE id = ?").bind(id).run();
        }
        return answer(204);
      default:
        return answer(405, { Allow: "GET, PUT, DELETE" });
    }
  },
};
