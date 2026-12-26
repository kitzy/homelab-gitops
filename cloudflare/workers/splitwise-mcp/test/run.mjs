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
let status = 200;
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
  seen.push({ method: req.method, path: url.pathname, query: Object.fromEntries(url.searchParams), auth: req.headers.authorization });
  if (status !== 200) return send(status, {});
  if (url.pathname === "/get_current_user") return send(200, { user: me });
  if (url.pathname === "/get_friends") return send(200, { friends: [friend] });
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
  assert.equal(init.result.serverInfo.name, "splitwise-readonly");
  const { tools } = (await parse(await post(await token(), "tools/list"))).result;
  assert.deepEqual(tools.map((t) => t.name).sort(), ["get_balances", "get_me", "list_expenses"]);
  assert.ok(tools.every((t) => t.annotations.readOnlyHint));

  assert.deepEqual(JSON.parse((await call("get_me")).content[0].text), { user_id: 1, name: "Owner" });
  const balances = (await call("get_balances")).content[0].text;
  assert.deepEqual(JSON.parse(balances), [{ friend_id: 2, name: "Friend Example", balance: friend.balance }]);
  assert.ok(!balances.includes("private@"), "email leaked");

  const page = JSON.parse((await call("list_expenses", { friend_id: 2, dated_after: "2026-12-01", limit: 2 })).content[0].text);
  assert.equal(page.next_offset, 2);
  assert.deepEqual(page.expenses.map((e) => [e.type, e.deleted]), [["expense", false], ["payment", true]]);
  assert.equal(JSON.parse((await call("list_expenses", { friend_id: 2 })).content[0].text).next_offset, null);
  assert.ok((await call("list_expenses", { friend_id: 2, dated_after: "yesterday" })).isError);

  for (const [code, words] of [[401, "API key"], [429, "rate limit"], [500, "HTTP 500"]]) {
    status = code;
    const r = await call("get_me");
    assert.ok(r.isError && r.content[0].text.includes(words) && !r.content[0].text.includes(KEY));
  }
  assert.ok(seen.every((s) => s.method === "GET" && s.auth === `Bearer ${KEY}`));
  console.log(`ok: ${seen.length} upstream requests, all GET`);
} finally {
  await mf.dispose();
  http.close();
}
