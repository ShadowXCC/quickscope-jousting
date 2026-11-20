// The admin page (M25). No framework and no library: the page is small, and everything it shows
// (persona names above all) can come from players, so every value goes in as text, never as HTML.
//
// Sign-in: on Azure, Microsoft Entra ID with the authorization-code flow and PKCE, which a browser
// page can do on its own against an app registration of the "single-page application" type. The
// access token is for the admin app's "admin.api" scope, and carries the Admin role if the signed-in
// account holds it. On Compose, a dev admin key instead (local only, refused anywhere else).
"use strict";

const $ = (id) => document.getElementById(id);
const store = {
  get: (k) => { try { return sessionStorage.getItem(k); } catch { return null; } },
  set: (k, v) => { try { sessionStorage.setItem(k, v); } catch { /* private mode: sign in each time */ } },
  del: (k) => { try { sessionStorage.removeItem(k); } catch { /* nothing kept */ } },
};
let config = null;
let token = null;

/** h("td", {class: "x"}, "text", child) - an element, its children as text or nodes. */
function h(tag, attrs, ...kids) {
  const el = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs || {})) {
    if (v === undefined || v === null || v === false) continue;
    if (k.startsWith("on")) el.addEventListener(k.slice(2), v);
    else el.setAttribute(k, v === true ? "" : String(v));
  }
  for (const kid of kids.flat()) {
    if (kid === undefined || kid === null) continue;
    el.append(kid instanceof Node ? kid : document.createTextNode(String(kid)));
  }
  return el;
}

function flash(text, bad = false) {
  const f = $("flash");
  f.textContent = text;
  f.className = bad ? "bad" : "";
  if (!bad) setTimeout(() => { if (f.textContent === text) f.textContent = ""; }, 4000);
}

const when = (t) => (t ? String(t).slice(0, 19).replace("T", " ") : "");

async function api(method, path, body) {
  const res = await fetch(path, {
    method,
    headers: { "content-type": "application/json", authorization: `Bearer ${token}` },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  if (res.status === 401) {
    store.del("qsj-admin-token");
    showSignIn("Your sign-in ran out. Sign in again.");
    throw new Error("signed out");
  }
  const text = await res.text();
  const data = text ? JSON.parse(text) : null;
  if (!res.ok) {
    const msg = (data && data.message) || `HTTP ${res.status}`;
    flash(msg, true);
    throw new Error(msg);
  }
  return data;
}

/** A table from rows: cols are [heading, row => cell (text or node)]. */
function table(el, rows, cols) {
  el.replaceChildren(
    h("thead", {}, h("tr", {}, cols.map(([name]) => h("th", {}, name)))),
    h("tbody", {}, rows.length
      ? rows.map((r) => h("tr", {}, cols.map(([, f, cls]) => h("td", { class: cls ? cls(r) : null }, f(r)))))
      : h("tr", {}, h("td", { colspan: cols.length, class: "muted" }, "(none)"))),
  );
}

// ── Sign-in ──

const b64url = (bytes) => btoa(String.fromCharCode(...new Uint8Array(bytes))).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
const random = (n) => b64url(crypto.getRandomValues(new Uint8Array(n)));
const authority = () => `https://login.microsoftonline.com/${config.tenant_id}/oauth2/v2.0`;
const redirectUri = () => `${location.origin}/admin/`;

async function entraSignIn() {
  const verifier = random(48);
  const state = random(16);
  store.set("qsj-pkce", JSON.stringify({ verifier, state }));
  const challenge = b64url(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(verifier)));
  const q = new URLSearchParams({
    client_id: config.client_id, response_type: "code", redirect_uri: redirectUri(), response_mode: "query",
    scope: config.scope, state, code_challenge: challenge, code_challenge_method: "S256", prompt: "select_account",
  });
  location.assign(`${authority()}/authorize?${q}`);
}

/** Back from Entra with ?code=: trade it for a token, then clean the address bar. */
async function entraReturn(params) {
  const saved = JSON.parse(store.get("qsj-pkce") || "{}");
  store.del("qsj-pkce");
  history.replaceState(null, "", location.pathname);
  if (params.get("error")) throw new Error(params.get("error_description") || params.get("error"));
  if (!saved.state || saved.state !== params.get("state")) throw new Error("Sign-in state did not match. Try again.");
  const res = await fetch(`${authority()}/token`, {
    method: "POST",
    headers: { "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      client_id: config.client_id, grant_type: "authorization_code", code: params.get("code"),
      redirect_uri: redirectUri(), code_verifier: saved.verifier, scope: config.scope,
    }),
  });
  const data = await res.json();
  if (!res.ok) throw new Error(data.error_description || data.error || "Token request failed.");
  return data.access_token;
}

function showSignIn(note) {
  $("main").hidden = true;
  $("tabs").hidden = true;
  $("signin").hidden = false;
  $("who").textContent = "";
  $("signin-note").textContent = note || "";
  $("dev-form").hidden = !config.dev_login;
  $("entra-btn").hidden = !config.tenant_id;
  if (!config.dev_login && !config.tenant_id) $("signin-note").textContent = "No admin sign-in is set up for this service.";
}

async function start() {
  config = await (await fetch("/admin/config.json")).json();
  $("env").textContent = config.environment;
  const params = new URLSearchParams(location.search);
  try {
    if (params.has("code") || params.has("error")) {
      token = await entraReturn(params);
      store.set("qsj-admin-token", token);
    } else {
      token = store.get("qsj-admin-token");
    }
  } catch (e) {
    showSignIn(e.message);
    return;
  }
  if (!token) {
    showSignIn("");
    return;
  }
  let me;
  try {
    me = await api("GET", "/v1/admin/whoami");
  } catch {
    return;
  }
  $("who").replaceChildren(h("span", {}, me.name, " "), h("button", { onclick: signOut }, "Sign out"));
  $("signin").hidden = true;
  $("tabs").hidden = false;
  $("main").hidden = false;
  show("servers");
}

function signOut() {
  store.del("qsj-admin-token");
  token = null;
  showSignIn("Signed out.");
}

$("dev-form").addEventListener("submit", async (e) => {
  e.preventDefault();
  const res = await fetch("/v1/admin/dev-token", {
    method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ key: $("dev-key").value }),
  });
  if (!res.ok) {
    $("signin-note").textContent = "Wrong key.";
    return;
  }
  store.set("qsj-admin-token", (await res.json()).token);
  start();
});
$("entra-btn").addEventListener("click", entraSignIn);

// ── Tabs ──

const loaders = {};
function show(tab) {
  for (const b of document.querySelectorAll("#tabs button")) b.classList.toggle("on", b.dataset.tab === tab);
  for (const s of document.querySelectorAll("[data-pane]")) s.hidden = s.dataset.pane !== tab;
  loaders[tab]?.();
}
for (const b of document.querySelectorAll("#tabs button")) b.addEventListener("click", () => show(b.dataset.tab));

// ── Servers ──

const stateCls = (r) => `state-${r.state}`;
loaders.servers = async () => {
  const r = await api("GET", "/v1/admin/servers");
  $("provisioner").textContent = r.provisioner;
  table($("servers-table"), r.matches, [
    ["Match", (m) => h("a", { onclick: () => openMatch(m.summary.match) }, m.summary.match)],
    ["Mode", (m) => `${m.summary.mode} ${m.summary.team}v${m.summary.team}`],
    ["State", (m) => m.summary.state, (m) => stateCls(m.summary)],
    ["Server", (m) => (m.server ? m.server.state : "-")],
    ["Address", (m) => m.summary.address || ""],
    ["Created", (m) => when(m.summary.created_at)],
    ["By", (m) => m.summary.created_by],
    ["Result", (m) => [m.summary.reason, m.summary.cause].filter(Boolean).join(": ")],
    ["", (m) => (["provisioning", "ready"].includes(m.summary.state)
      ? h("button", { class: "danger", onclick: () => stop(m.summary.match) }, "Stop") : "")],
  ]);
  $("orphans").replaceChildren(r.orphans.length
    ? h("p", { class: "muted" }, `Running with no match on record (a sweep removes them): ${r.orphans.map((o) => o.name).join(", ")}`) : "");
  const caps = await api("GET", "/v1/admin/caps");
  $("caps-max").value = caps.max_servers;
  $("caps-life").value = Math.round(caps.joust_lifetime_sec / 60);
};

async function stop(match) {
  if (!confirm(`Stop ${match}? Its match is void.`)) return;
  await api("DELETE", `/v1/admin/servers/${match}`);
  flash(`Stopped ${match}.`);
  loaders.servers();
}

$("refresh-servers").addEventListener("click", () => loaders.servers());
$("sweep").addEventListener("click", async () => {
  const r = await api("POST", "/v1/admin/sweep");
  flash(`Swept: ${r.voided.length} voided, ${r.removed.length} removed.`);
  loaders.servers();
});

function accountFields() {
  const n = Number($("start-team").value) * 2;
  const box = $("start-accounts");
  const old = [...box.querySelectorAll("input")].map((i) => i.value);
  box.replaceChildren(...Array.from({ length: n }, (_, i) => h("label", {},
    `SteamID, side ${i < n / 2 ? "A" : "B"}`,
    h("input", { pattern: "7656119[0-9]{10}", required: true, value: old[i] || "", class: "acct" }))));
}
$("start-team").addEventListener("change", accountFields);
accountFields();

$("start-form").addEventListener("submit", async (e) => {
  e.preventDefault();
  const r = await api("POST", "/v1/admin/servers", {
    accounts: [...document.querySelectorAll("#start-accounts input")].map((i) => i.value.trim()),
    team: Number($("start-team").value), mode: $("start-mode").value, wins: Number($("start-wins").value),
  });
  $("start-out").replaceChildren(
    h("p", {}, `${r.match} is starting. Tickets (two minutes to sit down; fresh ones from the match's page):`),
    ...Object.entries(r.tickets).map(([who, t]) => h("div", { class: "ticket" }, h("span", {}, who), h("code", {}, t),
      h("button", { type: "button", onclick: () => navigator.clipboard?.writeText(t).then(() => flash("Copied.")) }, "Copy"))),
  );
  loaders.servers();
});

$("caps-form").addEventListener("submit", async (e) => {
  e.preventDefault();
  await api("PUT", "/v1/admin/caps", { max_servers: Number($("caps-max").value), joust_lifetime_sec: Number($("caps-life").value) * 60 });
  flash("Caps saved.");
});

// ── Players and matches ──

async function searchPlayers(q) {
  const rows = await api("GET", `/v1/admin/players?q=${encodeURIComponent(q)}`);
  table($("players-table"), rows, [
    ["SteamID", (p) => h("a", { onclick: () => openPlayer(p.steam_id) }, p.steam_id)],
    ["Name", (p) => p.persona],
    ["Last seen", (p) => when(p.last_seen)],
    ["Build", (p) => p.last_build],
    ["Banned", (p) => (p.banned ? "yes" : "")],
  ]);
}
loaders.players = () => searchPlayers($("player-q").value.trim());
$("player-search").addEventListener("submit", (e) => { e.preventDefault(); loaders.players(); });

const outcomeCls = (p) => `outcome-${p.outcome}`;
async function openPlayer(id) {
  const p = await api("GET", `/v1/admin/players/${id}`);
  const matches = h("table");
  table(matches, p.matches, [
    ["Match", (m) => h("a", { onclick: () => openMatch(m.match) }, m.match)],
    ["Mode", (m) => m.mode], ["Origin", (m) => m.origin], ["Side", (m) => `${m.side} ${m.seat}`],
    ["Outcome", (m) => m.outcome, outcomeCls], ["Score", (m) => (m.score_a ?? "") + (m.score_b !== null ? `-${m.score_b}` : "")],
    ["Knight", (m) => m.knight || ""], ["When", (m) => when(m.created_at)],
  ]);
  const rating = p.ranked
    ? h("p", { class: "muted" }, `Ranked: ${p.ranked.standing} · mu ${p.ranked.mu}, sigma ${p.ranked.sigma} · ${p.ranked.wins} W ${p.ranked.losses} L over ${p.ranked.games}`)
    : h("p", { class: "muted" }, "Ranked: never played");
  const bans = h("table");
  table(bans, p.bans, [["Reason", (b) => b.reason], ["By", (b) => b.by], ["At", (b) => when(b.at)], ["Lifted", (b) => (b.lifted_at ? `${when(b.lifted_at)} by ${b.lifted_by}` : "")]]);
  $("detail").replaceChildren(h("div", { class: "card" },
    h("h3", {}, `${p.persona || "(no name)"} · ${p.steam_id}`),
    h("p", { class: "muted" }, `First seen ${when(p.first_seen)}, last ${when(p.last_seen)} on ${p.last_build || "?"}`),
    rating,
    h("h3", {}, "Matches"), h("div", { class: "scroll" }, matches),
    h("h3", {}, "Bans"), h("div", { class: "scroll" }, bans)));
}

async function openMatch(id) {
  if ($("tabs").querySelector(".on").dataset.tab !== "players") show("players");
  const m = await api("GET", `/v1/admin/matches/${id}`);
  const s = m.summary;
  const players = h("table");
  table(players, m.players, [
    ["SteamID", (p) => h("a", { onclick: () => openPlayer(p.steam_id) }, p.steam_id)], ["Name", (p) => p.persona],
    ["Side", (p) => `${p.side} ${p.seat}`], ["Outcome", (p) => p.outcome, outcomeCls], ["Knight", (p) => p.knight || ""],
  ]);
  $("detail").replaceChildren(h("div", { class: "card" },
    h("h3", {}, `${s.match} · ${s.mode} ${s.team}v${s.team} · `, h("span", { class: stateCls(s) }, s.state)),
    h("p", { class: "muted" }, [
      `Build ${s.build}. Created ${when(s.created_at)} by ${s.created_by}`, s.ready_at ? `, ready ${when(s.ready_at)}` : "",
      s.ended_at ? `, ended ${when(s.ended_at)}` : "", s.address ? `. Server ${s.address}` : "", ".",
    ].join("")),
    s.reason ? h("p", {}, `${s.reason}${s.cause ? `: ${s.cause}` : ""}. ${s.winner ? `Lane ${s.winner} won ${s.score_a}-${s.score_b}` : ""}${s.seconds ? ` in ${s.seconds} s` : ""}. ${s.world || ""}`) : "",
    h("div", { class: "scroll" }, players),
    ...m.notes.map((n) => [h("h3", {}, `${n.kind} · ${when(n.received_at)}`), h("pre", {}, JSON.stringify(JSON.parse(n.body), null, 2))]),
  ));
}

$("recent-matches").addEventListener("click", async () => {
  const rows = await api("GET", "/v1/admin/matches?limit=50");
  const t = h("table");
  table(t, rows, [
    ["Match", (m) => h("a", { onclick: () => openMatch(m.match) }, m.match)], ["Mode", (m) => m.mode], ["Origin", (m) => m.origin],
    ["State", (m) => m.state, stateCls], ["Result", (m) => [m.reason, m.cause].filter(Boolean).join(": ")],
    ["Score", (m) => (m.score_a !== null ? `${m.score_a}-${m.score_b}` : "")], ["When", (m) => when(m.created_at)],
  ]);
  $("detail").replaceChildren(h("div", { class: "card" }, h("h3", {}, "Recent matches"), h("div", { class: "scroll" }, t)));
});

// ── Bans ──

loaders.bans = async () => {
  const rows = await api("GET", "/v1/admin/bans");
  table($("bans-table"), rows, [
    ["SteamID", (b) => h("a", { onclick: () => { show("players"); openPlayer(b.steam_id); } }, b.steam_id)],
    ["Reason", (b) => b.reason, () => "wrap"], ["By", (b) => b.by], ["At", (b) => when(b.at)],
    ["Lifted", (b) => (b.lifted_at ? `${when(b.lifted_at)} by ${b.lifted_by}` : "")],
    ["", (b) => (b.lifted_at ? "" : h("button", { onclick: () => unban(b.steam_id) }, "Unban"))],
  ]);
};
async function unban(id) {
  await api("DELETE", `/v1/admin/bans/${id}`);
  flash(`Unbanned ${id}.`);
  loaders.bans();
}
$("ban-form").addEventListener("submit", async (e) => {
  e.preventDefault();
  await api("POST", "/v1/admin/bans", { steam_id: $("ban-id").value.trim(), reason: $("ban-reason").value.trim() });
  flash(`Banned ${$("ban-id").value.trim()}.`);
  e.target.reset();
  loaders.bans();
});

// ── Queues ──

loaders.queues = async () => {
  const qs = await api("GET", "/v1/admin/queues");
  $("queues").replaceChildren(...Object.entries(qs).map(([name, q]) => {
    const open = h("input", { type: "checkbox", checked: q.open });
    const msg = h("input", { value: q.message, maxlength: 80, placeholder: "What players read when it is closed" });
    return h("div", { class: "queue" },
      h("strong", {}, name), h("label", { class: "row" }, open, "Open"), msg,
      h("button", { onclick: async () => {
        await api("PUT", `/v1/admin/queues/${name}`, { open: open.checked, message: msg.value });
        flash(`${name} ${open.checked ? "opened" : "closed"}.`);
      } }, "Save"));
  }));
  // Who is waiting now, and every accept prompt still out (M26).
  const w = await api("GET", "/v1/admin/waiting");
  $("waiting-note").textContent = `${w.connected} connected · servers ${w.servers_busy ? "busy" : "free"}`;
  table($("waiting-table"), w.waiting, [
    ["Player", (x) => h("a", { onclick: () => { show("players"); openPlayer(x.steam_id); } }, x.persona || x.steam_id)],
    ["Queues", (x) => x.queues.join(" + ")], ["Waiting", (x) => `${x.seconds} s`], ["Standing", (x) => x.standing],
    ["Connected", (x) => (x.connected ? "yes" : "no")],
  ]);
  table($("found-table"), w.found, [
    ["Prompt", (f) => f.id], ["Mode", (f) => f.mode], ["Players", (f) => f.players.join(" vs ")],
    ["Accepted", (f) => `${f.accepted}/${f.players.length}`], ["Server", (f) => f.match || (f.busy ? "busy" : "starting")],
    ["Age", (f) => `${f.seconds} s`],
  ]);
  // The Grand Tourney's lobbies (M27): who is in each, who is ready, and its server once it has one.
  const l = await api("GET", "/v1/admin/lobbies");
  table($("lobbies-table"), l.lobbies, [
    ["Lobby", (x) => `${x.id} ${x.kind}${x.code ? " " + x.code : ""}`], ["State", (x) => x.state], ["Grade", (x) => x.grade],
    ["People", (x) => x.members.map((m) => `${m.persona || m.steam_id}${m.ready ? " ✓" : ""}${m.connected ? "" : " (away)"}`).join(", "), () => "wrap"],
    ["Server", (x) => x.match || (x.busy ? "busy" : "-")], ["Age", (x) => `${x.seconds} s`],
  ]);
};

// ── Audit ──

loaders.audit = async () => {
  table($("audit-table"), await api("GET", "/v1/admin/audit"), [
    ["When", (a) => when(a.at)], ["Admin", (a) => a.admin], ["Action", (a) => a.action], ["Target", (a) => a.target],
    ["Detail", (a) => a.detail, () => "wrap"],
  ]);
};

start();
