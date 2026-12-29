import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { DatabaseSync } from "node:sqlite";
import worker from "./worker.js";

/** The database as Cloudflare offers it, on top of the same SQLite. */
function world(limits = {}) {
  const db = new DatabaseSync(":memory:");
  db.exec(readFileSync(new URL("./schema.sql", import.meta.url), "utf8"));
  const prepare = (sql) => {
    let values = [];
    return {
      bind(...given) { values = given; return this; },
      async first() { return db.prepare(sql).get(...values) ?? null; },
      async run() { return { meta: { changes: Number(db.prepare(sql).run(...values).changes) } }; },
    };
  };
  return { DB: { prepare }, db, ...limits };
}

const id = "ab".repeat(16), key = "cd".repeat(32), body = "QUJD".repeat(20);
const call = (env, method, { headers = {}, at = id, token = key, data } = {}) =>
  worker.fetch(new Request(`https://sync.example/v1/box/${at}`, { method, body: data, headers: { ...(token ? { Authorization: `Bearer ${token}` } : {}), ...headers } }), env, { waitUntil: (work) => work });

test("a box is made, read, changed and deleted", async () => {
  const env = world();
  assert.equal((await call(env, "GET")).status, 404);
  assert.equal((await call(env, "PUT", { data: body, headers: { "Thor-Version": "0" } })).status, 201);
  const read = await call(env, "GET");
  assert.equal(read.status, 200);
  assert.equal(read.headers.get("Thor-Version"), "1");
  assert.equal(await read.text(), body);
  assert.equal((await call(env, "GET", { headers: { "Thor-Version": "1" } })).status, 204);
  const next = await call(env, "PUT", { data: body, headers: { "Thor-Version": "1" } });
  assert.equal(next.status, 200);
  assert.equal(next.headers.get("Thor-Version"), "2");
  assert.equal((await call(env, "DELETE")).status, 204);
  assert.equal((await call(env, "GET")).status, 404);
  assert.equal((await call(env, "PUT", { data: body, headers: { "Thor-Version": "2" } })).status, 404);
});

test("whoever is late has to look again", async () => {
  const env = world();
  await call(env, "PUT", { data: body, headers: { "Thor-Version": "0" } });
  assert.equal((await call(env, "PUT", { data: body, headers: { "Thor-Version": "1" } })).status, 200);
  const late = await call(env, "PUT", { data: body, headers: { "Thor-Version": "1" } });
  assert.equal(late.status, 409);
  assert.equal(late.headers.get("Thor-Version"), "2");
  assert.equal((await call(env, "PUT", { data: body, headers: { "Thor-Version": "0" } })).status, 409);
});

test("another key finds nothing and changes nothing", async () => {
  const env = world(), other = "ef".repeat(32);
  await call(env, "PUT", { data: body, headers: { "Thor-Version": "0" } });
  assert.equal((await call(env, "GET", { token: other })).status, 404);
  assert.equal((await call(env, "PUT", { token: other, data: body, headers: { "Thor-Version": "1" } })).status, 404);
  assert.equal((await call(env, "DELETE", { token: other })).status, 404);
  assert.equal((await call(env, "GET", { token: null })).status, 401);
  assert.equal((await call(env, "GET")).status, 200);
  assert.ok(!JSON.stringify(env.db.prepare("SELECT owner FROM boxes").all()).includes(key));
});

test("odd requests are turned away", async () => {
  const env = world();
  assert.equal((await call(env, "GET", { at: "short" })).status, 404);
  assert.equal((await call(env, "PUT", { data: body })).status, 400);
  assert.equal((await call(env, "PUT", { data: "<html>", headers: { "Thor-Version": "0" } })).status, 400);
  assert.equal((await call(env, "PUT", { data: "A".repeat(1_000_001), headers: { "Thor-Version": "0" } })).status, 413);
  assert.equal((await call(env, "POST", { data: body })).status, 405);
  const busy = world({ NEW: { limit: async () => ({ success: false }) } });
  assert.equal((await call(busy, "PUT", { data: body, headers: { "Thor-Version": "0" } })).status, 429);
});

test("only so many new boxes in a day", async () => {
  const env = world(), today = Math.floor(Date.now() / 86_400_000);
  const make = (at) => call(env, "PUT", { at, data: body, headers: { "Thor-Version": "0" } });
  assert.equal((await make(id)).status, 201);
  env.db.prepare("UPDATE days SET made = 500 WHERE day = ?").run(today);
  assert.equal((await make("12".repeat(16))).status, 429);
  assert.equal((await call(env, "PUT", { data: body, headers: { "Thor-Version": "1" } })).status, 200);
  env.db.prepare("UPDATE days SET day = ?").run(today - 1);
  assert.equal((await make("12".repeat(16))).status, 201);
});

test("boxes nobody opens are thrown away", async () => {
  const env = world(), today = Math.floor(Date.now() / 86_400_000), other = "12".repeat(16), another = "34".repeat(16);
  const make = (at) => call(env, "PUT", { at, data: body, headers: { "Thor-Version": "0" } });
  await make(id);
  env.db.prepare("UPDATE boxes SET seen = ?").run(today - 30);
  await make(other);
  assert.equal((await call(env, "GET")).status, 200);
  assert.equal(env.db.prepare("SELECT seen FROM boxes WHERE id = ?").get(id).seen, today);
  env.db.prepare("UPDATE boxes SET seen = ? WHERE id = ?").run(today - 401, id);
  env.db.prepare("INSERT INTO accounts (name, owner, box, code) VALUES ('old', '', ?, ''), ('kept', '', ?, '')").run(id, other);
  await make(another);
  await new Promise((done) => setTimeout(done, 10));
  assert.deepEqual(env.db.prepare("SELECT name FROM accounts").all().map((one) => one.name), ["kept"]);
  assert.equal((await call(env, "GET")).status, 404);
  assert.equal((await call(env, "GET", { at: other })).status, 200);
});

test("a username and password lead to the code", async () => {
  const env = world(), auth = "12".repeat(32), locked = "QUJD".repeat(15);
  const account = (method, name, token, headers = {}, data) =>
    worker.fetch(new Request(`https://sync.example/v1/account/${name}`, { method, body: data, headers: { Authorization: `Bearer ${token}`, ...headers } }), env, { waitUntil: (work) => work });
  const set = (name, pass, at = id, token = key) => account("PUT", name, token, { "Thor-Box": at, "Thor-Auth": pass }, locked);

  assert.equal((await set("kaden", auth)).status, 404); // No box yet.
  await call(env, "PUT", { data: body, headers: { "Thor-Version": "0" } });
  assert.equal((await set("kaden", auth, id, "ef".repeat(32))).status, 404); // Not their box.
  assert.equal((await set("kaden", auth)).status, 204);
  const found = await account("GET", "kaden", auth);
  assert.equal(found.status, 200);
  assert.equal(await found.text(), locked);
  assert.equal((await account("GET", "kaden", key)).status, 404);
  assert.equal((await account("GET", "nobody", auth)).status, 404);
  assert.ok(!JSON.stringify(env.db.prepare("SELECT owner FROM accounts").all()).includes(auth));

  // Somebody else can't take the name.
  const other = "34".repeat(16);
  await call(env, "PUT", { at: other, data: body, headers: { "Thor-Version": "0" } });
  assert.equal((await set("kaden", auth, other)).status, 409);

  // A new password, then a new name.
  const next = "56".repeat(32);
  assert.equal((await set("kaden", next)).status, 204);
  assert.equal((await account("GET", "kaden", auth)).status, 404);
  assert.equal((await account("GET", "kaden", next)).status, 200);
  assert.equal((await set("kaden.w", next)).status, 204);
  assert.equal((await account("GET", "kaden", next)).status, 404);

  // Gone with the box.
  assert.equal((await call(env, "DELETE")).status, 204);
  assert.equal(env.db.prepare("SELECT COUNT(*) AS n FROM accounts").get().n, 0);
});

test("the page signs up, signs in and hands the code to the TV", async () => {
  const env = world();
  const served = await worker.fetch(new Request("https://sync.example/"), env, {});
  assert.equal(served.status, 200);
  const script = (await served.text()).split("<script>")[1].split("</script>")[0];
  new Function(script); // All of it reads.
  const talk = (path, options) => worker.fetch(new Request("https://sync.example" + path, options), env, { waitUntil: (work) => work });
  const phone = new Function("fetch", script.split("// page")[0] + "return { signUp, signIn, setPassword, toTV, keysOf, open, readName };")(talk);

  const code = await phone.signUp("kaden", "a long password");
  assert.match(code, /^([2-9A-HJ-NP-Z]{4}-){4}[2-9A-HJ-NP-Z]{4}$/);
  assert.equal(await phone.signIn("kaden", "a long password"), code);
  await assert.rejects(phone.signIn("kaden", "a wrong one"), /don't match/);
  await assert.rejects(phone.signUp("kaden", "another password"), /taken/);
  assert.equal(env.db.prepare("SELECT COUNT(*) AS n FROM boxes").get().n, 1); // No box left behind.

  await phone.setPassword("kaden", "a newer password", code);
  assert.equal(await phone.signIn("kaden", "a newer password"), code);

  const secret = "K7RM-2QXP-9DHT-WB4N-6EGS", pair = await phone.keysOf(secret);
  const fetchPair = () => talk("/v1/pair/" + pair.id, { headers: { Authorization: "Bearer " + pair.token } });
  assert.equal((await fetchPair()).status, 204);
  await phone.toTV(secret, code, "kaden");
  await assert.rejects(phone.toTV(secret, code, "kaden"), /used already/);
  const got = await fetchPair();
  assert.deepEqual(JSON.parse(await phone.open(await got.text(), pair.key)), { code, name: "kaden" });
  assert.equal((await fetchPair()).status, 204);
});
