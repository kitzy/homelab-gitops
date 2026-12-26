// Runs the built Worker in workerd against a fake Splitwise and a fake Access
// issuer. No real credentials or network services are used.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createServer } from "node:http";
import { exportJWK, generateKeyPair, SignJWT } from "jose";
import { Miniflare } from "miniflare";

const AUD = "test-aud", EMAIL = "owner@example.com", KEY = "test-key";
const { publicKey, privateKey } = await generateKeyPair("RS256");
const other = await generateKeyPair("RS256");
const jwk = { ...(await exportJWK(publicKey)), kid: "k1", alg: "RS256", use: "sig" };

const seen = [];
let status = 200, posted = [], history = [], refuse = false;
const me = { id: 1, first_name: "Owner", last_name: null };
const friend = { id: 2, first_name: "Friend", last_name: "Example", email: "private@example.com", balance: [{ currency_code: "USD", amount: "12.50" }] };
const expense = (id, extra) => ({
  id, date: "2026-12-01T00:00:00Z", created_at: "", updated_at: "2026-12-02T00:00:00Z", deleted_at: null,
  description: "Rent", details: null, payment: false, cost: "1500.0", currency_code: "USD", group_id: null, category: { name: "Rent" },
  users: [{ user_id: 1, user: me, paid_share: "1500.0", owed_share: "0.0", net_balance: "1500.0" },
          { user_id: 2, user: friend, paid_share: "0.0", owed_share: "1500.0", net_balance: "-1500.0" }], ...extra });

const http = createServer((req, res) => {
  const url = new URL(req.url, "http://x");
  const send = (code, body) => { res.writeHead(code, { "content-type": "application/json" }); res.end(JSON.stringify(body)); };
  if (url.pathname === "/cdn-cgi/access/certs") return send(200, { keys: [jwk] });
  if (req.method === "POST") {
    let body = "";
    req.on("data", (d) => (body += d)).on("end", () => {
      const b = JSON.parse(body);
      posted.push({ path: url.pathname, body: b, auth: req.headers.authorization });
      if (refuse) return send(200, { expenses: [], errors: { base: ["No"] } });
      send(200, { expenses: [expense(99, { cost: b.cost, date: b.date, payment: b.payment, details: b.details })], errors: {} });
    });
    return;
  }
  seen.push({ method: req.method, path: url.pathname, query: Object.fromEntries(url.searchParams), auth: req.headers.authorization });
  if (status !== 200) return send(status, {});
  if (url.pathname === "/get_current_user") return send(200, { user: me });
  if (url.pathname === "/get_friends") return send(200, { friends: [friend] });
  if (url.pathname === "/get_expenses" && url.searchParams.get("dated_before")) return send(200, { expenses: history });
  if (url.pathname === "/get_expenses") return send(200, { expenses: [expense(10), expense(11, { payment: true, deleted_at: "2026-12-03T00:00:00Z" })] });
  send(404, {});
});
await new Promise((r) => http.listen(0, "127.0.0.1", r));
const base = `http://127.0.0.1:${http.address().port}`;

const source = readFileSync("dist/index.js", "utf8");
const make = (vars) => new Miniflare({ workers: [{ config: {
  name: "splitwise-mcp", compatibilityDate: "2026-12-01", compatibilityFlags: ["nodejs_compat"],
  manifest: { mainModule: "index.js", modulesRoot: process.cwd(), modules: { "index.js": { type: "esm", contents: source } } },
  env: Object.fromEntries(Object.entries({
    TEAM_DOMAIN: base, POLICY_AUD: AUD, ALLOWED_EMAIL: EMAIL, SPLITWISE_API_KEY: KEY, SPLITWISE_API_BASE: base, ...vars,
  }).map(([k, value]) => [k, { type: "text", value }])),
} }] });
const mf = make({});
const token = (o = {}) => new SignJWT({ email: o.email ?? EMAIL }).setProtectedHeader({ alg: "RS256", kid: "k1" })
  .setIssuer(o.iss ?? base).setAudience(o.aud ?? AUD).setIssuedAt().setExpirationTime(o.exp ?? "5m").sign(o.key ?? privateKey);
let id = 0;
const post = (jwt, method, params = {}, w = mf) => w.dispatchFetch("https://mcp.test/mcp", {
  method: "POST",
  headers: { "content-type": "application/json", accept: "application/json, text/event-stream", ...(jwt ? { "Cf-Access-Jwt-Assertion": jwt } : {}) },
  body: JSON.stringify({ jsonrpc: "2.0", id: ++id, method, params }),
});
const parse = async (res) => {
  const text = await res.text();
  assert.equal(res.status, 200, text);
  const data = text.split("\n").find((l) => l.startsWith("data: {"));
  return JSON.parse(data ? data.slice(6) : text);
};
const call = async (name, args = {}) => {
  const r = await parse(await post(await token(), "tools/call", { name, arguments: args }));
  return r.result ?? { isError: true, content: [{ text: r.error.message }] };
};

try {
  // Closed to everyone except the one allowed person.
  const refused = {
    "no token": null, "wrong email": await token({ email: "x@example.com" }), "wrong audience": await token({ aud: "x" }),
    "wrong issuer": await token({ iss: "https://x" }), "wrong key": await token({ key: other.privateKey }),
    expired: await token({ exp: "-5m" }), garbage: "a.b.c",
  };
  for (const [why, jwt] of Object.entries(refused)) assert.equal((await post(jwt, "tools/list")).status, 403, why);
  for (const missing of ["POLICY_AUD", "ALLOWED_EMAIL", "TEAM_DOMAIN"]) {
    const w = make({ [missing]: "" });
    assert.equal((await post(await token(), "tools/list", {}, w)).status, 403, `unset ${missing}`);
    await w.dispose();
  }
  assert.equal(seen.length, 0, "a refused request reached Splitwise");

  const init = await parse(await post(await token(), "initialize", { protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "t", version: "1" } }));
  assert.equal(init.result.serverInfo.name, "splitwise");
  const { tools } = (await parse(await post(await token(), "tools/list"))).result;
  assert.deepEqual(tools.map((t) => t.name).sort(), ["get_balances", "get_me", "list_expenses", "record_payment"]);
  assert.ok(tools.every((t) => t.annotations.readOnlyHint === (t.name !== "record_payment")));

  assert.deepEqual(JSON.parse((await call("get_me")).content[0].text), { user_id: 1, name: "Owner" });
  const balances = (await call("get_balances")).content[0].text;
  assert.deepEqual(JSON.parse(balances), [{ friend_id: 2, name: "Friend Example", balance: friend.balance }]);
  assert.ok(!balances.includes("private@"), "email leaked");

  const page = JSON.parse((await call("list_expenses", { friend_id: 2, dated_after: "2026-12-01", limit: 2 })).content[0].text);
  assert.equal(page.next_offset, 2);
  assert.deepEqual(page.expenses.map((e) => [e.type, e.deleted]), [["expense", false], ["payment", true]]);
  assert.equal(JSON.parse((await call("list_expenses", { friend_id: 2 })).content[0].text).next_offset, null);
  assert.ok((await call("list_expenses", { friend_id: 2, dated_after: "yesterday" })).isError);

  // Recording a payment.
  const pay = { friend_id: 2, amount: "10.00", date: "2026-12-16", reference: "deposit-1" };
  const paid = (id, extra) => expense(id, { payment: true, cost: "10.0", users: [{ user_id: 2, user: friend, paid_share: "10.0", owed_share: "0.0" }, { user_id: 1, user: me, paid_share: "0.0", owed_share: "10.0" }], ...extra });
  const blocked = async (why, args, words) => {
    const r = await call("record_payment", { ...pay, ...args });
    assert.ok(r.isError && r.content[0].text.includes(words), `${why}: ${JSON.stringify(r)}`);
    assert.equal(posted.length, 0, `${why} was sent to Splitwise`);
  };
  await blocked("above the balance", { amount: "12.51" }, "more than the 12.50");
  await blocked("unknown friend", { friend_id: 3 }, "no friend");
  await blocked("zero", { amount: "0.00" }, "more than zero");
  await blocked("negative", { amount: "-5.00" }, "");
  await blocked("future date", { date: "2999-01-01" }, "future");
  await blocked("impossible date", { date: "2026-02-30" }, "doesn't exist");
  history = [paid(20)];
  await blocked("same amount nearby", {}, "same amount");
  history = [paid(21, { cost: "7.0", details: "Recorded by Claude [ref deposit-1]" })];
  await blocked("same deposit", { allow_same_amount: true }, "already has this reference");
  history = [paid(22, { details: "[ref deposit-1]", deleted_at: "2026-12-17T00:00:00Z" })];
  await blocked("deleted by someone", {}, "someone deleted it");
  history = Array.from({ length: 100 }, (_, i) => expense(100 + i));
  await blocked("too much to check", {}, "too many entries");

  // An expense or a deleted payment for the same amount is no duplicate.
  history = [expense(23, { cost: "10.0" }), paid(24, { deleted_at: "2026-12-17T00:00:00Z" })];
  const done = JSON.parse((await call("record_payment", pay)).content[0].text);
  assert.deepEqual([done.recorded, done.id, done.amount, done.saved_as_payment], [true, 99, "10.00", true]);
  history = [paid(25)];
  assert.ok(!(await call("record_payment", { ...pay, reference: "deposit-2", allow_same_amount: true })).isError);
  refuse = true; history = [];
  assert.match((await call("record_payment", pay)).content[0].text, /didn't accept/);
  assert.deepEqual(posted[0], { path: "/create_expense", auth: `Bearer ${KEY}`, body: {
    payment: true, cost: "10.00", currency_code: "USD", description: "Payment", group_id: 0, details: "Recorded by Claude [ref deposit-1]", date: "2026-12-16T12:00:00Z",
    users__0__user_id: 2, users__0__paid_share: "10.00", users__0__owed_share: "0.00", users__1__user_id: 1, users__1__paid_share: "0.00", users__1__owed_share: "10.00" } });
  assert.equal(posted.length, 3);
  assert.equal((await post(null, "tools/call", { name: "record_payment", arguments: pay })).status, 403);
  assert.equal(posted.length, 3, "a refused request reached Splitwise");

  for (const [code, words] of [[401, "API key"], [429, "rate limit"], [500, "HTTP 500"]]) {
    status = code;
    const r = await call("get_me");
    assert.ok(r.isError && r.content[0].text.includes(words) && !r.content[0].text.includes(KEY));
  }
  assert.ok(seen.every((s) => s.method === "GET" && s.auth === `Bearer ${KEY}`));
  console.log(`ok: ${seen.length} reads, ${posted.length} payments`);
} finally {
  await mf.dispose();
  http.close();
}
