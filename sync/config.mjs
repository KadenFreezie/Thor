// Writes wrangler.json. Where it runs and which database it uses isn't written down in this repository.
// node config.mjs https://sync.example.com <database id>
import { writeFileSync } from "node:fs";

const [address, database] = process.argv.slice(2);
const { host, protocol, pathname } = new URL(address);
if (protocol !== "https:" || pathname !== "/") throw new Error("SYNC_URL has to look like https://sync.example.com");
if (!/^[0-9a-f-]{36}$/.test(database ?? "")) throw new Error("No database");

writeFileSync(new URL("./wrangler.json", import.meta.url), JSON.stringify({
  name: "thor-sync",
  main: "worker.js",
  compatibility_date: "2026-10-01",
  // Only at its own address.
  workers_dev: false,
  preview_urls: false,
  routes: [{ pattern: host, custom_domain: true }],
  d1_databases: [{ binding: "DB", database_name: "thor-sync", database_id: database }],
  // For each address that asks: calls in a minute, and new boxes in a minute. For each username: tries at its password in a minute.
  ratelimits: [
    { name: "CALLS", namespace_id: "7301", simple: { limit: 30, period: 60 } },
    { name: "NEW", namespace_id: "7302", simple: { limit: 3, period: 60 } },
    { name: "GUESS", namespace_id: "7303", simple: { limit: 10, period: 60 } },
  ],
  observability: { enabled: false },
}, null, 2));
