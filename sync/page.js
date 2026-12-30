// The page a phone opens from the code on the TV: sign in, create an account or set a new password.
// Everything secret is worked out here on the phone, the same way App/Sync.swift does it. What comes after # in an address
// never leaves the phone, so the server doesn't get the sync code or the key to the TV.
// No backticks and no dollar-brace in here: all of it is one string.
export default String.raw`<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Thor account</title>
<style>
* { box-sizing: border-box; }
body { margin: 0 auto; max-width: 420px; padding: 32px 24px; background: #000; color: #fff; text-align: center; font: 17px/1.4 -apple-system, "Segoe UI", sans-serif; }
.shield { display: block; width: 188px; height: 188px; margin: 16px auto 22px; animation: stamp .5s cubic-bezier(.22, 1.3, .36, 1) both; }
@keyframes stamp { from { transform: scale(1.35); opacity: 0; } }
@media (prefers-reduced-motion: reduce) { .shield { animation: none; } }
#check { display: flex; justify-content: center; gap: 8px; margin-bottom: 8px; }
#check i { width: 52px; height: 62px; border-radius: 12px; background: #e3dcc9; color: #000; font-style: normal; font-weight: 800; font-size: 30px; line-height: 62px; }
h1 { font-size: 26px; line-height: 1.15; margin: 18px 0 8px; }
p { color: #ffffffa6; margin: 0 0 18px; font-size: 15px; }
input, button { display: block; width: 100%; height: 54px; font: inherit; border: 0; border-radius: 14px; padding: 0 18px; margin-bottom: 10px; }
input { background: #ffffff14; color: #fff; text-align: center; }
button { background: #a9643c; color: #fff; font-weight: 700; margin-top: 8px; }
button.quiet { background: none; color: #9aa8b2; font-weight: 500; }
button:disabled { opacity: .5; }
:focus-visible { outline: 3px solid #e3dcc9; outline-offset: 2px; }
#trouble { color: #ff8c80; }
b.code { display: block; font: 700 19px Consolas, Menlo, monospace; margin-bottom: 14px; }
[hidden] { display: none !important; }
</style></head><body>
<img class="shield" src="SHIELD" alt="Thor's shield">
<div id="check" role="img" hidden></div>
<p id="own" hidden>Only go on if your own TV shows these.</p>
<h1 id="title">Thor</h1>
<p id="about"></p>
<form id="form">
<input id="name" placeholder="Username" aria-label="Username" autocomplete="username" autocapitalize="none" autocorrect="off" spellcheck="false">
<input id="pass" type="password" placeholder="Password" aria-label="Password" autocomplete="current-password">
<input id="again" type="password" placeholder="Password again" aria-label="Password again" autocomplete="new-password" hidden>
<button id="go">Sign in</button>
<button type="button" class="quiet" id="other">Create a Thor account</button>
</form>
<p id="trouble" role="alert"></p>
<div id="done" hidden><p id="said"></p><b class="code" id="code"></b><button type="button" id="copy">Copy the sync code</button></div>
<script>
// keys
const LETTERS = "23456789ABCDEFGHJKLMNPQRSTUVWXYZ", SHORTEST = 8;
const bytes = (text) => new TextEncoder().encode(text);
const hex = (data) => Array.from(new Uint8Array(data), (b) => b.toString(16).padStart(2, "0")).join("");
const base64 = (data) => btoa(String.fromCharCode(...new Uint8Array(data)));
const unbase64 = (text) => Uint8Array.from(atob(text), (c) => c.charCodeAt(0));
const aes = (raw) => crypto.subtle.importKey("raw", raw, "AES-GCM", false, ["encrypt", "decrypt"]);
async function hkdf(from, salt, info, count) {
  const key = await crypto.subtle.importKey("raw", from, "HKDF", false, ["deriveBits"]);
  return crypto.subtle.deriveBits({ name: "HKDF", hash: "SHA-256", salt: bytes(salt), info: bytes(info) }, key, count * 8);
}
async function seal(text, key) {
  const nonce = crypto.getRandomValues(new Uint8Array(12));
  const sealed = new Uint8Array(await crypto.subtle.encrypt({ name: "AES-GCM", iv: nonce }, key, bytes(text)));
  const whole = new Uint8Array(12 + sealed.length);
  whole.set(nonce);
  whole.set(sealed, 12);
  return base64(whole);
}
async function open(text, key) {
  const whole = unbase64(text);
  return new TextDecoder().decode(await crypto.subtle.decrypt({ name: "AES-GCM", iv: whole.slice(0, 12) }, key, whole.slice(12)));
}
/** What a sync code, or the secret in the TV's QR code, stands for. */
async function keysOf(code) {
  const make = (what, count) => hkdf(bytes(code), "Thor sync", what, count);
  return { id: hex(await make("box", 16)), token: hex(await make("token", 32)), key: await aes(await make("key", 32)) };
}
/** Two keys from a password: one that shows it is the right one, and one for the code. Slow on purpose. */
async function lockOf(name, password) {
  const word = await crypto.subtle.importKey("raw", bytes(password.normalize("NFC")), "PBKDF2", false, ["deriveBits"]);
  const from = await crypto.subtle.deriveBits({ name: "PBKDF2", hash: "SHA-256", salt: bytes("Thor account:" + name), iterations: 600000 }, word, 256);
  return { auth: hex(await hkdf(from, "", "auth", 32)), key: await aes(await hkdf(from, "", "code", 32)) };
}
function newCode() {
  const plain = Array.from(crypto.getRandomValues(new Uint8Array(20)), (b) => LETTERS[b % 32]).join("");
  return plain.match(/.{4}/g).join("-");
}
function readName(text) {
  const name = text.trim().toLowerCase();
  if (!/^[a-z0-9._-]{3,24}$/.test(name)) throw new Error("A username is 3 to 24 letters, numbers, dots or dashes.");
  return name;
}
async function ask(method, path, token, headers, body) {
  const answer = await fetch("/v1/" + path, { method, body, headers: Object.assign({ Authorization: "Bearer " + token }, headers) });
  if (answer.status === 429) throw new Error("Too many tries. Wait a minute.");
  if (answer.status >= 500) throw new Error("Thor's server can't be reached right now.");
  return answer;
}
async function setPassword(name, password, code) {
  const lock = await lockOf(name, password), keys = await keysOf(code);
  const answer = await ask("PUT", "account/" + name, keys.token, { "Thor-Box": keys.id, "Thor-Auth": lock.auth }, await seal(code, lock.key));
  if (answer.status === 409) throw new Error("That username is taken. Try another.");
  if (answer.status !== 204) throw new Error("That didn't work. Scan the code on the TV again.");
}
async function signUp(name, password) {
  const code = newCode(), keys = await keysOf(code);
  // An empty box, for the first Apple TV to fill. The spaces give it the length the server asks for.
  const made = await ask("PUT", "box/" + keys.id, keys.token, { "Thor-Version": "0" }, await seal("{}          ", keys.key));
  if (made.status !== 201) throw new Error("That didn't work. Try again.");
  try {
    await setPassword(name, password, code);
  } catch (wrong) {
    await ask("DELETE", "box/" + keys.id, keys.token);
    throw wrong;
  }
  return code;
}
async function signIn(name, password) {
  const lock = await lockOf(name, password), answer = await ask("GET", "account/" + name, lock.auth);
  if (answer.status !== 200) throw new Error("That username and password don't match.");
  return open(await answer.text(), lock.key);
}
async function toTV(secret, code, name) {
  const pair = await keysOf(secret);
  const answer = await ask("PUT", "pair/" + pair.id, pair.token, {}, await seal(JSON.stringify({ code, name }), pair.key));
  if (answer.status !== 204) throw new Error("The TV's code was used already. Scan the new one.");
}
// page
const at = (id) => document.getElementById(id);
const given = new URLSearchParams(location.hash.slice(1));
const tv = given.get("p"), mine = given.get("c");
// The code stays out of the phone's history. A page opened any other way than from its address may not allow that.
try { history.replaceState(null, "", location.pathname); } catch {}
let creating = false;
function show() {
  const twice = creating || !!mine;
  at("title").textContent = mine ? "Set your password" : creating ? "Create a Thor account" : "Sign in to Thor";
  at("about").textContent = mine ? "Choose a username and a password of 8 or more. If you have them already, type your username and the new password."
    : tv ? "Your Apple TV signs in by itself." : "One name and password for every Apple TV.";
  at("again").hidden = !twice;
  at("pass").autocomplete = twice ? "new-password" : "current-password";
  at("go").textContent = mine ? "Save" : creating ? "Create account" : "Sign in";
  at("other").hidden = !!mine;
  at("other").textContent = creating ? "I have an account" : "Create a Thor account";
  at("trouble").textContent = "";
}
/** The four characters the TV shows beside its QR code. */
function seal4(text) {
  at("check").setAttribute("aria-label", "Your TV shows " + text);
  at("check").replaceChildren(...Array.from(text, (one) => Object.assign(document.createElement("i"), { textContent: one })));
  at("check").hidden = at("own").hidden = false;
}
at("other").onclick = () => { creating = !creating; show(); };
at("form").onsubmit = async (event) => {
  event.preventDefault();
  at("trouble").textContent = "";
  at("go").disabled = true;
  try {
    const name = readName(at("name").value), password = at("pass").value;
    if (creating || mine) {
      if (password.length < SHORTEST) throw new Error("A password needs at least 8 characters.");
      if (password !== at("again").value) throw new Error("The two passwords aren't the same.");
    }
    let code = mine;
    if (mine) await setPassword(name, password, mine);
    else code = creating ? await signUp(name, password) : await signIn(name, password);
    if (tv) await toTV(tv, code, name);
    at("form").hidden = true;
    at("check").hidden = at("own").hidden = true;
    at("done").hidden = false;
    at("said").textContent = tv ? "Done. Your Apple TV signs in in a few seconds." : "Done. On your Apple TV, you can also type this sync code.";
    at("code").textContent = code;
    at("code").hidden = at("copy").hidden = !!tv;
  } catch (wrong) {
    at("trouble").textContent = wrong.message;
  }
  at("go").disabled = false;
};
at("copy").onclick = () => navigator.clipboard.writeText(at("code").textContent);
show();
if (tv) keysOf(tv).then((pair) => seal4(pair.id.slice(0, 4).toUpperCase()));
</script>
</body></html>
`;
