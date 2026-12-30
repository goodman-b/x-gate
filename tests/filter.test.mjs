import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { fileURLToPath } from "node:url";
import vm from "node:vm";
import path from "node:path";

const require = createRequire(import.meta.url);
const JS = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../App/Resources/x-gate-filter.js");
const api = require(JS);
function idsOf(data) {
  const out = [];
  (function walk(x) {
    if (Array.isArray(x)) x.forEach(walk);
    else if (x && typeof x === "object") {
      if (x.entryId || x.entry_id) out.push(x.entryId || x.entry_id);
      Object.values(x).forEach(walk);
    }
  })(data);
  return out;
}
const cursorsPreserved = (orig, filtered) =>
  idsOf(orig).filter((i) => /^cursor/i.test(i)).every((i) => idsOf(filtered).includes(i));

function tweetEntry(id, { text, handle, verified = false, retweet = false, reply = false, media = false } = {}) {
  return { entryId: id, content: { entryType: "TimelineTimelineItem", itemContent: { __typename: "TimelineTweet", tweet_results: { result: {
    __typename: "Tweet", rest_id: id, is_blue_verified: verified,
    core: { user_results: { result: { __typename: "User", is_blue_verified: verified, core: { screen_name: handle } } } },
    legacy: { full_text: text, ...(retweet ? { retweeted_status_result: { result: {} } } : {}), ...(reply ? { in_reply_to_status_id_str: "1" } : {}) },
    ...(media ? { legacy: { full_text: text, extended_entities: { media_keys: ["x"] } } } : {})
  } } } } };
}
function wrap(entries) { return { data: { home: { home_timeline_urt: { instructions: [{ entries }] } } } }; }

// ---- inline anonymized fixtures (self-contained: no external files) ----
function cursorEntry(id, cursorType) {
  return { entryId: id, content: { __typename: "TimelineTimelineCursor", cursorType, value: cursorType === "Top" ? "TOPCURSOR" : "BOTTOMCURSOR" } };
}
function flagged(entry, key, value) { entry.content.itemContent[key] = value; return entry; }
const organic = (id, handle = "organic") => tweetEntry(id, { text: "organic post", handle });

test("HomeLatestTimeline: no crash, cursors preserved", () => {
  const d = wrap([
    flagged(tweetEntry("promoted-tweet-1", { text: "ad", handle: "advertiser" }), "adMetadata", { advertiser_id: "adv-1" }),
    organic("tweet-1"),
    cursorEntry("cursor-top-1", "Top"), cursorEntry("cursor-bottom-1", "Bottom"),
  ]);
  const r = api.filterGraphQLPayload(d);
  assert.ok(cursorsPreserved(d, r.filtered));
  assert.ok(idsOf(r.filtered).length > 0);
});
test("promoted_no_flag: promoted-tweet-55 dropped, tweet-56 kept", () => {
  const d = wrap([
    flagged(tweetEntry("promoted-tweet-55", { text: "ad", handle: "advertiser" }), "adMetadata", { advertiser_id: "adv-1" }),
    organic("tweet-56"),
  ]);
  const r = api.filterGraphQLPayload(d);
  assert.ok(!idsOf(r.filtered).includes("promoted-tweet-55"));
  assert.ok(idsOf(r.filtered).includes("tweet-56"));
  assert.ok(r.removedCount >= 1);
});
test("promoted_no_prefix: promotedMetadata-only ad dropped", () => {
  const d = wrap([
    flagged(tweetEntry("tweet-42", { text: "buy my thing", handle: "advertiser" }), "promotedMetadata", { advertiser_results: { result: { rest_id: "41" } } }),
    organic("tweet-43"),
  ]);
  const r = api.filterGraphQLPayload(d);
  assert.ok(!idsOf(r.filtered).includes("tweet-42"));
  assert.ok(idsOf(r.filtered).includes("tweet-43"));
});
test("modules_and_cursors: cursors kept, who-to-follow dropped, tweet-100 kept", () => {
  const d = wrap([
    cursorEntry("cursor-top-1", "Top"),
    { entryId: "who-to-follow-1", content: { __typename: "TimelineTimelineModule", items: [] } },
    organic("tweet-100"),
    cursorEntry("cursor-bottom-1", "Bottom"),
  ]);
  const r = api.filterGraphQLPayload(d);
  assert.ok(idsOf(r.filtered).includes("cursor-top-1") && idsOf(r.filtered).includes("cursor-bottom-1"));
  assert.ok(!idsOf(r.filtered).includes("who-to-follow-1"));
  assert.ok(idsOf(r.filtered).includes("tweet-100"));
});
test("SearchTimeline: sq-I-t + promotedMetadata ads dropped, cursors kept", () => {
  const d = wrap([
    { entryId: "sq-I-t-666", content: { __typename: "TimelineTimelineItem" } },
    flagged(tweetEntry("tweet-1002", { text: "ad", handle: "advertiser" }), "promotedMetadata", { advertiser_results: { result: { rest_id: "1002" } } }),
    organic("tweet-1001"),
    cursorEntry("cursor-bottom-1", "Bottom"),
  ]);
  const r = api.filterGraphQLPayload(d);
  assert.ok(!idsOf(r.filtered).includes("sq-I-t-666"));
  assert.ok(!idsOf(r.filtered).includes("tweet-1002"));
  assert.ok(idsOf(r.filtered).includes("tweet-1001"));
  assert.ok(cursorsPreserved(d, r.filtered));
});
test("TweetDetailThread + ListLatestTweetsTimeline: cursors preserved", () => {
  for (const d of [
    wrap([organic("tweet-10"), cursorEntry("cursor-bottom-1", "Bottom")]),
    wrap([organic("tweet-20"), cursorEntry("cursor-bottom-1", "Bottom")]),
  ]) {
    const r = api.filterGraphQLPayload(d);
    assert.ok(cursorsPreserved(d, r.filtered));
  }
});
test("retweet_trap: kept by default, dropped with hideReposts", () => {
  const d = wrap([tweetEntry("tweet-700", { text: "RT @orig: nested quoted id", handle: "retweeter", retweet: true })]);
  assert.ok(idsOf(api.filterGraphQLPayload(d).filtered).includes("tweet-700"));
  const r = api.filterGraphQLPayload(d, { hideReposts: true });
  assert.ok(!idsOf(r.filtered).includes("tweet-700"));
});

// ---- synthetic Dec 2026 snake_case ----
test("snake_case entry_id promoted + content.content.promotion", () => {
  const d = { data: { timeline: { instructions: [{ entries: [
    { entry_id: "promoted-tweet-1", content: { content: { promotion: { advertiser: "x" } } } },
    { entry_id: "tweet-2", content: { item_content: { tweet_results: { result: { legacy: { full_text: "hi" } } } } } },
    { entry_id: "cursor-bottom-9", content: { entry_type: "TimelineTimelineCursor", cursor_type: "Bottom" } },
  ] }] } } };
  // entry_type cursor is not a recognised cursor marker in this snake fixture,
  // so assert via explicit __typename variant below too; promoted must drop.
  const r = api.filterGraphQLPayload(d);
  assert.ok(!idsOf(r.filtered).includes("promoted-tweet-1"));
  assert.ok(idsOf(r.filtered).includes("tweet-2"));
});
test("snake_case cursor preserved + conversationthread reply ad via item.content.promotion", () => {
  const d = { data: { x: { instructions: [{ entries: [
    { entry_id: "cursor-top-1", content: { __typename: "TimelineTimelineCursor", cursorType: "Top", value: "T" } },
    { entry_id: "conversationthread-5", content: { __typename: "TimelineTimelineModule", items: [
      { entry_id: "conversationthread-x-tweet-5", item: { entry_id: "conversationthread-x-tweet-5", content: { promotion: { ad: true }, itemContent: { tweet_results: { result: { legacy: { full_text: "reply ad" } } } } } } },
      { entry_id: "conversationthread-x-tweet-6", item: { entry_id: "conversationthread-x-tweet-6", itemContent: { tweet_results: { result: { legacy: { full_text: "real reply" } } } } } },
    ] } },
    { entry_id: "who-to-follow-1", content: { __typename: "TimelineTimelineModule", items: [] } },
  ] }] } } };
  const r = api.filterGraphQLPayload(d);
  assert.ok(idsOf(r.filtered).includes("cursor-top-1"));
  assert.ok(!idsOf(r.filtered).includes("who-to-follow-1"));
  assert.ok(!idsOf(r.filtered).includes("conversationthread-x-tweet-5"));
  assert.ok(idsOf(r.filtered).includes("conversationthread-x-tweet-6"));
});
test("muted keywords & handles, blue-check reply hiding only in thread", () => {
  const cfg = { mutedKeywords: ["buy crypto now"], mutedHandles: ["@Spammy"], hideBlueCheckSlop: true };
  const d = wrap([
    tweetEntry("tweet-1", { text: "Buy CRYPTO NOW please", handle: "alice" }),
    tweetEntry("tweet-2", { text: "hello", handle: "spammy" }),
    tweetEntry("tweet-3", { text: "focal blue", handle: "famous", verified: true }),
    { entryId: "conversationthread-4", content: { __typename: "TimelineTimelineModule", items: [
      { entryId: "conversationthread-x-tweet-4", item: { entryId: "conversationthread-x-tweet-4", itemContent: { __typename: "TimelineTweet", tweet_results: { result: {
        core: { user_results: { result: { is_blue_verified: true, core: { screen_name: "botblue" } } } },
        legacy: { full_text: "blue reply spam", in_reply_to_status_id_str: "3" } } } } } },
    ] } },
    tweetEntry("tweet-5", { text: "keep me", handle: "bob" }),
  ]);
  const r = api.filterGraphQLPayload(d, cfg);
  const ids = idsOf(r.filtered);
  assert.ok(!ids.includes("tweet-1") && !ids.includes("tweet-2"));
  assert.ok(ids.includes("tweet-3"), "focal blue-verified top-level kept");
  assert.ok(!ids.includes("conversationthread-x-tweet-4"));
  assert.ok(ids.includes("tweet-5"));
});
test("pure predicates", () => {
  assert.equal(api.isPromotedEntry({ entryId: "promoted-tweet-1", content: {} }), true);
  assert.equal(api.isClutterEntry({ entryId: "who-to-follow-1", content: {} }), true);
  assert.equal(api.matchesSlop(tweetEntry("tweet-1", { text: "RT @x: hi", handle: "a" }), { hideReposts: true }), true);
});

// ---- hooks: re-run the IIFE in a fresh vm sandbox per test ----
// (CJS import() ignores ?v= cache-busting, so it would not re-install hooks.)
function loadInSandbox(extra = {}) {
  const sandbox = {
    console, Promise, URL, Headers, Response, Request, Event, WeakMap, setTimeout, clearTimeout,
    navigator: {}, document: undefined,
    __XGATE_CONFIG__: { stripAds: true, stripClutter: true, hideReposts: false, hideBlueCheckSlop: false, mutedKeywords: [], mutedHandles: [] },
    ...extra,
  };
  sandbox.window = sandbox;
  sandbox.globalThis = sandbox;
  vm.createContext(sandbox);
  vm.runInContext(readFileSync(JS, "utf8"), sandbox, { filename: JS });
  return sandbox;
}
test("fetch: promoted_content stubbed, GraphQL rewritten, invalid JSON fail-open", async () => {
  const payload = wrap([tweetEntry("promoted-tweet-9", { text: "ad", handle: "adv" }), tweetEntry("tweet-9", { text: "ok", handle: "bob" })]);
  globalThis.fetch = async (url) => {
    if (String(url).includes("promoted_content")) return new Response("real-ad", { status: 200, headers: { "content-type": "application/json" } });
    if (String(url).includes("bad")) return new Response("{not json", { status: 200, headers: { "content-type": "application/json" } });
    return new Response(JSON.stringify(payload), { status: 200, headers: { "content-type": "application/json", "content-length": "999" } });
  };
  const sb = loadInSandbox({ fetch: globalThis.fetch });
  const stub = await sb.fetch("https://x.com/i/api/1.1/promoted_content/abc.json");
  assert.equal(await stub.text(), "{}");
  const rewritten = await sb.fetch("https://x.com/i/api/graphql/abc/HomeTimeline");
  const body = await rewritten.json();
  assert.ok(!JSON.stringify(body).includes("promoted-tweet-9"));
  assert.ok(JSON.stringify(body).includes("tweet-9"));
  assert.equal(rewritten.headers.get("content-length"), null);
  const bad = await sb.fetch("https://x.com/i/api/graphql/bad/HomeTimeline");
  assert.equal(await bad.text(), "{not json");
});

// ---- XHR hook ----
// Read-only readyState/status getters on the prototype, matching real WebKit IDL.
function makeFakeXHR() {
  class FakeXHR {
    constructor() { this._readyState = 0; this._status = 0; this.responseType = ""; this._raw = ""; this._listeners = {}; }
    open(method, url) { this._method = method; this._url = url; return this; }
    send() {}
    addEventListener(t, fn) { (this._listeners[t] ||= []).push(fn); }
    dispatchEvent(ev) {
      for (const fn of this._listeners[ev.type] || []) fn.call(this, ev);
      const handler = this[`on${ev.type}`];
      if (typeof handler === "function") handler.call(this, ev);
      return true;
    }
  }
  Object.defineProperty(FakeXHR.prototype, "readyState", { get() { return this._readyState; } });
  Object.defineProperty(FakeXHR.prototype, "status", { get() { return this._status; } });
  Object.defineProperty(FakeXHR.prototype, "responseText", { get() { return this._raw; } });
  Object.defineProperty(FakeXHR.prototype, "response", { get() { return this.responseType === "json" ? JSON.parse(this._raw || "{}") : this._raw; } });
  return FakeXHR;
}
test("XHR: lazy responseText/response filter + promoted stub", async () => {
  const FakeXHR = makeFakeXHR();
  loadInSandbox({ XMLHttpRequest: FakeXHR });
  const payload = wrap([tweetEntry("promoted-tweet-1", { text: "ad", handle: "adv" }), tweetEntry("tweet-1", { text: "ok", handle: "bob" })]);
  const xhr = new FakeXHR();
  xhr.open("GET", "https://x.com/i/api/graphql/abc/HomeTimeline");
  xhr._raw = JSON.stringify(payload); xhr._readyState = 4; xhr._status = 200;
  assert.ok(!xhr.responseText.includes("promoted-tweet-1"));
  assert.ok(xhr.responseText.includes("tweet-1"));
  const xhr2 = new FakeXHR();
  xhr2.open("GET", "https://x.com/i/api/graphql/abc/HomeTimeline"); xhr2.responseType = "json";
  xhr2._raw = JSON.stringify(payload); xhr2._readyState = 4; xhr2._status = 200;
  assert.ok(!JSON.stringify(xhr2.response).includes("promoted-tweet-1"));
  const stub = new FakeXHR();
  stub.open("GET", "https://x.com/i/api/1.1/promoted_content/abc.json"); stub.send();
  await new Promise((r) => setTimeout(r, 10));
  assert.equal(stub.readyState, 4); assert.equal(stub.status, 200); assert.equal(stub.responseText, "{}");
});
test("XHR strict-mode promoted stub: defineProperty, load fires once, no throw", async () => {
  const FakeXHR = makeFakeXHR();
  loadInSandbox({ XMLHttpRequest: FakeXHR });
  const stub = new FakeXHR();
  let loads = 0, onLoads = 0, readyChanges = 0;
  stub.addEventListener("load", () => loads++);
  stub.onload = () => onLoads++;
  stub.addEventListener("readystatechange", () => readyChanges++);
  stub.open("GET", "https://x.com/i/api/1.1/promoted_content/abc.json");
  assert.doesNotThrow(() => stub.send());
  await new Promise((r) => setTimeout(r, 10));
  assert.equal(stub.readyState, 4); assert.equal(stub.status, 200);
  assert.equal(stub.statusText, "OK"); assert.equal(stub.responseText, "{}");
  assert.equal(loads, 1); assert.equal(onLoads, 1, "onload invoked exactly once via dispatchEvent");
  assert.equal(readyChanges, 1);
});
test("XHR cache poisoning: readyState 3 read does not poison; open() clears cache", () => {
  const FakeXHR = makeFakeXHR();
  loadInSandbox({ XMLHttpRequest: FakeXHR });
  const p1 = wrap([tweetEntry("promoted-tweet-1", { text: "ad", handle: "adv" }), tweetEntry("tweet-1", { text: "ok", handle: "bob" })]);
  const xhr = new FakeXHR();
  xhr.open("GET", "https://x.com/i/api/graphql/abc/HomeTimeline");
  xhr._raw = JSON.stringify(p1); xhr._readyState = 3; xhr._status = 200;
  assert.ok(xhr.responseText.includes("promoted-tweet-1"), "readyState 3 returns raw");
  xhr._readyState = 4;
  assert.ok(!xhr.responseText.includes("promoted-tweet-1"), "readyState 4 read is filtered despite earlier 3 read");
  const p2 = wrap([tweetEntry("promoted-tweet-2", { text: "ad2", handle: "adv" }), tweetEntry("tweet-2", { text: "ok2", handle: "bob" })]);
  xhr.open("GET", "https://x.com/i/api/graphql/abc/HomeTimeline");
  xhr._raw = JSON.stringify(p2); xhr._readyState = 4; xhr._status = 200;
  assert.ok(!xhr.responseText.includes("promoted-tweet-2"), "second open() filters new payload");
  assert.ok(xhr.responseText.includes("tweet-2"));
  assert.ok(!xhr.responseText.includes("tweet-1"), "no stale cached payload");
});
test("moduleItems: promoted stripped, organic sibling preserved", () => {
  const d = { data: { x: { instructions: [{ entries: [
    { entryId: "module-1", content: { __typename: "TimelineTimelineModule", moduleItems: [
      { entryId: "promoted-tweet-1", content: { entryType: "TimelineTimelineItem", promotion: { advertiser: "x" } } },
      tweetEntry("tweet-2", { text: "organic", handle: "bob" }),
    ] } },
  ] }] } } };
  const r = api.filterGraphQLPayload(d);
  const ids = idsOf(r.filtered);
  assert.ok(ids.includes("module-1"));
  assert.ok(!ids.includes("promoted-tweet-1"));
  assert.ok(ids.includes("tweet-2"));
});
test("fetch Request: strips content-encoding and content-length on filtered Response", async () => {
  const payload = wrap([tweetEntry("promoted-tweet-9", { text: "ad", handle: "adv" }), tweetEntry("tweet-9", { text: "ok", handle: "bob" })]);
  const mock = async (input) => new Response(JSON.stringify(payload), { status: 200, headers: { "content-type": "application/json", "content-encoding": "gzip", "content-length": "999", "transfer-encoding": "chunked" } });
  const sb = loadInSandbox({ fetch: mock });
  const res = await sb.fetch(new Request("https://x.com/i/api/graphql/abc/HomeTimeline"));
  assert.equal(res.headers.get("content-encoding"), null);
  assert.equal(res.headers.get("content-length"), null);
  assert.equal(res.headers.get("transfer-encoding"), null);
  const body = await res.json();
  assert.ok(!JSON.stringify(body).includes("promoted-tweet-9"));
  assert.ok(JSON.stringify(body).includes("tweet-9"));
});
// ---- v2 helpers ----
function makeEntry(id, o = {}) {
  const result = {
    __typename: "Tweet", rest_id: String(o.restId ?? id),
    is_blue_verified: !!o.verified,
    core: { user_results: { result: { __typename: "User", is_blue_verified: !!o.verified, core: { screen_name: o.handle || "alice", name: o.displayName || "Alice" }, legacy: { description: o.bio || "" } } } },
    legacy: { full_text: o.text || "hello", created_at: o.createdAt || "Wed Oct 10 20:19:24 +0000 2018", favorite_count: o.likes || 0,
      ...(o.reply ? { in_reply_to_status_id_str: "1" } : {}),
      ...(o.retweet ? { retweeted_status_result: { result: {} } } : {}),
      ...(o.quote ? { quoted_status_result: { result: {} } } : {}),
      ...(o.urls ? { entities: { urls: o.urls } } : {}),
    },
  };
  if (o.communityNote) result.communityNote = { text: "note" };
  if (o.affiliate) result.affiliates_highlighted_label = o.affiliate;
  return { entryId: id, content: { entryType: "TimelineTimelineItem", itemContent: { __typename: "TimelineTweet", tweet_results: { result } } } };
}
const rule = (pattern, kind, scope = "text", extra = {}) => ({ id: pattern, pattern, kind, scope, expiresAtMs: null, enabled: true, ...extra });

test("hiddenTweetIds strips the exact post and preserves siblings and cursors", () => {
  api.resetSessionState();
  const d = wrap([
    { entryId: "cursor-top-hidden", content: { __typename: "TimelineTimelineCursor", cursorType: "Top" } },
    makeEntry("tweet-hidden", { restId: "12345", text: "hide this exact post", handle: "alice" }),
    makeEntry("tweet-sibling", { restId: "123456", text: "keep the sibling", handle: "bob" }),
    makeEntry("tweet-other", { restId: "9999", text: "keep this too", handle: "carol" }),
    { entryId: "cursor-bottom-hidden", content: { __typename: "TimelineTimelineCursor", cursorType: "Bottom" } },
  ]);
  const r = api.filterGraphQLPayload(d, { hiddenTweetIds: ["12345"], vipHandles: ["alice"] });
  const ids = idsOf(r.filtered);
  assert.ok(!ids.includes("tweet-hidden"), "exact hidden ID is removed even for a VIP");
  assert.ok(ids.includes("tweet-sibling"), "an ID with the hidden ID as a prefix is preserved");
  assert.ok(ids.includes("tweet-other"));
  assert.ok(cursorsPreserved(d, r.filtered));
  const event = r.events.find((e) => e.tweetId === "12345");
  assert.equal(event?.reason, "hidden-post");
  assert.equal(event?.category, "slop");
});

// ---- MuteEngine ----
test("MuteEngine: diacritic folding, zero-width, whole-word, regex, expiry", () => {
  assert.equal(api.isMuted("İstanbul is great", "a", { mutedRules: [rule("istanbul", "word")] }), true);
  assert.equal(api.isMuted("cas\u200Bino night", "a", { mutedKeywords: ["casino"] }), true);
  assert.equal(api.isMuted("gift\u200Dcard", "a", { mutedKeywords: ["gift card"] }), true);
  assert.equal(api.isMuted("class act", "a", { mutedKeywords: ["ass"] }), false);
  assert.equal(api.isMuted("an ass here", "a", { mutedKeywords: ["ass"] }), true);
  assert.equal(api.isValidRegex("foo+"), true);
  assert.equal(api.isValidRegex("x*"), false, "empty-match rejected");
  assert.equal(api.isValidRegex(""), false);
  assert.equal(api.isValidRegex("["), false);
  assert.equal(api.isValidRegex("a".repeat(201)), false);
  assert.equal(api.isMuted("casino", "a", { mutedRules: [rule("casino", "word", "text", { expiresAtMs: Date.now() - 1 })] }), false);
  assert.equal(api.isMuted("anything", "Bob", { mutedRules: [rule("bob", "word", "author")] }), true);
  assert.equal(api.isMuted("anything", "bobby", { mutedRules: [rule("bob", "word", "author")] }), false);
  assert.equal(api.isMuted("FREE stuff", "a", { mutedRules: [rule("^free", "regex")] }), true);
  assert.equal(api.isMuted("hello", "a", { mutedRules: [rule("hello", "word", "text", { enabled: false })] }), false);
});
test("VIP handle immunity: slop/repost filters skip VIP", () => {
  api.resetSessionState();
  const d = wrap([makeEntry("tweet-vip", { text: "follow for follow", handle: "VIPUser", retweet: true })]);
  const r = api.filterGraphQLPayload(d, { vipHandles: ["@vipuser"], hideReposts: true, slopAction: "hide" });
  assert.ok(idsOf(r.filtered).includes("tweet-vip"));
});

// ---- Slop ----
test("SlopDetector: all 5 YCore rules score 75", () => {
  const cases = [["follow for follow", "follow-for-follow"], ["follow back for a follow", "follow-for-follow"], ["f4f only", "follow-for-follow"], ["like and retweet", "like-gate"], ["like rt", "like-gate"], ["quote tweet if you agree", "quote-gate"], ["rt for rt", "rt-for-rt"], ["reply and I will retweet you", "reply-gate"]];
  for (const [text, reason] of cases) { const s = api.scoreSlop(text, {}); assert.ok(s.score >= 75 && s.reasons.includes(reason), `${text} -> ${JSON.stringify(s)}`); }
  assert.ok(api.scoreSlop("Shipping Rust bindings for llama.cpp today; benchmarks and code are open source.", {}).score < 30);
});
test("Slop: Hal 9000 real-world patterns + parody", () => {
  assert.ok(api.scoreSlop("NEVER PAY FOR AI AGAIN", {}).reasons.includes("giveaway-hype"));
  assert.ok(api.scoreSlop("claude ultra -> 6 months FREE", {}).reasons.includes("giveaway-hype"));
  assert.ok(api.scoreSlop({ text: "great robot", bio: "Fan account", displayName: "Optimus_RH" }, {}).reasons.includes("parody-fan"));
  assert.ok(api.scoreSlop("reply and DM me for the link", {}).reasons.includes("dm-funnel"));
  assert.ok(api.scoreSlop("a thread: stop using X, this will replace everything", {}).score >= 35);
});
test("Community Note protection: heuristic slop never drops noted post", () => {
  api.resetSessionState();
  const d = wrap([makeEntry("tweet-note", { text: "follow for follow", communityNote: true })]);
  assert.ok(idsOf(api.filterGraphQLPayload(d, { slopAction: "hide" }).filtered).includes("tweet-note"));
});
test("parody direct drop with hideParodyAccounts", () => {
  api.resetSessionState();
  const d = wrap([makeEntry("tweet-par", { text: "hi", handle: "Optimus_RH", bio: "Fan account" })]);
  assert.ok(!idsOf(api.filterGraphQLPayload(d, { hideParodyAccounts: true, slopAction: "hide" }).filtered).includes("tweet-par"));
});

// ---- cleanLinks / telemetry / chronological / bypass / organic / collapse ----
test("cleanLinks strips twclid/utm/s/t, keeps real params", () => {
  const d = wrap([makeEntry("tweet-1", { text: "hi", urls: [{ expanded_url: "https://example.com/p?twclid=abc&utm_source=x&s=20&t=1&ref_src=tw&ref_url=y&keep=1" }] })]);
  const r = api.filterGraphQLPayload(d, { cleanLinks: true });
  const s = JSON.stringify(r.filtered);
  assert.ok(!s.includes("twclid") && !s.includes("utm_source") && !s.includes("s=20") && !s.includes("ref_src"));
  assert.ok(s.includes("keep=1"));
});
test("stripTelemetry stubs jot + beacon on fetch and XHR, reports tracker", async () => {
  const msgs = [];
  const mock = async () => new Response("real", { status: 200, headers: { "content-type": "application/json" } });
  const sb = loadInSandbox({ fetch: mock, webkit: { messageHandlers: { xGate: { postMessage: (m) => msgs.push(m) } } } });
  assert.equal(await (await sb.fetch("https://x.com/i/api/1.1/jot/client_event.json")).text(), "{}");
  assert.equal(await (await sb.fetch("https://x.com/i/api/1.1/traffic/beacon-list.json")).text(), "{}");
  assert.ok(msgs.some((m) => m.type === "blocked" && m.category === "tracker"));
  const FakeXHR = makeFakeXHR();
  loadInSandbox({ XMLHttpRequest: FakeXHR, webkit: { messageHandlers: { xGate: { postMessage: (m) => msgs.push(m) } } } });
  const x = new FakeXHR(); x.open("GET", "https://x.com/i/api/1.1/traffic/beacon-list.json"); x.send();
  await new Promise((r) => setTimeout(r, 10));
  assert.equal(x.responseText, "{}"); assert.equal(x.status, 200);
});
test("chronologicalFollowing sorts HomeLatestTimeline newest-first, cursors pinned", () => {
  const d = { data: { home: { instructions: [{ entries: [
    { entryId: "cursor-bottom-1", content: { __typename: "TimelineTimelineCursor", cursorType: "Bottom" } },
    makeEntry("tweet-old", { createdAt: "Wed Oct 10 20:19:24 +0000 2018" }),
    { entryId: "cursor-top-1", content: { __typename: "TimelineTimelineCursor", cursorType: "Top" } },
    makeEntry("tweet-new", { createdAt: "Fri Oct 12 20:19:24 +0000 2018" }),
  ] }] } } };
  const ids = idsOf(api.filterGraphQLPayload(d, { chronologicalFollowing: true }, { url: "https://x.com/i/api/graphql/x/HomeLatestTimeline" }).filtered);
  assert.deepEqual(ids, ["cursor-top-1", "tweet-new", "tweet-old", "cursor-bottom-1"]);
});
test("Bypass enabled:false passes everything untouched", () => {
  const d = wrap([makeEntry("promoted-tweet-1", { text: "follow for follow" }), makeEntry("tweet-2", { text: "hi" })]);
  const r = api.filterGraphQLPayload(d, { enabled: false });
  assert.equal(r.filtered, d); assert.equal(r.removedCount, 0);
  assert.ok(idsOf(r.filtered).includes("promoted-tweet-1"));
});
test("organicBatch dedupes by id and emits exact fields", () => {
  api.resetSessionState();
  const d = wrap([makeEntry("tweet-42", { text: "hello world this is a longer organic post", handle: "bob", displayName: "Bob", bio: "dev", likes: 3 })]);
  const first = api.filterGraphQLPayload(d);
  assert.equal(first.organicBatch.length, 1);
  assert.deepEqual(Object.keys(first.organicBatch[0]).sort(), ["bio", "createdAt", "displayName", "followers", "handle", "hasCommunityNote", "hasMedia", "id", "isBlue", "isQuote", "isRepost", "isReply", "likes", "surface", "text", "url", "views"].sort());
  assert.equal(first.organicBatch[0].surface, "unknown");
  assert.equal(first.organicBatch[0].url, "https://x.com/bob/status/tweet-42");
  assert.equal(api.filterGraphQLPayload(d).organicBatch.length, 0, "deduped per session");
});
test("slopAction collapse keeps JSON + verdictMap; hide strips JSON", () => {
  api.resetSessionState();
  const d = () => wrap([makeEntry("tweet-7", { text: "follow for follow" })]);
  const c = api.filterGraphQLPayload(d(), { slopAction: "collapse" });
  assert.ok(idsOf(c.filtered).includes("tweet-7"));
  const v = api.getVerdicts().find((x) => x.id === "tweet-7");
  assert.ok(v && v.isSlop && v.source === "heuristic" && v.action === "collapse" && v.score > 0.5);
  api.resetSessionState();
  assert.ok(!idsOf(api.filterGraphQLPayload(d(), { slopAction: "hide" }).filtered).includes("tweet-7"));
});
test("hideReplies top-level only; hideQuotes; expanded clutter prefixes", () => {
  const d = wrap([
    makeEntry("tweet-rep", { text: "reply", reply: true }),
    { entryId: "conversationthread-1", content: { __typename: "TimelineTimelineModule", items: [
      { entryId: "conversationthread-x-tweet-1", item: { entryId: "conversationthread-x-tweet-1", itemContent: { __typename: "TimelineTweet", tweet_results: { result: { legacy: { full_text: "inner reply", in_reply_to_status_id_str: "1" } } } } } },
    ] } },
    makeEntry("tweet-q", { text: "q", quote: true }),
    { entryId: "TimelineTrend-1", content: { __typename: "TimelineTrend" } },
    { entryId: "sq-I-t-1", content: {} },
  ]);
  const ids = idsOf(api.filterGraphQLPayload(d, { hideReplies: true, hideQuotes: true }).filtered);
  assert.ok(!ids.includes("tweet-rep") && ids.includes("conversationthread-x-tweet-1") && !ids.includes("tweet-q"));
  assert.ok(!ids.includes("TimelineTrend-1") && !ids.includes("sq-I-t-1"));
});

// ---- filter-list extras ----
test("extraMutedHandles / extraMutedKeywords merge, VIP immune", () => {
  const cfg = { extraMutedHandles: ["@ListSpam"], extraMutedKeywords: ["list slop phrase"], vipHandles: ["@vipuser"] };
  assert.equal(api.isMuted("hello", "listspam", cfg), true);
  assert.equal(api.isMuted("a list slop phrase here", "bob", cfg), true);
  assert.equal(api.isMuted("hello", "vipuser", { ...cfg, extraMutedHandles: ["@vipuser"] }), false);
  assert.equal(api.isMuted("list slop phrase", "vipuser", cfg), false);
  api.resetSessionState();
  const d = wrap([
    tweetEntry("tweet-1", { text: "hi", handle: "listspam" }),
    tweetEntry("tweet-2", { text: "list slop phrase", handle: "bob" }),
    tweetEntry("tweet-3", { text: "list slop phrase", handle: "vipuser" }),
    tweetEntry("tweet-4", { text: "keep", handle: "carol" }),
  ]);
  const ids = idsOf(api.filterGraphQLPayload(d, cfg).filtered);
  assert.ok(!ids.includes("tweet-1") && !ids.includes("tweet-2"));
  assert.ok(ids.includes("tweet-3") && ids.includes("tweet-4"));
});
test("DEFAULT_CONFIG exposes extra* and quick-block fields", () => {
  assert.deepEqual(api.DEFAULT_CONFIG.extraBlockedURLs, []);
  assert.deepEqual(api.DEFAULT_CONFIG.extraCosmeticCSS, []);
  assert.deepEqual(api.DEFAULT_CONFIG.extraMutedHandles, []);
  assert.deepEqual(api.DEFAULT_CONFIG.extraMutedKeywords, []);
  assert.deepEqual(api.DEFAULT_CONFIG.hiddenTweetIds, []);
  assert.equal(api.DEFAULT_CONFIG.showInFeedQuickBlock, true);
});
test("fetch: extraBlockedURLs stubbed as tracker/filter-list, /graphql/ never stubbed", async () => {
  const msgs = [];
  const payload = wrap([tweetEntry("tweet-9", { text: "ok", handle: "bob" })]);
  const mock = async () => new Response(JSON.stringify(payload), { status: 200, headers: { "content-type": "application/json" } });
  const sb = loadInSandbox({ fetch: mock, webkit: { messageHandlers: { xGate: { postMessage: (m) => msgs.push(m) } } },
    __XGATE_CONFIG__: { stripAds: true, stripTelemetry: true, extraBlockedURLs: ["/1.1/custom-tracker", "/graphql/"] } });
  assert.equal(await (await sb.fetch("https://x.com/i/api/1.1/custom-tracker/x.json")).text(), "{}");
  assert.ok(msgs.some((m) => m.type === "blocked" && m.category === "tracker" && m.reason === "filter-list"));
  const g = await sb.fetch("https://x.com/i/api/graphql/abc/HomeTimeline");
  assert.ok((await g.text()).includes("tweet-9"), "graphql passes through despite /graphql/ entry");
});
test("XHR: extraBlockedURLs stubbed, /graphql/ not stubbed", async () => {
  const FakeXHR = makeFakeXHR();
  loadInSandbox({ XMLHttpRequest: FakeXHR, __XGATE_CONFIG__: { stripAds: true, stripTelemetry: true, extraBlockedURLs: ["/1.1/custom-tracker", "/graphql/"] } });
  const x = new FakeXHR(); x.open("GET", "https://x.com/i/api/1.1/custom-tracker/x.json"); x.send();
  await new Promise((r) => setTimeout(r, 10));
  assert.equal(x.responseText, "{}"); assert.equal(x.status, 200);
  const payload = wrap([tweetEntry("tweet-1", { text: "ok", handle: "bob" })]);
  const g = new FakeXHR(); g.open("GET", "https://x.com/i/api/graphql/abc/HomeTimeline");
  g._raw = JSON.stringify(payload); g._readyState = 4; g._status = 200;
  assert.ok(g.responseText.includes("tweet-1"));
});
test("applyCosmeticCSS: extraCosmeticCSS appended, injection selectors dropped", () => {
  let cssText = "";
  const styleEl = { id: "", set textContent(v) { cssText = v; }, get textContent() { return cssText; } };
  const docStub = { getElementById: () => null, createElement: () => styleEl, head: { appendChild(el) { cssText = el.textContent; } }, addEventListener() {} };
  // head.appendChild receives the element; textContent setter above captures on assignment in applyCosmeticCSS.
  const sb = loadInSandbox({ document: docStub, __XGATE_CONFIG__: { hideGrokAndPremium: false, extraCosmeticCSS: [".promo-banner", "div{color:red}", "a;b", "", "  .ad-slot  "] } });
  sb.__XGATE_TEST_EXPORT__.applyCosmeticCSS();
  assert.ok(cssText.includes(".promo-banner{display:none!important}"));
  assert.ok(cssText.includes(".ad-slot{display:none!important}"));
  assert.ok(!cssText.includes("color:red") && !cssText.includes("a;b"));
});

// ---- surface / search coverage ----
test("detectSurface: all 7 surfaces from GraphQL/API URLs", () => {
  assert.equal(api.detectSurface("https://x.com/i/api/graphql/abc/HomeTimeline"), "home_for_you");
  assert.equal(api.detectSurface("https://x.com/i/api/graphql/abc/HomeLatestTimeline"), "home_following");
  assert.equal(api.detectSurface("https://x.com/i/api/graphql/abc/SearchTimeline"), "search");
  assert.equal(api.detectSurface("https://x.com/i/api/2/search/adaptive.json?q=x"), "search");
  assert.equal(api.detectSurface("https://x.com/i/api/graphql/abc/TweetDetail"), "tweet_detail");
  assert.equal(api.detectSurface("https://x.com/i/api/graphql/abc/UserTweets"), "profile");
  assert.equal(api.detectSurface("https://x.com/i/api/graphql/abc/UserTweetsAndReplies"), "profile");
  assert.equal(api.detectSurface("https://x.com/i/api/graphql/abc/UserMedia"), "profile");
  assert.equal(api.detectSurface("https://x.com/i/api/graphql/abc/ListLatestTweetsTimeline"), "list");
  assert.equal(api.detectSurface("https://x.com/whatever"), "unknown");
});
test("detectSurface: pathname fallbacks", () => {
  assert.equal(api.detectSurface("", "/search?q=x"), "search");
  assert.equal(api.detectSurface("", "/alice/status/123"), "tweet_detail");
  assert.equal(api.detectSurface("", "/i/lists/42"), "list");
  assert.equal(api.detectSurface("", "/home"), "home_for_you");
  assert.equal(api.detectSurface("", "/alice"), "profile");
});
test("isGraphQLOrTimeline matches all four prefixes", () => {
  assert.equal(api.isGraphQLOrTimeline("https://x.com/i/api/graphql/x/HomeTimeline"), true);
  assert.equal(api.isGraphQLOrTimeline("https://x.com/i/api/2/timeline/home.json"), true);
  assert.equal(api.isGraphQLOrTimeline("https://x.com/i/api/2/search/adaptive.json"), true);
  assert.equal(api.isGraphQLOrTimeline("https://x.com/i/api/1.1/search/adaptive.json"), true);
  assert.equal(api.isGraphQLOrTimeline("https://x.com/i/api/1.1/jot/client_event.json"), false);
});
test("SearchTimeline: promoted, sq-I-t, giveaway slop dropped; organic + cursor kept, surface tagged", () => {
  api.resetSessionState();
  const d = wrap([
    { entryId: "cursor-top-1", content: { __typename: "TimelineTimelineCursor", cursorType: "Top" } },
    { entryId: "promoted-tweet-500", content: { __typename: "TimelineTimelineItem", promotedMetadata: {} } },
    { entryId: "sq-I-t-500", content: {} },
    makeEntry("tweet-giveaway", { restId: "5001", text: "6 months FREE plans, never pay for AI again, check if you qualify", handle: "dealbot" }),
    makeEntry("tweet-organic", { restId: "5002", text: "hello from search results", handle: "bob" }),
    { entryId: "cursor-bottom-1", content: { __typename: "TimelineTimelineCursor", cursorType: "Bottom" } },
  ]);
  const r = api.filterGraphQLPayload(d, { slopAction: "hide" }, { url: "https://x.com/i/api/graphql/abc/SearchTimeline" });
  const ids = idsOf(r.filtered);
  assert.ok(!ids.includes("promoted-tweet-500") && !ids.includes("sq-I-t-500") && !ids.includes("tweet-giveaway"));
  assert.ok(ids.includes("tweet-organic") && ids.includes("cursor-top-1") && ids.includes("cursor-bottom-1"));
  assert.ok(r.events.length > 0 && r.events.every((e) => e.surface === "search"), JSON.stringify(r.events));
  assert.equal(r.organicBatch.find((t) => t.id === "5002")?.surface, "search");
});
function adaptivePayload() {
  return {
    globalObjects: {
      tweets: {
        "111": { id_str: "111", full_text: "follow for follow", user_id_str: "u1", created_at: "Wed Oct 10 20:19:24 +0000 2018", favorite_count: 1 },
        "222": { id_str: "222", full_text: "hello from legacy search results here", user_id_str: "u2", created_at: "Wed Oct 10 20:19:24 +0000 2018", favorite_count: 2 },
      },
      users: { u1: { screen_name: "sloppy", name: "Sloppy" }, u2: { screen_name: "bob", name: "Bob" } },
    },
    timeline: { instructions: [{ addEntries: { entries: [
      { entryId: "tweet-111", content: {} },
      { entryId: "tweet-222", content: {} },
      { entryId: "cursor-bottom-1", content: { __typename: "TimelineTimelineCursor", cursorType: "Bottom" } },
    ] } }] },
  };
}
test("adaptive.json: globalObjects + addEntries filtered without crash, surface=search", () => {
  api.resetSessionState();
  const r = api.filterGraphQLPayload(adaptivePayload(), { slopAction: "hide" }, { url: "https://x.com/i/api/2/search/adaptive.json?q=hi" });
  assert.ok(!JSON.stringify(r.filtered).includes('"111"') || !r.filtered.globalObjects.tweets["111"]);
  assert.ok(r.filtered.globalObjects.tweets["222"]);
  assert.ok(r.filtered.timeline.instructions[0].addEntries.entries.some((e) => e.entryId === "tweet-222"));
  assert.ok(r.events.some((e) => e.tweetId === "111" && e.surface === "search"));
  assert.equal(r.organicBatch.find((t) => t.id === "222")?.surface, "search");
  assert.equal(r.organicBatch.find((t) => t.id === "222")?.handle, "bob");
});
test("adaptive.json intercepted by fetch with surface=search", async () => {
  const msgs = [];
  const mock = async () => new Response(JSON.stringify(adaptivePayload()), { status: 200, headers: { "content-type": "application/json" } });
  const sb = loadInSandbox({ fetch: mock, __XGATE_CONFIG__: { slopAction: "hide" }, webkit: { messageHandlers: { xGate: { postMessage: (m) => msgs.push(m) } } } });
  const res = await sb.fetch("https://x.com/i/api/2/search/adaptive.json?q=hi");
  const body = await res.json();
  assert.ok(body.globalObjects.tweets["222"] && !body.globalObjects.tweets["111"]);
  const batch = msgs.find((m) => m.type === "organicBatch");
  assert.ok(batch?.tweets.some((t) => t.id === "222" && t.surface === "search"), JSON.stringify(msgs));
});
test("adaptive.json intercepted by XHR with surface=search", () => {
  const msgs = [];
  const FakeXHR = makeFakeXHR();
  loadInSandbox({ XMLHttpRequest: FakeXHR, __XGATE_CONFIG__: { slopAction: "hide" }, webkit: { messageHandlers: { xGate: { postMessage: (m) => msgs.push(m) } } } });
  const xhr = new FakeXHR();
  xhr.open("GET", "https://x.com/i/api/2/search/adaptive.json?q=hi");
  xhr._raw = JSON.stringify(adaptivePayload()); xhr._readyState = 4; xhr._status = 200;
  const parsed = JSON.parse(xhr.responseText);
  assert.ok(parsed.globalObjects.tweets["222"] && !parsed.globalObjects.tweets["111"]);
  const batch = msgs.find((m) => m.type === "organicBatch");
  assert.ok(batch?.tweets.some((t) => t.id === "222" && t.surface === "search"), JSON.stringify(msgs));
});
test("organicBatch tweets carry surface; blocked (xgate-blocked) events carry surface", () => {
  api.resetSessionState();
  const d = wrap([makeEntry("tweet-org", { restId: "9001", text: "organic post with enough text here", handle: "bob" })]);
  const r = api.filterGraphQLPayload(d, {}, { url: "https://x.com/i/api/graphql/abc/TweetDetail" });
  assert.equal(r.organicBatch[0]?.surface, "tweet_detail");
  const d2 = wrap([{ entryId: "promoted-tweet-1", content: {} }]);
  const r2 = api.filterGraphQLPayload(d2, {}, { url: "https://x.com/i/api/graphql/abc/UserTweets" });
  assert.equal(r2.events[0]?.surface, "profile");
});
test("heuristic verdictMap preserves handle; revealed_fp posts userFeedback with surface", () => {
  api.resetSessionState();
  const d = wrap([makeEntry("tweet-777", { restId: "777", text: "follow for follow", handle: "SloppyHandle" })]);
  api.filterGraphQLPayload(d, { slopAction: "collapse" });
  assert.equal(api.getVerdicts().find((v) => v.id === "777")?.handle, "SloppyHandle");
  // DOM click path
  const msgs = []; let clickHandler = null;
  const link = { getAttribute: () => "/SloppyHandle/status/777" };
  const article = { children: [], attrs: {}, querySelector: (sel) => (sel.includes("/status/") ? link : null),
    getAttribute(k) { return this.attrs[k] || null; }, setAttribute(k, v) { this.attrs[k] = v; }, removeAttribute(k) { delete this.attrs[k]; },
    appendChild(el) { this._bar = el; } };
  const docStub = { querySelectorAll: () => [article],
    createElement: () => ({ className: "", style: {}, addEventListener(t, fn) { clickHandler = fn; } }), addEventListener() {} };
  const sb = loadInSandbox({ document: docStub, location: { pathname: "/search" }, webkit: { messageHandlers: { xGate: { postMessage: (m) => msgs.push(m) } } } });
  sb.__xgateApplyVerdicts([{ id: "777", handle: "SloppyHandle", isSlop: true, score: 0.75, reason: "follow-for-follow", source: "heuristic", action: "collapse" }]);
  assert.ok(clickHandler, "collapsed bar click handler installed");
  clickHandler();
  const fb = msgs.find((m) => m.type === "userFeedback");
  assert.equal(fb?.type, "userFeedback"); assert.equal(fb?.action, "revealed_fp"); assert.equal(fb?.tweetId, "777"); assert.equal(fb?.handle, "SloppyHandle"); assert.equal(fb?.reason, "follow-for-follow"); assert.equal(fb?.source, "heuristic"); assert.equal(fb?.surface, "search");
});

// ---- video quality / download ----
const V = {
  p480: { content_type: "video/mp4", url: "https://video.twimg.com/ext_tw_video/1/pu/vid/854x480/v480.mp4", bitrate: 832000 },
  p720: { content_type: "video/mp4", url: "https://video.twimg.com/ext_tw_video/1/pu/vid/1280x720/v720.mp4", bitrate: 2176000 },
  p1080: { content_type: "video/mp4", url: "https://video.twimg.com/ext_tw_video/1/pu/vid/1920x1080/v1080.mp4", bitrate: 8355200 },
  p4k: { content_type: "video/mp4", url: "https://video.twimg.com/ext_tw_video/1/pu/vid/3840x2160/v4k.mp4", bitrate: 20000000 },
  hls: { content_type: "application/x-mpegURL", url: "https://video.twimg.com/ext_tw_video/1/pl/master.m3u8" },
};
function videoEntry(id, { restId = id, variants, type = "video", quoted } = {}) {
  const legacy = { full_text: "video post", extended_entities: { media: [{ type, video_info: { variants: variants.map((v) => ({ ...v })) } }] } };
  if (quoted) legacy.quoted_status_result = { result: quoted };
  return { entryId: id, content: { entryType: "TimelineTimelineItem", itemContent: { __typename: "TimelineTweet", tweet_results: { result: {
    __typename: "Tweet", rest_id: String(restId),
    core: { user_results: { result: { core: { screen_name: "alice" } } } }, legacy,
  } } } } };
}
function allVariants(node, out = []) {
  if (Array.isArray(node)) node.forEach((v) => allVariants(v, out));
  else if (node && typeof node === "object") { if (Array.isArray(node.video_info?.variants)) out.push(...node.video_info.variants); Object.values(node).forEach((v) => allVariants(v, out)); }
  return out;
}
const ALL = () => [V.p480, V.p720, V.p1080, V.hls];

test("parseVideoResolution: 1080p/720p/vertical 720p/missing HD", () => {
  assert.deepEqual(api.parseVideoResolution("https://video.twimg.com/x/1920x1080/v.mp4"), { width: 1920, height: 1080, shortSide: 1080, label: "1080p" });
  assert.equal(api.parseVideoResolution("https://video.twimg.com/x/1280x720/v.mp4").label, "720p");
  assert.equal(api.parseVideoResolution("https://video.twimg.com/x/720x1280/v.mp4").label, "720p");
  assert.deepEqual(api.parseVideoResolution("https://video.twimg.com/x/master.m3u8"), { width: 0, height: 0, shortSide: 0, label: "HD" });
});
test("videoQuality highest: rewrites to single 1080p MP4, drops m3u8/480/720", () => {
  api.resetSessionState();
  const r = api.filterGraphQLPayload(wrap([videoEntry("tweet-v1", { restId: "v1", variants: ALL() })]), { videoQuality: "highest" });
  const vs = allVariants(r.filtered);
  assert.equal(vs.length, 1); assert.equal(vs[0].url, V.p1080.url);
  assert.equal(api.videoMediaMap.get("v1").label, "1080p");
});
test("videoQuality hd720 picks 720p MP4", () => {
  api.resetSessionState();
  const r = api.filterGraphQLPayload(wrap([videoEntry("tweet-v2", { restId: "v2", variants: ALL() })]), { videoQuality: "hd720" });
  assert.deepEqual(allVariants(r.filtered).map((v) => v.url), [V.p720.url]);
});
test("videoQuality sd480 picks 480p MP4", () => {
  api.resetSessionState();
  const r = api.filterGraphQLPayload(wrap([videoEntry("tweet-v3", { restId: "v3", variants: ALL() })]), { videoQuality: "sd480" });
  assert.deepEqual(allVariants(r.filtered).map((v) => v.url), [V.p480.url]);
});
test("videoQuality auto leaves variants untouched including m3u8", () => {
  api.resetSessionState();
  const r = api.filterGraphQLPayload(wrap([videoEntry("tweet-v4", { restId: "v4", variants: ALL() })]), { videoQuality: "auto" });
  assert.equal(allVariants(r.filtered).length, 4);
  assert.ok(allVariants(r.filtered).some((v) => v.url.endsWith(".m3u8")));
});
test("DEFAULT_CONFIG.videoQuality is 'auto' and videoMediaMap still harvests highest 1080p MP4", () => {
  assert.equal(api.DEFAULT_CONFIG.videoQuality, "auto");
  api.resetSessionState();
  const r = api.filterGraphQLPayload(wrap([videoEntry("tweet-auto1", { restId: "auto1", variants: ALL() })]), { videoQuality: "auto" });
  assert.equal(allVariants(r.filtered).length, 4);
  assert.equal(r.mutated, false);
  const info = api.videoMediaMap.get("auto1");
  assert.equal(info.url, V.p1080.url); assert.equal(info.label, "1080p"); assert.equal(info.isGif, false);
});
test("__xgateSyncLayout short-circuits when document.hidden is true", () => {
  let queries = 0; const listeners = {};
  const docStub = { hidden: true, querySelectorAll: () => { queries++; return []; }, addEventListener: (t, fn) => { listeners[t] = fn; } };
  const sb = loadInSandbox({ document: docStub });
  assert.equal(typeof sb.__xgateSyncLayout, "function");
  assert.equal(typeof listeners.visibilitychange, "function");
  queries = 0;
  assert.doesNotThrow(() => sb.__xgateSyncLayout());
  assert.equal(queries, 0, "no DOM work while hidden");
});
test("HLS-only stream untouched even in highest mode", () => {
  api.resetSessionState();
  const r = api.filterGraphQLPayload(wrap([videoEntry("tweet-v5", { restId: "v5", variants: [V.hls] })]), { videoQuality: "highest" });
  assert.deepEqual(allVariants(r.filtered).map((v) => v.url), [V.hls.url]);
  assert.equal(api.videoMediaMap.has("v5"), false);
});
test("animated_gif cached for download without mangling variants", () => {
  api.resetSessionState();
  const r = api.filterGraphQLPayload(wrap([videoEntry("tweet-v6", { restId: "v6", type: "animated_gif", variants: [V.p480, V.p720] })]), { videoQuality: "highest" });
  assert.equal(allVariants(r.filtered).length, 2);
  const info = api.videoMediaMap.get("v6");
  assert.equal(info.isGif, true); assert.equal(info.url, V.p720.url);
});
test("videoMediaMap stores best MP4 even when playback is sd480", () => {
  api.resetSessionState();
  api.filterGraphQLPayload(wrap([videoEntry("tweet-v7", { restId: "v7", variants: ALL() })]), { videoQuality: "sd480" });
  const info = api.videoMediaMap.get("v7");
  assert.equal(info.url, V.p1080.url); assert.equal(info.label, "1080p"); assert.equal(info.isGif, false);
});
test("quoted_status_result video harvested keyed by quoted id", () => {
  api.resetSessionState();
  const quoted = { rest_id: "q1", legacy: { full_text: "quoted", extended_entities: { media: [{ type: "video", video_info: { variants: [{ ...V.p720 }, { ...V.p1080 }] } }] } } };
  api.filterGraphQLPayload(wrap([videoEntry("tweet-v8", { restId: "v8", variants: [V.p720], quoted })]), { videoQuality: "highest" });
  assert.equal(api.videoMediaMap.get("q1").url, V.p1080.url);
  assert.equal(api.videoMediaMap.get("v8").url, V.p720.url);
});

test("retweeted_status_result video populates videoMediaMap under both outer and inner IDs", () => {
  api.resetSessionState();
  const inner = { rest_id: "inner-rt-1", legacy: { full_text: "inner video", extended_entities: { media: [{ type: "video", video_info: { variants: [{ ...V.p720 }, { ...V.p1080 }] } }] } } };
  const outer = { __typename: "Tweet", rest_id: "outer-rt-1", core: { user_results: { result: { core: { screen_name: "alice" } } } },
    legacy: { full_text: "RT @orig: inner video" }, retweeted_status_result: { result: inner } };
  api.filterGraphQLPayload(wrap([{ entryId: "tweet-rt", content: { entryType: "TimelineTimelineItem", itemContent: { __typename: "TimelineTweet", tweet_results: { result: outer } } } }]), { videoQuality: "highest" });
  assert.equal(api.videoMediaMap.get("inner-rt-1").url, V.p1080.url);
  assert.equal(api.videoMediaMap.get("outer-rt-1").url, V.p1080.url);
});
test("note_tweet long-form text extracted into organicBatch despite t.co-only full_text", () => {
  api.resetSessionState();
  const entry = makeEntry("tweet-note-long", { restId: "note-1", text: "https://t.co/abc123", handle: "bob" });
  entry.content.itemContent.tweet_results.result.note_tweet = { note_tweet_results: { result: { text: "This is a long-form note with plenty of real text for classification." } } };
  const r = api.filterGraphQLPayload(wrap([entry]));
  assert.equal(r.organicBatch.length, 1);
  assert.equal(r.organicBatch[0].text, "This is a long-form note with plenty of real text for classification.");
});
test("empty and media-only tweets are not sent to organicBatch", () => {
  api.resetSessionState();
  const d = wrap([
    makeEntry("tweet-empty", { restId: "empty-1", text: "", handle: "bob" }),
    makeEntry("tweet-media-only", { restId: "media-1", text: "https://t.co/abc123", handle: "bob" }),
  ]);
  assert.equal(api.filterGraphQLPayload(d).organicBatch.length, 0);
});
test("postContextFromArticle picks <time> parent status link over quoted tweet link", () => {
  const quoted = { href: "https://x.com/quoted/status/222", getAttribute: (k) => k === "href" ? "/quoted/status/222" : null };
  const primary = { href: "https://x.com/alice/status/111", getAttribute: (k) => k === "href" ? "/alice/status/111" : null };
  const art = {
    querySelector: (sel) => {
      if (sel === "time") return { parentNode: primary };
      if (sel.includes("User-Name")) return { querySelector: () => null };
      return null;
    },
    querySelectorAll: () => [quoted, primary],
  };
  const ctx = api.extractPostContext(art);
  assert.equal(ctx.id, "111");
  assert.equal(ctx.handle, "alice");
});
test("findArticleVideoFallback finds video.twimg.com mp4 from DOM", () => {
  const art = { querySelectorAll: (sel) => {
    assert.equal(sel, "video, video source");
    return [{ currentSrc: "", getAttribute: () => "https://video.twimg.com/ext_tw_video/1/pu/vid/1280x720/v720.mp4" }];
  } };
  const info = api.findArticleVideoFallback(art);
  assert.equal(info.url, "https://video.twimg.com/ext_tw_video/1/pu/vid/1280x720/v720.mp4");
  assert.equal(info.label, "720p");
});

// ---- regression: Swarm-01/02/10/11 ----
test("XHR reuse: timeline -> non-timeline -> stub -> real timeline", async () => {
  const FakeXHR = makeFakeXHR();
  loadInSandbox({ XMLHttpRequest: FakeXHR });
  const payload = wrap([tweetEntry("promoted-tweet-1", { text: "ad", handle: "adv" }), tweetEntry("tweet-1", { text: "ok", handle: "bob" })]);
  const xhr = new FakeXHR();
  xhr.open("GET", "https://x.com/i/api/graphql/abc/HomeTimeline");
  xhr._raw = JSON.stringify(payload); xhr._readyState = 4; xhr._status = 200;
  assert.ok(!xhr.responseText.includes("promoted-tweet-1"));
  xhr.open("GET", "https://x.com/i/api/1.1/users/show.json");
  xhr._raw = JSON.stringify(payload); xhr._readyState = 4; xhr._status = 200;
  assert.ok(xhr.responseText.includes("promoted-tweet-1"), "non-timeline reuse returns raw");
  xhr.open("GET", "https://x.com/i/api/1.1/promoted_content/abc.json"); xhr.send();
  await new Promise((r) => setTimeout(r, 10));
  assert.equal(xhr.responseText, "{}");
  xhr.open("GET", "https://x.com/i/api/graphql/abc/HomeTimeline");
  xhr._raw = JSON.stringify(payload); xhr._readyState = 4; xhr._status = 200;
  assert.ok(!xhr.responseText.includes("promoted-tweet-1"), "stub->real reuse filters again");
  assert.ok(xhr.responseText.includes("tweet-1"));
});
test("enabled:false bypasses fetch and XHR stubs", async () => {
  const mock = async () => new Response("real-ad", { status: 200, headers: { "content-type": "application/json" } });
  const sb = loadInSandbox({ fetch: mock, __XGATE_CONFIG__: { enabled: false } });
  assert.equal(await (await sb.fetch("https://x.com/i/api/1.1/promoted_content/abc.json")).text(), "real-ad");
  assert.equal(await (await sb.fetch("https://x.com/i/api/1.1/jot/client_event.json")).text(), "real-ad");
  const FakeXHR = makeFakeXHR();
  loadInSandbox({ XMLHttpRequest: FakeXHR, __XGATE_CONFIG__: { enabled: false } });
  const x = new FakeXHR(); x.open("GET", "https://x.com/i/api/1.1/promoted_content/abc.json");
  x._raw = "real-ad"; x._readyState = 4; x._status = 200; x.send();
  await new Promise((r) => setTimeout(r, 10));
  assert.equal(x.responseText, "real-ad"); assert.equal(x.readyState, 4);
});
test("sortHomeLatest: nested items order preserved, bare cursor-* pinned", () => {
  const nestedOld = tweetEntry("tweet-nested-old", { text: "old nested" });
  nestedOld.content.itemContent.tweet_results.result.legacy.created_at = "Wed Oct 10 20:19:24 +0000 2018";
  const nestedNew = tweetEntry("tweet-nested-new", { text: "new nested" });
  nestedNew.content.itemContent.tweet_results.result.legacy.created_at = "Fri Oct 12 20:19:24 +0000 2018";
  const d = { data: { home: { instructions: [{ entries: [
    makeEntry("tweet-old", { createdAt: "Wed Oct 10 20:19:24 +0000 2018" }),
    { entryId: "cursor-9", content: {} },
    { entryId: "conversationthread-1", content: { __typename: "TimelineTimelineModule", items: [
      { entryId: "conversationthread-x-tweet-old", item: nestedOld },
      { entryId: "conversationthread-x-tweet-new", item: nestedNew },
    ] } },
    makeEntry("tweet-new", { createdAt: "Fri Oct 12 20:19:24 +0000 2018" }),
  ] }] } } };
  const r = api.filterGraphQLPayload(d, { chronologicalFollowing: true }, { url: "https://x.com/i/api/graphql/x/HomeLatestTimeline" });
  const ids = idsOf(r.filtered);
  assert.ok(ids.indexOf("cursor-9") < ids.indexOf("tweet-new"), "bare cursor pinned before tweets: " + ids);
  assert.ok(ids.indexOf("tweet-new") < ids.indexOf("tweet-old"), "top-level sorted newest-first");
  assert.ok(ids.indexOf("conversationthread-x-tweet-old") < ids.indexOf("conversationthread-x-tweet-new"), "nested items NOT reordered");
});
test("TweetDetail data.tweetResult.result video harvested", () => {
  api.resetSessionState();
  const d = { data: { tweetResult: { result: { rest_id: "td1", legacy: { full_text: "detail", extended_entities: { media: [{ type: "video", video_info: { variants: [{ ...V.p720 }, { ...V.p1080 }] } }] } } } } } };
  api.filterGraphQLPayload(d);
  assert.equal(api.videoMediaMap.get("td1").url, V.p1080.url);
});
test("multi-media [video, gif]: gif does not overwrite video", () => {
  api.resetSessionState();
  const entry = videoEntry("tweet-mix", { restId: "mix1", variants: [V.p720] });
  entry.content.itemContent.tweet_results.result.legacy.extended_entities.media.push({ type: "animated_gif", video_info: { variants: [{ ...V.p1080 }] } });
  api.filterGraphQLPayload(wrap([entry]));
  const info = api.videoMediaMap.get("mix1");
  assert.equal(info.url, V.p720.url); assert.equal(info.isGif, false);
});
test("SSRF: non-video.twimg.com variant never enters videoMediaMap", () => {
  api.resetSessionState();
  const evil = { content_type: "video/mp4", url: "https://evil.example/x/vid/1920x1080/evil.mp4", bitrate: 99999999 };
  api.filterGraphQLPayload(wrap([videoEntry("tweet-evil", { restId: "evil1", variants: [evil] })]));
  assert.equal(api.videoMediaMap.has("evil1"), false);
});
test("blocked slop event carries specific reason + rich metadata", () => {
  api.resetSessionState();
  const d = wrap([makeEntry("tweet-g", { restId: "g1", text: "6 months FREE, never pay for AI again, check if you qualify", handle: "dealbot", verified: true, reply: true })]);
  const r = api.filterGraphQLPayload(d, { slopAction: "hide" });
  const ev = r.events.find((e) => e.tweetId === "g1");
  assert.equal(ev.reason, "giveaway-hype"); assert.equal(ev.isBlue, true); assert.equal(ev.isReply, true); assert.equal(ev.isRepost, false); assert.equal(typeof ev.hasMedia, "boolean");
});
test("caret parent replacement: download button re-created in new parent", () => {
  const made = [];
  function makeParent() { return { style: {}, children: [], appendChild(el) { el.parentNode = this; this.children.push(el); }, querySelector(sel) { return sel.includes("data-xgate-dl-btn") ? (this.children.find((c) => c.getAttribute && c.getAttribute("data-xgate-dl-btn")) || null) : null; } }; }
  const parent1 = makeParent(), parent2 = makeParent();
  const caret = { parentNode: parent1 };
  const link = { href: "https://x.com/alice/status/111", getAttribute: (k) => k === "href" ? "/alice/status/111" : null };
  const art = { querySelector: (sel) => { if (sel === "time") return { parentNode: link }; if (sel.includes("User-Name")) return { querySelector: () => null }; if (sel.includes('data-testid="caret"')) return caret; if (sel.includes("data-xgate-dl-btn")) return made[0] || null; return null; }, querySelectorAll: () => [link] };
  const docStub = { querySelectorAll: (sel) => sel.includes("article") ? [art] : [], createElement: () => { const b = { style: {}, setAttribute(k, v) { this[k] = v; }, getAttribute(k) { return this[k]; }, addEventListener() {}, parentNode: null }; made.push(b); return b; }, addEventListener() {} };
  const sb = loadInSandbox({ document: docStub });
  sb.__XGATE_TEST_EXPORT__.videoMediaMap.set("111", { url: "https://video.twimg.com/x/vid/1280x720/v720.mp4", label: "720p", isGif: false });
  sb.__XGATE_TEST_EXPORT__.applyVideoDownloadButtons();
  assert.equal(parent1.children.length, 1);
  caret.parentNode = parent2;
  sb.__XGATE_TEST_EXPORT__.applyVideoDownloadButtons();
  assert.equal(parent2.children.length, 1, "new parent gets its own button");
  assert.equal(parent1.children.length, 1);
});

// ---- modern user / visibility / fullscreen / SearchTimeline ----
function modernUser(handle, { name = "Modern User", bio = "modern bio here", followers = 1234, verified = true } = {}) {
  return { __typename: "User", is_blue_verified: verified, core: { screen_name: handle, name },
    profile_bio: { description: bio }, relationship_counts: { followers, following: 1 },
    avatar: { image_url: "https://pbs.twimg.com/profile_images/avatar.png" } };
}
function visibilityEntry(id, { handle = "alice", variants = [V.p720, V.p1080], user } = {}) {
  const inner = { __typename: "Tweet", rest_id: id,
    core: { user_results: { result: user || modernUser(handle) } },
    legacy: { full_text: "visibility video post", favorite_count: 5, retweet_count: 2, created_at: "Wed Oct 10 20:19:24 +0000 2018",
      extended_entities: { media: [{ type: "video", video_info: { variants: variants.map(v => ({ ...v })) } }] } } };
  return { entryId: "tweet-" + id, content: { entryType: "TimelineTimelineItem", itemContent: { __typename: "TimelineTweet", tweet_results: { result: { __typename: "TweetWithVisibilityResults", limitedActionResults: {}, tweet: inner } } } } };
}
test("TweetWithVisibilityResults unwraps and populates videoMediaMap", () => {
  api.resetSessionState();
  const r = api.filterGraphQLPayload(wrap([visibilityEntry("vis1")]), { videoQuality: "highest" });
  assert.equal(api.videoMediaMap.get("vis1").url, V.p1080.url);
  assert.equal(api.videoMediaMap.get("vis1").label, "1080p");
  const t = api.extractTweet(visibilityEntry("vis1"));
  assert.equal(t.id, "vis1"); assert.equal(t.handle, "alice");
});
test("modern user shape without legacy: bio/followers/avatar/verified", () => {
  const pu = api.parseUser(modernUser("modern1", { bio: "no legacy bio", followers: 42, verified: true }));
  assert.deepEqual(pu, { handle: "modern1", name: "Modern User", bio: "no legacy bio", followers: 42, avatar: "https://pbs.twimg.com/profile_images/avatar.png", verified: true });
  api.resetSessionState();
  const t = api.extractTweet(visibilityEntry("vis2", { user: modernUser("modern1", { bio: "no legacy bio", followers: 42 }) }));
  assert.equal(t.bio, "no legacy bio"); assert.equal(t.followers, 42); assert.equal(t.verified, true); assert.equal(t.displayName, "Modern User");
});
test("multi-video tweet keeps highest-bitrate video", () => {
  api.resetSessionState();
  const e = visibilityEntry("multi1", { variants: [V.p480] });
  e.content.itemContent.tweet_results.result.tweet.legacy.extended_entities.media.push({ type: "video", video_info: { variants: [{ ...V.p1080 }] } });
  api.filterGraphQLPayload(wrap([e]));
  assert.equal(api.videoMediaMap.get("multi1").url, V.p1080.url);
});
test("fullscreen /status/<id>/video/1 syncActivePost emits videoUrl with zero articles", () => {
  const msgs = [];
  const docStub = {
    querySelectorAll: (sel) => {
      if (sel.includes('article[data-testid="tweet"]')) return [];
      if (sel.includes("video")) return [{ currentSrc: "https://video.twimg.com/ext_tw_video/1/pu/vid/1280x720/v720.mp4", getAttribute: () => "", src: "" }];
      return [];
    },
    addEventListener() {},
  };
  const sb = loadInSandbox({ document: docStub, location: { pathname: "/alice/status/999888/video/1", href: "https://x.com/alice/status/999888/video/1" }, webkit: { messageHandlers: { xGate: { postMessage: (m) => msgs.push(m) } } } });
  msgs.length = 0; // initial DOM-ready sync may have emitted a DOM fallback before the map was seeded
  sb.__XGATE_TEST_EXPORT__.videoMediaMap.set("999888", { url: "https://video.twimg.com/ext_tw_video/1/pu/vid/1920x1080/v1080.mp4", label: "1080p", isGif: false });
  sb.__XGATE_TEST_EXPORT__.syncActivePost();
  const ap = msgs.find((m) => m.type === "activePost");
  assert.ok(ap, JSON.stringify(msgs));
  assert.equal(ap.post.tweetId, "999888"); assert.equal(ap.post.handle, "alice");
  assert.equal(ap.post.videoUrl, "https://video.twimg.com/ext_tw_video/1/pu/vid/1920x1080/v1080.mp4");
  assert.equal(ap.post.videoResolution, "1080p");
});
test("fullscreen video fallback from <video> currentSrc when map empty", () => {
  const msgs = [];
  const docStub = { querySelectorAll: (sel) => sel.includes("video") ? [{ currentSrc: "https://video.twimg.com/ext_tw_video/2/pu/vid/1280x720/v720.mp4", getAttribute: () => "" }] : [], addEventListener() {} };
  const sb = loadInSandbox({ document: docStub, location: { pathname: "/bob/status/555/video/1", href: "https://x.com/bob/status/555/video/1" }, webkit: { messageHandlers: { xGate: { postMessage: (m) => msgs.push(m) } } } });
  sb.__XGATE_TEST_EXPORT__.syncActivePost();
  const ap = msgs.find((m) => m.type === "activePost");
  assert.equal(ap.post.videoUrl, "https://video.twimg.com/ext_tw_video/2/pu/vid/1280x720/v720.mp4");
  assert.equal(ap.post.videoResolution, "720p");
});
function searchPayload() {
  const peopleUser = modernUser("discovered", { name: "Discovered", bio: "discovered bio", followers: 999 });
  const tweet = { __typename: "Tweet", rest_id: "st1",
    core: { user_results: { result: modernUser("author1", { name: "Author One", bio: "author bio", followers: 77 }) } },
    legacy: { full_text: "search result tweet with video", favorite_count: 10, retweet_count: 3, created_at: "Wed Oct 10 20:19:24 +0000 2018",
      extended_entities: { media: [{ type: "video", video_info: { variants: [{ ...V.p720 }, { ...V.p1080 }] } }] } } };
  const entries = [
    { entryId: "promoted-tweet-1", content: { entryType: "TimelineTimelineItem", itemContent: { __typename: "TimelineTweet", tweet_results: { result: { rest_id: "ad1", legacy: { full_text: "ad" } } } } } },
    { entryId: "user-1", content: { entryType: "TimelineTimelineItem", itemContent: { __typename: "TimelineUser", user_results: { result: peopleUser } } } },
    { entryId: "tweet-st1", content: { entryType: "TimelineTimelineItem", itemContent: { __typename: "TimelineTweet", tweet_results: { result: tweet } } } },
  ];
  return { data: { search_by_raw_query: { search_timeline: { timeline: { instructions: [{ entries }] } } } } };
}
test("SearchTimeline Top+People parser: users, bios, followers, organic tweets, promoted stripped", () => {
  api.resetSessionState();
  const { users, tweets } = api.parseSearchTimeline(searchPayload());
  assert.equal(tweets.length, 1); assert.equal(tweets[0].id, "st1"); assert.equal(tweets[0].likes, 10); assert.equal(tweets[0].retweets, 3);
  assert.equal(tweets[0].videoUrl, V.p1080.url); assert.equal(tweets[0].videoResolution, "1080p");
  assert.equal(tweets[0].url, "https://x.com/author1/status/st1");
  const handles = users.map((u) => u.handle);
  assert.ok(handles.includes("discovered") && handles.includes("author1"));
  assert.equal(users.find((u) => u.handle === "discovered").bio, "discovered bio");
  assert.equal(users.find((u) => u.handle === "discovered").followers, 999);
  assert.equal(users.find((u) => u.handle === "author1").bio, "author bio");
  assert.equal(users.find((u) => u.handle === "author1").sampleTweets.length, 1);
  assert.ok(api.videoMediaMap.get("st1"));
});
test("__xgateSearchTopic fetches with auth headers and posts topicSearchResult", async () => {
  const msgs = []; let seenUrl = "", seenHeaders = null;
  const mock = async (url, init) => { seenUrl = String(url); if (init && init.headers) seenHeaders = init.headers; return new Response(JSON.stringify(searchPayload()), { status: 200, headers: { "content-type": "application/json" } }); };
  const sb = loadInSandbox({ fetch: mock, document: { cookie: "ct0=abc123; other=1", addEventListener() {} }, webkit: { messageHandlers: { xgate: { postMessage: (m) => msgs.push(m) } } } });
  await sb.fetch("https://x.com/i/api/graphql/sniffed123/SearchTimeline?variables=%7B%7D");
  const out = await sb.__xgateSearchTopic("req-1", "rust", ["Top", "People"], 20);
  assert.ok(seenUrl.includes("/graphql/sniffed123/SearchTimeline"), seenUrl);
  assert.ok(seenHeaders.authorization.startsWith("Bearer "));
  assert.equal(seenHeaders["x-csrf-token"], "abc123");
  assert.equal(seenHeaders["x-twitter-active-user"], "yes");
  assert.equal(seenHeaders["x-twitter-auth-type"], "OAuth2Session");
  const msg = msgs.find((m) => m.type === "topicSearchResult");
  assert.ok(msg && msg.ok === true && msg.requestId === "req-1" && msg.tweets.length === 1 && msg.users.length >= 2, JSON.stringify(msgs));
  assert.equal(out.tweets.length, 1);
});
test("__xgateSearchTopic partial success: Top 200 + People 401 -> ok true, status 200, Top preserved", async () => {
  const msgs = [];
  const mock = async (url) => {
    const product = /"product"\s*:\s*"([^"]+)"/.exec(decodeURIComponent(String(url)))?.[1];
    if (product === "People") return new Response(JSON.stringify({ errors: [{ code: 401 }] }), { status: 401, headers: { "content-type": "application/json" } });
    return new Response(JSON.stringify(searchPayload()), { status: 200, headers: { "content-type": "application/json" } });
  };
  const sb = loadInSandbox({ fetch: mock, document: { cookie: "ct0=abc123", addEventListener() {} }, webkit: { messageHandlers: { xgate: { postMessage: (m) => msgs.push(m) } } } });
  const out = await sb.__xgateSearchTopic("req-partial", "rust", ["Top", "People"], 20);
  const msg = msgs.find((m) => m.type === "topicSearchResult");
  assert.ok(msg, JSON.stringify(msgs));
  assert.equal(msg.ok, true);
  assert.equal(msg.status, 200);
  assert.equal(msg.tweets.length, 1);
  assert.ok(msg.users.length >= 2, JSON.stringify(msg));
  assert.equal(out.tweets.length, 1);
});

// ---- regression: camelCase SearchTimeline + playing-video pill + group button ----
test("__xgateSearchTopic uses camelCase rawQuery/typed_query/Grok flags", async () => {
  const seen = [];
  const mock = async (url) => { seen.push(String(url)); return new Response(JSON.stringify(searchPayload()), { status: 200, headers: { "content-type": "application/json" } }); };
  const sb = loadInSandbox({ fetch: mock, document: { cookie: "ct0=abc", addEventListener() {} }, webkit: { messageHandlers: { xgate: { postMessage() {} } } } });
  await sb.__xgateSearchTopic("req-vars", "rust lang", ["Top"], 20);
  const vars = JSON.parse(new URL(seen[0]).searchParams.get("variables"));
  assert.equal(vars.rawQuery, "rust lang");
  assert.ok(!("raw_query" in vars));
  assert.equal(vars.querySource, "typed_query");
  assert.equal(vars.withGrokTranslatedBio, true);
  assert.equal(vars.withQuickPromoteEligibilityTweetFields, false);
  assert.equal(vars.count, 20);
});
test("parseSearchTimeline distinguishes people vs top user sources", () => {
  api.resetSessionState();
  const { users } = api.parseSearchTimeline(searchPayload());
  assert.equal(users.find((u) => u.handle === "discovered").source, "people");
  assert.equal(users.find((u) => u.handle === "author1").source, "top");
});
test("__xgateSearchTopic all-failed reports ok:false with real HTTP status and error", async () => {
  const msgs = [];
  const mock = async () => new Response(JSON.stringify({ errors: [{ message: "bad query" }] }), { status: 400, headers: { "content-type": "application/json" } });
  const sb = loadInSandbox({ fetch: mock, document: { cookie: "ct0=abc", addEventListener() {} }, webkit: { messageHandlers: { xgate: { postMessage: (m) => msgs.push(m) } } } });
  await sb.__xgateSearchTopic("req-fail", "x", ["Top", "People"], 20);
  const msg = msgs.find((m) => m.type === "topicSearchResult");
  assert.equal(msg.ok, false); assert.equal(msg.status, 400); assert.match(msg.error, /HTTP 400/);
});
test("playing video on /home emits activePost with videoUrl via article context", () => {
  const msgs = [];
  const link = { href: "https://x.com/alice/status/4242", getAttribute: (k) => k === "href" ? "/alice/status/4242" : null };
  const art = { querySelector: (sel) => sel === "time" ? { parentNode: link } : (sel.includes("User-Name") ? { querySelector: () => null } : null), querySelectorAll: () => [link] };
  const video = { paused: false, ended: false, readyState: 3, currentSrc: "https://video.twimg.com/ext_tw_video/1/pu/vid/1280x720/v720.mp4", getAttribute: () => "", src: "", closest: (sel) => sel.includes("article") ? art : null };
  const docStub = { querySelectorAll: (sel) => sel === "video" ? [video] : [], addEventListener() {} };
  const sb = loadInSandbox({ document: docStub, location: { pathname: "/home", href: "https://x.com/home" }, webkit: { messageHandlers: { xGate: { postMessage: (m) => msgs.push(m) } } } });
  msgs.length = 0;
  sb.__XGATE_TEST_EXPORT__.videoMediaMap.set("4242", { url: "https://video.twimg.com/ext_tw_video/1/pu/vid/1920x1080/v1080.mp4", label: "1080p", isGif: false });
  sb.__XGATE_TEST_EXPORT__.syncActivePost();
  const ap = msgs.find((m) => m.type === "activePost" && m.post);
  assert.ok(ap, JSON.stringify(msgs));
  assert.equal(ap.post.tweetId, "4242"); assert.equal(ap.post.handle, "alice");
  assert.equal(ap.post.videoUrl, "https://video.twimg.com/ext_tw_video/1/pu/vid/1920x1080/v1080.mp4");
  assert.equal(ap.post.videoResolution, "1080p");
});
test("download button injects into [role=group] without caret", () => {
  const group = { style: {}, children: [], appendChild(el) { el.parentNode = this; this.children.push(el); }, querySelector: () => null };
  const link = { href: "https://x.com/alice/status/7777", getAttribute: (k) => k === "href" ? "/alice/status/7777" : null };
  const art = { querySelector: (sel) => { if (sel === "[role='group']") return group; if (sel === "time") return { parentNode: link }; if (sel.includes("User-Name")) return { querySelector: () => null }; return null; }, querySelectorAll: () => [link] };
  const made = [];
  const docStub = { querySelectorAll: (sel) => sel.includes("article") ? [art] : [], createElement: () => { const b = { style: {}, setAttribute(k, v) { this[k] = v; }, getAttribute(k) { return this[k]; }, addEventListener() {} }; made.push(b); return b; }, addEventListener() {} };
  const sb = loadInSandbox({ document: docStub });
  sb.__XGATE_TEST_EXPORT__.videoMediaMap.set("7777", { url: "https://video.twimg.com/x/vid/1280x720/v720.mp4", label: "720p", isGif: false });
  sb.__XGATE_TEST_EXPORT__.applyVideoDownloadButtons();
  assert.equal(group.children.length, 1);
  assert.equal(group.children[0].textContent, "↓");
});
test("[role=group] download button is inline relative; caret fallback stays absolute with safe-area offset", () => {
  function harness(useGroup) {
    const group = { style: {}, children: [], appendChild(el) { el.parentNode = this; this.children.push(el); }, querySelector: () => null };
    const parent = { style: {}, children: [], appendChild(el) { el.parentNode = this; this.children.push(el); }, querySelector: () => null };
    const caret = { parentNode: parent };
    const link = { href: "https://x.com/alice/status/8888", getAttribute: (k) => k === "href" ? "/alice/status/8888" : null };
    const art = { querySelector: (sel) => { if (sel === "[role='group']") return useGroup ? group : null; if (sel === "time") return { parentNode: link }; if (sel.includes("User-Name")) return { querySelector: () => null }; if (sel.includes('data-testid="caret"')) return caret; return null; }, querySelectorAll: () => [link] };
    const docStub = { querySelectorAll: (sel) => sel.includes("article") ? [art] : [], createElement: () => ({ style: {}, setAttribute(k, v) { this[k] = v; }, getAttribute(k) { return this[k]; }, addEventListener() {} }), addEventListener() {} };
    const sb = loadInSandbox({ document: docStub });
    sb.__XGATE_TEST_EXPORT__.videoMediaMap.set("8888", { url: "https://video.twimg.com/x/vid/1280x720/v720.mp4", label: "720p", isGif: false });
    sb.__XGATE_TEST_EXPORT__.applyVideoDownloadButtons();
    return useGroup ? group.children[0] : parent.children[0];
  }
  const gBtn = harness(true);
  assert.ok(gBtn.style.cssText.includes("position:relative"), gBtn.style.cssText);
  assert.ok(gBtn.style.cssText.includes("margin-left:6px") && gBtn.style.cssText.includes("flex:0 0 auto"), gBtn.style.cssText);
  assert.ok(!gBtn.style.cssText.includes("position:absolute") && !gBtn.style.cssText.includes("right:60px"), gBtn.style.cssText);
  const cBtn = harness(false);
  assert.ok(cBtn.style.cssText.includes("position:absolute") && cBtn.style.cssText.includes("right:calc(60px + env(safe-area-inset-right, 0px))"), cBtn.style.cssText);
});
test("playing video in modal without /status/ id emits activePost id video with videoUrl", () => {
  const msgs = [];
  const video = { paused: false, ended: false, readyState: 3, currentSrc: "https://video.twimg.com/ext_tw_video/9/pu/vid/1280x720/v720.mp4", getAttribute: () => "", src: "", closest: () => null, parentNode: null };
  const docStub = { querySelectorAll: (sel) => sel === "video" ? [video] : [], addEventListener() {} };
  const sb = loadInSandbox({ document: docStub, location: { pathname: "/home", href: "https://x.com/home", hostname: "x.com" }, webkit: { messageHandlers: { xGate: { postMessage: (m) => msgs.push(m) } } } });
  sb.__XGATE_TEST_EXPORT__.syncActivePost();
  const ap = msgs.find((m) => m.type === "activePost" && m.post);
  assert.ok(ap, JSON.stringify(msgs));
  assert.equal(ap.post.id, "video");
  assert.equal(ap.post.tweetId, "video");
  assert.equal(ap.post.videoUrl, "https://video.twimg.com/ext_tw_video/9/pu/vid/1280x720/v720.mp4");
});
test("sniffGraphQLParams captures features, passes it to __xgateSearchTopic, native fallback fulfills pending", async () => {
  const msgs = []; const seen = [];
  const mock = async (url) => { seen.push(String(url)); const u = String(url); if (u.includes("SearchTimeline") && u.includes("variables")) { const vars = JSON.parse(new URL(u).searchParams.get("variables")); if (vars.rawQuery === "rust") return new Response(JSON.stringify({ errors: [{ message: "bad" }] }), { status: 400, headers: { "content-type": "application/json" } }); } return new Response(JSON.stringify(searchPayload()), { status: 200, headers: { "content-type": "application/json" } }); };
  const location = { pathname: "/home", href: "https://x.com/home", hostname: "x.com" };
  const sb = loadInSandbox({ fetch: mock, document: { cookie: "ct0=abc123", addEventListener() {} }, location, webkit: { messageHandlers: { xgate: { postMessage: (m) => msgs.push(m) } } } });
  await sb.fetch("https://x.com/i/api/graphql/sniffed9/SearchTimeline?variables=%7B%7D&features=" + encodeURIComponent('{"rweb_video_screen_enabled":true}'));
  assert.equal(sb.__xgateSearchQid, "sniffed9");
  assert.equal(sb.__xgateGraphQLFeatures, '{"rweb_video_screen_enabled":true}');
  await sb.__xgateSearchTopic("req-native", "rust", ["Top"], 20);
  const topicUrl = seen[seen.length - 1];
  assert.ok(topicUrl.includes("&features=" + encodeURIComponent('{"rweb_video_screen_enabled":true}')), topicUrl);
  assert.ok(location.href.includes("/search?q=rust"), location.href);
  assert.equal(sb.__XGATE_TEST_EXPORT__.getPendingNativeSearch()?.requestId, "req-native");
  api.resetSessionState();
  sb.__XGATE_TEST_EXPORT__.filterGraphQLPayload("https://x.com/i/api/graphql/sniffed9/SearchTimeline", searchPayload());
  const msg = msgs.find((m) => m.type === "topicSearchResult" && m.requestId === "req-native");
  assert.ok(msg, JSON.stringify(msgs));
  assert.equal(msg.ok, true); assert.equal(msg.status, 200);
  assert.equal(msg.tweets.length, 1); assert.ok(msg.users.length >= 2);
  assert.equal(sb.__XGATE_TEST_EXPORT__.getPendingNativeSearch(), null);
});
test("2026 X media_entities2 + quoted_tweet_results populate videoMediaMap", () => {
  api.resetSessionState();
  const payload = {
    data: {
      home: {
        home_timeline_urt: {
          instructions: [{
            entries: [{
              entryId: "tweet-2026001",
              content: {
                itemContent: {
                  tweet_results: {
                    result: {
                      __typename: "Tweet",
                      rest_id: "2026001",
                      legacy: { full_text: "2026 X media_entities2 video post with high resolution", id_str: "2026001" },
                      core: { user_results: { result: { core: { screen_name: "gpu_builder", name: "GPU Builder" }, profile_bio: { description: "RDNA engineer" }, relationship_counts: { followers: 8400 } } } },
                      media_entities2: [{
                        type: "video",
                        video_info: {
                          variants: [
                            { content_type: "application/x-mpegURL", url: "https://video.twimg.com/amplify_video/1/pl/a.m3u8" },
                            { bitrate: 2176000, content_type: "video/mp4", url: "https://video.twimg.com/amplify_video/1/vid/avc1/1920x1080/hi.mp4?tag=29" }
                          ]
                        }
                      }]
                    }
                  }
                }
              }
            }, {
              entryId: "tweet-2026002",
              content: {
                itemContent: {
                  tweet_results: {
                    result: {
                      __typename: "Tweet",
                      rest_id: "2026002",
                      legacy: { full_text: "Quote with nested 2026 video", id_str: "2026002" },
                      quoted_tweet_results: {
                        result: {
                          __typename: "Tweet",
                          rest_id: "2026003",
                          legacy: { full_text: "Inner video", id_str: "2026003" },
                          media_entities2: [{
                            type: "video",
                            video_info: {
                              variants: [{ bitrate: 1280000, content_type: "video/mp4", url: "https://video.twimg.com/ext_tw_video/2/vid/avc1/1280x720/q.mp4" }]
                            }
                          }]
                        }
                      }
                    }
                  }
                }
              }
            }]
          }]
        }
      }
    }
  };
  api.filterGraphQLPayload("https://api.x.com/graphql/2c6tmlXp4P7qsDigv9x-cQ/HomeTimeline", payload);
  assert.equal(api.videoMediaMap.get("2026001")?.url, "https://video.twimg.com/amplify_video/1/vid/avc1/1920x1080/hi.mp4?tag=29");
  assert.equal(api.videoMediaMap.get("2026001")?.label, "1080p");
  assert.equal(api.videoMediaMap.get("2026002")?.url, "https://video.twimg.com/ext_tw_video/2/vid/avc1/1280x720/q.mp4");
  assert.equal(api.videoMediaMap.get("2026003")?.url, "https://video.twimg.com/ext_tw_video/2/vid/avc1/1280x720/q.mp4");
});
test("2026 X plain <article> without data-testid gets inline ↓ and quick-block via aria-label=More", () => {
  const statusLink = { getAttribute: (k) => k === "href" ? "/gpu_builder/status/2026001" : null, href: "https://x.com/gpu_builder/status/2026001" };
  const makeBtnEl = () => {
    const attrs = {};
    return {
      type: "", className: "", textContent: "", innerHTML: "", style: {},
      setAttribute(k, v) { attrs[k] = v; }, getAttribute(k) { return attrs[k] || null; },
      addEventListener() {}, remove() {}
    };
  };
  const groupChildren = [];
  const group = { style: { position: "static" }, appendChild(c) { c.parentNode = group; groupChildren.push(c); }, querySelector: (s) => s === "[data-xgate-dl-btn]" ? (groupChildren.find((c) => c.getAttribute("data-xgate-dl-btn")) || null) : (s === ".xgate-qb-btn" ? (groupChildren.find((c) => c.className === "xgate-qb-btn") || null) : null) };
  const moreParentChildren = [];
  const moreParent = { style: { position: "static" }, appendChild(c) { c.parentNode = moreParent; moreParentChildren.push(c); }, querySelector: (s) => s === ".xgate-qb-btn" ? (moreParentChildren[0] || null) : null };
  const moreBtn = { parentNode: moreParent };
  const art = {
    getAttribute: () => null, setAttribute() {}, removeAttribute() {},
    querySelector(sel) {
      if (sel === 'a[href*="/status/"]') return statusLink;
      if (sel === "[role='group']") return group;
      if (sel === '[aria-label="More"]') return moreBtn;
      return null;
    },
    querySelectorAll(sel) {
      if (sel === 'a[href*="/status/"]') return [statusLink];
      return [];
    }
  };
  const docStub = {
    readyState: "complete",
    addEventListener() {},
    createElement: () => makeBtnEl(),
    querySelectorAll(sel) {
      if (sel === 'article[data-testid="tweet"]') return [];
      if (sel === "article") return [art];
      return [];
    }
  };
  const sb = loadInSandbox({ document: docStub, location: { pathname: "/home", href: "https://x.com/home", hostname: "x.com" }, getComputedStyle: () => ({ position: "static" }) });
  sb.__XGATE_TEST_EXPORT__.videoMediaMap.set("2026001", { url: "https://video.twimg.com/amplify_video/1/vid/avc1/1920x1080/hi.mp4", label: "1080p", isGif: false });
  sb.__xgateUpdateConfig({ enabled: true, showVideoDownloadButton: true, showInFeedQuickBlock: true });
  const labels = groupChildren.map((c) => c.getAttribute("aria-label"));
  assert.ok(labels.includes("Download video"), JSON.stringify(labels));
  assert.ok(labels.includes("Quick block post"), JSON.stringify(labels));
});
test("api.x.com/graphql/ sniff + sessionStorage persists pendingNativeSearch across reload", async () => {
  const store = {};
  const sessionStorage = { getItem: (k) => store[k] || null, setItem: (k, v) => { store[k] = String(v); }, removeItem: (k) => { delete store[k]; } };
  const msgs = [];
  const mock = async () => new Response(JSON.stringify({ errors: [{ message: "bad" }] }), { status: 400, headers: { "content-type": "application/json" } });
  const location = { pathname: "/home", href: "https://x.com/home", hostname: "x.com" };
  const sb1 = loadInSandbox({ fetch: mock, sessionStorage, document: { cookie: "ct0=abc123", addEventListener() {} }, location, webkit: { messageHandlers: { xGate: { postMessage: (m) => msgs.push(m) } } } });
  await sb1.fetch("https://api.x.com/graphql/newQid2026/SearchTimeline?variables=%7B%7D");
  assert.equal(store.__xgate_search_qid, "newQid2026");
  await sb1.__xgateSearchTopic("req-reload", "RDNA R9700", ["Top"], 20);
  assert.ok(store.__xgate_pending_search, "pending search must persist in sessionStorage");
  // Simulate fresh JS context after full page reload sharing sessionStorage!
  const sb2 = loadInSandbox({ sessionStorage, document: { cookie: "ct0=abc123", addEventListener() {} }, location: { pathname: "/search", href: "https://x.com/search?q=RDNA%20R9700&f=top", hostname: "x.com" }, webkit: { messageHandlers: { xGate: { postMessage: (m) => msgs.push(m) } } } });
  sb2.__XGATE_TEST_EXPORT__.filterGraphQLPayload("https://api.x.com/graphql/newQid2026/AnySearchOp", searchPayload());
  const msg = msgs.find((m) => m.type === "topicSearchResult" && m.requestId === "req-reload");
  assert.ok(msg, JSON.stringify(msgs));
  assert.equal(msg.ok, true);
  assert.equal(store.__xgate_pending_search, undefined);
});
// ---- v2.9 engagement-bar precision ----
function makeEngagementHarness({ groups, caret = null, more = null, id = "20260099", handle = "alice" }) {
  const link = { href: `https://x.com/${handle}/status/${id}`, getAttribute: (k) => k === "href" ? `/${handle}/status/${id}` : null };
  const allChildren = () => groups.flatMap((g) => g.children);
  const art = {
    _attrs: {},
    getAttribute(k) { return this._attrs[k] || null; },
    setAttribute(k, v) { this._attrs[k] = v; },
    removeAttribute(k) { delete this._attrs[k]; },
    querySelector(sel) {
      if (sel === "time") return { parentNode: link };
      if (sel.includes("User-Name")) return { querySelector: () => null };
      if (sel === '[data-testid="caret"]') return caret;
      if (sel === '[aria-label="More"]') return more;
      if (sel === "[data-xgate-dl-btn]") return allChildren().find((c) => c.getAttribute && c.getAttribute("data-xgate-dl-btn")) || null;
      if (sel === ".xgate-qb-btn") return allChildren().find((c) => c.className === "xgate-qb-btn") || null;
      if (sel === 'a[href*="/status/"]') return link;
      return null;
    },
    querySelectorAll(sel) {
      if (sel === "[role='group']") return groups;
      if (sel === 'a[href*="/status/"]') return [link];
      return [];
    },
  };
  const makeBtnEl = () => {
    const attrs = {};
    return { type: "", className: "", textContent: "", innerHTML: "", style: {}, parentNode: null,
      setAttribute(k, v) { attrs[k] = v; }, getAttribute(k) { return attrs[k] || null; }, addEventListener() {},
      remove() { if (this.parentNode && this.parentNode.children) { const i = this.parentNode.children.indexOf(this); if (i >= 0) this.parentNode.children.splice(i, 1); } this.parentNode = null; } };
  };
  const docStub = { addEventListener() {}, createElement: () => makeBtnEl(),
    querySelectorAll: (sel) => sel.includes("article") ? [art] : [] };
  return { art, docStub, link };
}
function makeGroup({ owner, ariaLabel = null, media = false, actions = false }) {
  const g = { style: {}, children: [], owner,
    appendChild(c) { c.parentNode = g; g.children.push(c); },
    closest() { return g.owner; },
    getAttribute(k) { return k === "aria-label" ? ariaLabel : null; },
    querySelector(sel) {
      if (sel === "[data-xgate-dl-btn]") return g.children.find((c) => c.getAttribute && c.getAttribute("data-xgate-dl-btn")) || null;
      if (sel === ".xgate-qb-btn") return g.children.find((c) => c.className === "xgate-qb-btn") || null;
      if (sel.includes('data-testid="reply"')) return actions ? {} : null;
      if (sel.includes('[aria-label*="Reply"')) return actions ? {} : null;
      return null;
    },
    querySelectorAll(sel) {
      if (sel.includes("img") || sel.includes("video") || sel.includes("tweetPhoto") || sel.includes("videoPlayer")) return media ? [{}] : [];
      if (sel.includes('data-testid="reply"') || sel.includes('[aria-label*="Reply"')) return actions ? [{}] : [];
      return [];
    },
  };
  return g;
}
test("Post Detail: media + nested quote groups skipped, both buttons only in outer engagement bar", () => {
  const nestedArt = {};
  const mediaGroup = makeGroup({ owner: null, media: true });
  const nestedGroup = makeGroup({ owner: nestedArt, actions: true });
  const outerGroup = makeGroup({ owner: null, ariaLabel: "28 replies, 65 reposts, 617 likes" });
  const { art, docStub } = makeEngagementHarness({ groups: [mediaGroup, nestedGroup, outerGroup] });
  mediaGroup.owner = art; outerGroup.owner = art;
  const sb = loadInSandbox({ document: docStub, location: { pathname: "/alice/status/20260099", href: "https://x.com/alice/status/20260099", hostname: "x.com" } });
  sb.__XGATE_TEST_EXPORT__.videoMediaMap.set("20260099", { url: "https://video.twimg.com/x/vid/1280x720/v720.mp4", label: "720p", isGif: false });
  sb.__XGATE_TEST_EXPORT__.applyQuickBlockButtons();
  sb.__XGATE_TEST_EXPORT__.applyVideoDownloadButtons();
  assert.equal(mediaGroup.children.length, 0, "media group gets no buttons");
  assert.equal(nestedGroup.children.length, 0, "nested quote group gets no buttons");
  assert.equal(outerGroup.children.length, 2, "outer engagement bar gets both buttons");
  assert.ok(outerGroup.children.some((c) => c.className === "xgate-qb-btn"), "outer has block icon");
  assert.ok(outerGroup.children.some((c) => c.textContent === "↓"), "outer has download icon");
});
test("Post Detail focal article with only [aria-label=More] and no engagement bar: block not placed on More parent", () => {
  const moreParent = { style: {}, children: [], appendChild(c) { c.parentNode = moreParent; moreParent.children.push(c); }, querySelector: () => null };
  const moreBtn = { parentNode: moreParent };
  const { docStub } = makeEngagementHarness({ groups: [], more: moreBtn, id: "focal1" });
  const sb = loadInSandbox({ document: docStub, location: { pathname: "/alice/status/focal1", href: "https://x.com/alice/status/focal1", hostname: "x.com" } });
  sb.__XGATE_TEST_EXPORT__.applyQuickBlockButtons();
  assert.equal(moreParent.children.length, 0, "More parent must not receive quick-block button");
});

// ---- pinned lists native tablist ----
function makePinnedTablistHarness(pathname = "/home") {
  class FakeEl {
    constructor(tag) { this.tagName = String(tag || "div").toUpperCase(); this._attrs = {}; this.style = {}; this.children = []; this._listeners = {}; this.parentNode = null; this._text = ""; this.type = ""; }
    set textContent(v) { this._text = String(v ?? ""); this.children = []; }
    get textContent() { return this._text; }
    setAttribute(k, v) { this._attrs[k] = String(v); }
    getAttribute(k) { return k in this._attrs ? this._attrs[k] : null; }
    removeAttribute(k) { delete this._attrs[k]; }
    appendChild(c) { c.parentNode = this; this.children.push(c); return c; }
    remove() { if (this.parentNode) { const i = this.parentNode.children.indexOf(this); if (i >= 0) this.parentNode.children.splice(i, 1); this.parentNode = null; } }
    addEventListener(t, fn) { (this._listeners[t] ||= []).push(fn); }
    fire(t) { const ev = { preventDefault() {}, stopPropagation() {} }; for (const fn of this._listeners[t] || []) fn.call(this, ev); }
    click() { this.fire("click"); }
    getBoundingClientRect() { return { top: 56, bottom: 112, height: 56, left: 0, right: 400 }; }
    querySelectorAll(sel) {
      if (sel === '[role="tab"]') return this.children.filter((c) => c.getAttribute("role") === "tab");
      if (sel === '[data-xgate-pinned-tab]') return this.children.filter((c) => c.getAttribute("data-xgate-pinned-tab"));
      if (sel === '[data-xgate-tab-bar="1"]') return this.children.filter((c) => c.getAttribute("data-xgate-tab-bar") === "1");
      return [];
    }
    querySelector() { return null; }
  }
  const tablist = new FakeEl("div"); tablist.setAttribute("role", "tablist");
  const forYou = new FakeEl("button"); forYou.setAttribute("role", "tab"); forYou.textContent = "For you"; tablist.appendChild(forYou);
  const following = new FakeEl("button"); following.setAttribute("role", "tab"); following.textContent = "Following"; tablist.appendChild(following);
  const msgs = [];
  const docStub = {
    readyState: "complete", head: { appendChild() {} }, body: {},
    getElementById: () => null, createElement: (t) => new FakeEl(t), addEventListener() {},
    querySelectorAll(sel) {
      if (sel === '[role="tablist"]') return [tablist];
      if (sel === '[data-xgate-pinned-tab]') return tablist.children.filter((c) => c.getAttribute("data-xgate-pinned-tab"));
      if (sel === '[role="tab"]') return tablist.children.filter((c) => c.getAttribute("role") === "tab");
      return [];
    },
  };
  const location = { pathname, href: "https://x.com" + pathname, hostname: "x.com" };
  const sb = loadInSandbox({ document: docStub, location, webkit: { messageHandlers: { xGate: { postMessage: (m) => msgs.push(m) } } } });
  return { sb, tablist, forYou, following, msgs, location };
}
const pinnedBtns = (tablist) => tablist.children.filter((c) => c.getAttribute("data-xgate-pinned-tab"));

test("syncPinnedTimelineTabs injects pinned tabs into [role=tablist] on /home and click posts selectPinnedList", () => {
  const { sb, tablist, msgs } = makePinnedTablistHarness("/home");
  sb.__xgateUpdateConfig({ pinnedLists: [{ id: "list-1", name: "Tech" }, { id: "list-2", name: "GPU" }] });
  const btns = pinnedBtns(tablist);
  assert.equal(btns.length, 2);
  assert.equal(btns[0].getAttribute("data-xgate-pinned-tab"), "list-1");
  assert.equal(btns[0].getAttribute("aria-label"), "Tech");
  assert.equal(btns[0].textContent, "Tech");
  assert.ok(btns[0].style.cssText.includes("height:56px"), btns[0].style.cssText);
  assert.ok(btns[0].style.cssText.includes("rgb(113,118,123)"), btns[0].style.cssText);
  assert.equal(btns[0].children[0].getAttribute("data-xgate-tab-bar"), "1");
  assert.ok(btns[0].children[0].style.cssText.includes("display:none"));
  msgs.length = 0;
  btns[0].click();
  const msg = msgs.find((m) => m.type === "selectPinnedList");
  assert.ok(msg, JSON.stringify(msgs));
  assert.equal(msg.listId, "list-1");
  assert.equal(msg.tabBarBottom, 112);
  assert.ok(btns[0].style.cssText.includes("#e7e9ea") && btns[0].style.cssText.includes("font-weight:700"), btns[0].style.cssText);
  assert.ok(btns[0].children[0].style.cssText.includes("display:block"));
});

test("clicking native For you / Following clears active pinned list and posts listId null", () => {
  const { sb, tablist, forYou, following, msgs } = makePinnedTablistHarness("/home");
  sb.__xgateUpdateConfig({ pinnedLists: [{ id: "list-1", name: "Tech" }] });
  sb.__xgateSetActivePinnedList("list-1");
  assert.ok(pinnedBtns(tablist)[0].style.cssText.includes("#e7e9ea"));
  msgs.length = 0;
  forYou.click();
  let msg = msgs.find((m) => m.type === "selectPinnedList");
  assert.ok(msg && msg.listId === null && msg.tabBarBottom === 0, JSON.stringify(msgs));
  assert.ok(pinnedBtns(tablist)[0].style.cssText.includes("rgb(113,118,123)"));
  sb.__xgateSetActivePinnedList("list-1");
  msgs.length = 0;
  following.click();
  msg = msgs.find((m) => m.type === "selectPinnedList");
  assert.ok(msg && msg.listId === null, JSON.stringify(msgs));
});

test("updating pinnedLists removes unpinned tabs and non-/home routes remove injected tabs", () => {
  const { sb, tablist, location } = makePinnedTablistHarness("/home");
  sb.__xgateUpdateConfig({ pinnedLists: [{ id: "list-1", name: "Tech" }, { id: "list-2", name: "GPU" }] });
  assert.equal(pinnedBtns(tablist).length, 2);
  sb.__xgateUpdateConfig({ pinnedLists: [{ id: "list-2", name: "GPU" }] });
  assert.deepEqual(pinnedBtns(tablist).map((b) => b.getAttribute("data-xgate-pinned-tab")), ["list-2"]);
  location.pathname = "/search";
  sb.__XGATE_TEST_EXPORT__.syncPinnedTimelineTabs();
  assert.equal(pinnedBtns(tablist).length, 0);
  location.pathname = "/home";
  sb.__xgateUpdateConfig({ pinnedLists: [{ id: "list-2", name: "GPU" }] });
  assert.equal(pinnedBtns(tablist).length, 1);
});

// ---- X Lists (2026 native GraphQL) ----
const ATB = (s) => Buffer.from(s, "base64").toString("binary");
function xlistSandbox(mock, cookie = "ct0=ct0val; other=1") {
  const msgs = [];
  const sb = loadInSandbox({ fetch: mock, atob: ATB, document: { cookie, addEventListener() {} }, webkit: { messageHandlers: { xGate: { postMessage: (m) => msgs.push(m) } } } });
  return { sb, msgs };
}
function jsonRes(body, status = 200) { return new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json" } }); }
function xlistMock(handler) {
  const calls = [];
  const mock = async (url, init) => {
    const u = String(url); const op = u.split("/").pop().split("?")[0];
    let vars = null;
    if (init && init.body) vars = JSON.parse(init.body).variables;
    else if (u.includes("?variables=")) vars = JSON.parse(new URL(u).searchParams.get("variables"));
    calls.push({ op, url: u, init, vars });
    return handler(op, vars, init, calls);
  };
  return { mock, calls };
}
const mgmtPayload = () => ({ data: { viewer_v2: { list_management_timeline: { timeline: { instructions: [{ entries: [
  { entry_id: "list-to-follow-1", content: { __typename: "TimelineTimelineModule", items: [{ item: { itemContent: { list: { rest_id: "999", name: "Suggested", member_count: 1 } } } }] } },
  { entry_id: "module-owned-1", content: { __typename: "TimelineTimelineModule", items: [
    { item: { itemContent: { list: { rest_id: "111", name: "Tech", description: "tech list", member_count: 42, accessibility: "Private", following: true, owner_results: { result: { core: { screen_name: "me" } } } } } } },
    { itemContent: { list: { rest_id: "222", name: "Public", description: "", member_count: 3, accessibility: "Public", is_owned: true, owner_results: { result: { legacy: { screen_name: "me" } } } } } },
  ] } },
  { entry_id: "tweet-1", client_event_info: { component: "suggest_list_to_follow" }, content: { itemContent: { list: { rest_id: "998", name: "AlsoSuggested" } } } },
  { entry_id: "list-333-standalone", content: { __typename: "TimelineTwitterList", content: { list: { id: Buffer.from("List:444").toString("base64"), name: "Standalone", member_count: 7, accessibility: "Public", is_owned: false } } } },
] }] } } } } });
const pinnedPayload = () => ({ data: { pinned_timelines: { pinned_timelines: [
  { list: { rest_id: "111", name: "Tech" } },
  { list: { id: Buffer.from("List:333").toString("base64"), name: "PinnedOnly", description: "only pinned", member_count: 5, accessibility: "Private", is_owned: true } },
] } } });

test("fetchLists excludes suggest_list_to_follow, merges pinnedTimelinesQuery (incl. base64 id)", async () => {
  const { mock, calls } = xlistMock((op) => op === "pinnedTimelinesQuery" ? jsonRes(pinnedPayload()) : jsonRes(mgmtPayload()));
  const { sb, msgs } = xlistSandbox(mock);
  assert.equal(typeof sb.__xgateXListAction, "function");
  assert.equal(sb.__XGATE_TEST_EXPORT__.__xgateXListAction, sb.__xgateXListAction);
  assert.equal(sb.__xgateTestHooks.__xgateXListAction, sb.__xgateXListAction);
  const out = await sb.__xgateXListAction("r1", "fetchLists", {});
  assert.equal(out.ok, true); assert.equal(out.action, "fetchLists");
  assert.equal(JSON.stringify(out.lists.map((l) => l.xListId).sort()), JSON.stringify(["111", "222", "333", "444"]));
  assert.ok(!out.lists.some((l) => l.xListId === "999" || l.xListId === "998"));
  const tech = out.lists.find((l) => l.xListId === "111");
  assert.equal(tech.isPinned, true); assert.equal(tech.isPrivate, true); assert.equal(tech.memberCount, 42); assert.equal(tech.ownerHandle, "me"); assert.equal(tech.isOwnedByMe, true);
  const pinnedOnly = out.lists.find((l) => l.xListId === "333");
  assert.equal(pinnedOnly.name, "PinnedOnly"); assert.equal(pinnedOnly.isPinned, true);
  assert.ok(calls.find((c) => c.op === "listsManagementQuery").url.includes("/graphql/ziS1C8w4_vaO9EJ9rbOaqQ/listsManagementQuery"));
  assert.equal(calls.find((c) => c.op === "listsManagementQuery").vars.count, 100);
  assert.equal(msgs.find((m) => m.type === "xListsResult" && m.requestId === "r1").ok, true);
});

test("fetchMembers walks members_timeline user_results", async () => {
  const payload = { data: { list_by_rest_id_v2: { members_timeline: { timeline: { instructions: [{ entries: [
    { entry_id: "m-1", content: { itemContent: { user_results: { result: { rest_id: "10", core: { screen_name: "alice", name: "Alice" }, profile_bio: { description: "alice bio" }, relationship_counts: { followers: 12 } } } } } },
    { entry_id: "m-2", content: { items: [{ itemContent: { user_results: { result: { id: Buffer.from("User:20").toString("base64"), legacy: { screen_name: "bob", name: "Bob", description: "bob bio", followers_count: 34 } } } } }] } },
  ] }] } } } } };
  const { mock, calls } = xlistMock(() => jsonRes(payload));
  const { sb } = xlistSandbox(mock);
  const out = await sb.__xgateXListAction("r2", "fetchMembers", { listId: "111" });
  assert.equal(out.ok, true); assert.equal(out.listId, "111");
  assert.equal(JSON.stringify(out.members), JSON.stringify([
    { userId: "10", handle: "alice", displayName: "Alice", bio: "alice bio", followers: 12 },
    { userId: "20", handle: "bob", displayName: "Bob", bio: "bob bio", followers: 34 },
  ]));
  assert.equal(calls[0].op, "listMembersQuery"); assert.equal(calls[0].vars.listId, "111");
});

test("fetchTimeline parses ListTimeline via parseSearchTimeline", async () => {
  const payload = { data: { list_by_rest_id_v2: { tweets_timeline: { timeline: { instructions: [{ entries: [tweetEntry("tweet-77", { text: "list post", handle: "carol" })] }] } } } } };
  const { mock, calls } = xlistMock(() => jsonRes(payload));
  const { sb } = xlistSandbox(mock);
  const out = await sb.__xgateXListAction("r3", "fetchTimeline", { listId: "111", count: 5 });
  assert.equal(out.ok, true); assert.equal(out.listId, "111");
  assert.equal(out.tweets.length, 1); assert.equal(out.tweets[0].id, "tweet-77");
  assert.equal(calls[0].vars.count, 5);
});

test("createList resolves handles, adds members, pins", async () => {
  const { mock, calls } = xlistMock((op, vars) => {
    if (op === "ListCreate") return jsonRes({ data: { list_create_v2: { rest_id: "555" } } });
    if (op === "UserByScreenName") return jsonRes({ data: { user_result_by_screen_name: { result: { id: vars.screenName === "alice" ? "VXNlcjoxMA==" : "VXNlcjoyMA==", core: { screen_name: vars.screenName, name: vars.screenName } } } } });
    if (op === "ListMemberAdd") return jsonRes({ data: { list_member_add_v4: { __typename: "AddListMemberSuccessResult" } } });
    if (op === "pinListButtonPinMutation") return jsonRes({ data: { pin_timeline: { __typename: "PinTimelineSuccessResult" } } });
    return jsonRes({});
  });
  const { sb } = xlistSandbox(mock);
  const out = await sb.__xgateXListAction("r4", "createList", { name: "New", description: "d", handles: ["alice", "bob"] });
  assert.equal(out.ok, true);
  assert.equal(out.list.xListId, "555"); assert.equal(out.list.isPinned, true); assert.equal(out.list.isPrivate, true); assert.equal(out.list.isOwnedByMe, true); assert.equal(out.list.memberCount, 2);
  assert.equal(JSON.stringify(out.addedHandles), JSON.stringify(["alice", "bob"])); assert.equal(JSON.stringify(out.memberUserIds), JSON.stringify({ alice: "10", bob: "20" })); assert.equal(JSON.stringify(out.failedHandles), "[]");
  assert.equal(calls.find((c) => c.op === "ListMemberAdd").vars.listId, "555");
  assert.ok(calls.some((c) => c.op === "pinListButtonPinMutation" && c.vars.listId === "555"));
  const create = calls.find((c) => c.op === "ListCreate");
  assert.equal(create.init.method, "POST"); assert.equal(JSON.parse(create.init.body).queryId, "OWxuU7zs8eJKJ-UGhHRL3Q");
  assert.equal(create.init.headers["content-type"], "application/json");
});

test("addMember / removeMember / setPinned / deleteList use correct mutations", async () => {
  const { mock, calls } = xlistMock((op) => op === "UserByScreenName" ? jsonRes({ data: { user: { result: { rest_id: "10", core: { screen_name: "alice" } } } } }) : op === "ListMemberAdd" ? jsonRes({ data: { list_member_add_v4: { __typename: "AddListMemberSuccessResult" } } }) : op === "pinListButtonPinMutation" ? jsonRes({ data: { pin_timeline: { __typename: "PinTimelineSuccessResult" } } }) : op === "pinListButtonUnpinMutation" ? jsonRes({ data: { unpin_timeline: { __typename: "UnpinTimelineSuccessResult" } } }) : jsonRes({}));
  const { sb } = xlistSandbox(mock);
  const add = await sb.__xgateXListAction("a1", "addMember", { listId: "111", handle: "alice" });
  assert.deepEqual([add.listId, add.handle, add.userId], ["111", "alice", "10"]);
  const rem = await sb.__xgateXListAction("a2", "removeMember", { listId: "111", userId: "99" });
  assert.deepEqual([rem.listId, rem.userId], ["111", "99"]);
  assert.ok(calls.some((c) => c.op === "setListMembershipRemoveMutation" && c.vars.userId === "99"));
  const pin = await sb.__xgateXListAction("a3", "setPinned", { listId: "111", pinned: true });
  const unpin = await sb.__xgateXListAction("a4", "setPinned", { listId: "111", pinned: false });
  assert.equal(pin.pinned, true); assert.equal(unpin.pinned, false);
  assert.ok(calls.some((c) => c.op === "pinListButtonPinMutation") && calls.some((c) => c.op === "pinListButtonUnpinMutation"));
  const del = await sb.__xgateXListAction("a5", "deleteList", { listId: "111" });
  assert.equal(del.listId, "111");
  assert.ok(calls.some((c) => c.op === "listEditSlotDeleteMutation" && c.vars.listId === "111"));
});

test("createList pin PinTimelineErrorResult returns isPinned false and pinError", async () => {
  const { mock } = xlistMock((op) => {
    if (op === "ListCreate") return jsonRes({ data: { list_create_v2: { rest_id: "555" } } });
    if (op === "pinListButtonPinMutation") return jsonRes({ data: { pin_timeline: { __typename: "PinTimelineErrorResult", reason: "You can only pin up to 5 Lists" } } });
    return jsonRes({});
  });
  const { sb } = xlistSandbox(mock);
  const out = await sb.__xgateXListAction("p1", "createList", { name: "New", handles: [] });
  assert.equal(out.ok, true); assert.equal(out.list.isPinned, false); assert.ok(out.pinError && out.pinError.includes("5"));
});
test("createList pin HTTP 200 errors array returns pinError", async () => {
  const { mock } = xlistMock((op) => op === "ListCreate" ? jsonRes({ data: { list_create_v2: { rest_id: "556" } } }) : op === "pinListButtonPinMutation" ? jsonRes({ errors: [{ message: "Rate limit exceeded" }] }) : jsonRes({}));
  const { sb } = xlistSandbox(mock);
  const out = await sb.__xgateXListAction("p2", "createList", { name: "New2", handles: [] });
  assert.equal(out.list.isPinned, false); assert.equal(out.pinError, "Rate limit exceeded");
});
test("setPinned PinTimelineErrorResult returns ok false with error", async () => {
  const { mock } = xlistMock((op) => op === "pinListButtonPinMutation" ? jsonRes({ data: { pin_timeline: { __typename: "PinTimelineErrorResult", reason: "You can only pin up to 5 Lists" } } }) : jsonRes({}));
  const { sb } = xlistSandbox(mock);
  const out = await sb.__xgateXListAction("p3", "setPinned", { listId: "111", pinned: true });
  assert.equal(out.ok, false); assert.ok(out.error.includes("5"));
});
test("addMembersBulk resolves handles and adds each", async () => {
  const { mock, calls } = xlistMock((op, vars) => op === "UserByScreenName" ? jsonRes({ data: { user_result_by_screen_name: { result: { id: Buffer.from("User:" + (vars.screenName === "alice" ? "10" : "20")).toString("base64"), core: { screen_name: vars.screenName } } } } }) : jsonRes({ data: { list_member_add_v4: { __typename: "AddListMemberSuccessResult" } } }));
  const { sb } = xlistSandbox(mock);
  const out = await sb.__xgateXListAction("b1", "addMembersBulk", { listId: "111", handles: ["alice", "bob"] });
  assert.equal(out.ok, true); assert.equal(out.listId, "111"); assert.equal(JSON.stringify(out.addedHandles), JSON.stringify(["alice", "bob"])); assert.equal(JSON.stringify(out.memberUserIds), JSON.stringify({ alice: "10", bob: "20" })); assert.equal(JSON.stringify(out.failedHandles), "[]");
  assert.equal(calls.filter((c) => c.op === "ListMemberAdd").length, 2); assert.ok(calls.filter((c) => c.op === "ListMemberAdd").every((c) => c.vars.listId === "111"));
});
test("422 self-healing fills missing variable and retries", async () => {
  let n = 0;
  const { mock, calls } = xlistMock(() => {
    n++;
    if (n === 1) return jsonRes({ errors: [{ path: ["variable", "__relay_internal__pv__xclientsfeaturesnewfeatureenabledrelayprovider"] }] }, 422);
    return jsonRes({ data: { list_by_rest_id_v2: { members_timeline: { timeline: { instructions: [] } } } } });
  });
  const { sb } = xlistSandbox(mock);
  const out = await sb.__xgateXListAction("h1", "fetchMembers", { listId: "111" });
  assert.equal(out.ok, true); assert.equal(calls.length, 2);
  assert.equal(calls[1].vars.__relay_internal__pv__xclientsfeaturesnewfeatureenabledrelayprovider, true);
});

test("missing ct0 posts sign-in error without fetching", async () => {
  const { mock, calls } = xlistMock(() => jsonRes({}));
  const { sb, msgs } = xlistSandbox(mock, "");
  const out = await sb.__xgateXListAction("n1", "fetchLists", {});
  assert.equal(out.ok, false); assert.equal(out.error, "Sign in to x.com to sync your X Lists.");
  assert.equal(calls.length, 0);
  assert.equal(msgs.find((m) => m.type === "xListsResult").ok, false);
});

test("syncPinnedTimelineTabs skips configured lists already present as native X tabs", () => {
  const { sb, tablist } = makePinnedTablistHarness("/home");
  const native = sb.document.createElement("button");
  native.setAttribute("role", "tab"); native.textContent = " Tech ";
  tablist.appendChild(native);
  sb.__xgateUpdateConfig({ pinnedLists: [{ id: "list-1", name: "Tech" }, { id: "list-2", name: "GPU" }] });
  assert.deepEqual(pinnedBtns(tablist).map((b) => b.getAttribute("data-xgate-pinned-tab")), ["list-2"]);
});

test("syncPinnedTimelineTabs deduplicates identical lowercase list names so only one tab is injected", () => {
  const { sb, tablist } = makePinnedTablistHarness("/home");
  sb.__xgateUpdateConfig({ pinnedLists: [
    { id: "list-1", name: "Tech" },
    { id: "list-2", name: " tech " },
    { id: "list-3", name: "TECH" },
    { id: "list-4", name: "GPU" },
  ] });
  assert.deepEqual(pinnedBtns(tablist).map((b) => b.getAttribute("data-xgate-pinned-tab")), ["list-1", "list-4"]);
});

// ---- regression: 2026 X Relay ListTimeline without legacy ----
test("2026 X Relay ListTimeline tweet without legacy extracts text and engagement", () => {
  api.resetSessionState();
  const user = { core: { user_results: { result: { core: { screen_name: "relay_user", name: "Relay User" } } } } };
  const entries = [
    { entryId: "tweet-relay-1", content: { itemContent: { tweet_results: { result: {
      __typename: "Tweet", rest_id: "relay-1", ...user,
      full_text: "Relay top-level text with real content here",
      views: { count: "4821" }, favorite_count: "37", retweet_count: "9",
    } } } } },
    { entryId: "tweet-relay-note", content: { itemContent: { tweet_results: { result: {
      __typename: "Tweet", rest_id: "relay-note", ...user,
      full_text: "https://t.co/short",
      note_tweet_results: { result: { text: "Long note tweet body from 2026 Relay with real text." } },
      views: { count: "99" }, favorite_count: 4, retweet_count: 2,
    } } } } },
    { entryId: "tweet-relay-rt", content: { itemContent: { tweet_results: { result: {
      __typename: "Tweet", rest_id: "relay-rt", ...user,
      retweeted_tweet_results: { result: {
        __typename: "Tweet", rest_id: "relay-inner",
        core: { user_results: { result: { core: { screen_name: "orig_author" } } } },
        full_text: "Original retweeted text from 2026 Relay",
      } },
      views: { count: "120" }, favorite_count: "3", retweet_count: "1",
    } } } } },
  ];
  const d = { data: { list_by_rest_id_v2: { tweets_timeline: { timeline: { instructions: [{ entries }] } } } } };
  const r = api.filterGraphQLPayload("https://api.x.com/graphql/q/ListLatestTweetsTimeline", d);
  assert.deepEqual(idsOf(r.filtered).filter((i) => i.startsWith("tweet-relay")), ["tweet-relay-1", "tweet-relay-note", "tweet-relay-rt"]);
  const t1 = api.extractTweet(entries[0]);
  assert.equal(t1.text, "Relay top-level text with real content here");
  assert.equal(t1.likes, 37); assert.equal(t1.retweets, 9); assert.equal(t1.views, 4821);
  const tn = api.extractTweet(entries[1]);
  assert.equal(tn.text, "Long note tweet body from 2026 Relay with real text.");
  assert.equal(tn.likes, 4); assert.equal(tn.views, 99);
  const trt = api.extractTweet(entries[2]);
  assert.equal(trt.text, "RT @orig_author: Original retweeted text from 2026 Relay");
  assert.equal(trt.isRetweet, true); assert.equal(trt.likes, 3); assert.equal(trt.retweets, 1); assert.equal(trt.views, 120);
  assert.equal(r.organicBatch.length, 3);
  assert.equal(r.organicBatch[0].text, t1.text);
  assert.equal(r.organicBatch[0].views, 4821);
});

// ---- regression: exact live 2026 X Relay ListTimeline Tweet JSON ----
test("2026 X Relay Tweet schema: details.full_text, counts, views, legacy.retweeted_status_results", () => {
  api.resetSessionState();
  const hdUrl = "https://video.twimg.com/amplify_video/2026/pu/vid/avc1/1920x1080/rt_hd.mp4?tag=29";
  const innerText = "Original 2026 Relay retweeted post with real text and HD video inside.";
  const inner = {
    __typename: "Tweet",
    rest_id: "2131430554851811793",
    core: { user_results: { result: { __typename: "User", core: { screen_name: "orig_relay", name: "Orig Relay" } } } },
    details: { full_text: innerText, created_at_ms: "1772000000000", display_text_range: [0, innerText.length], hashtag_entities: [], cashtag_entities: [] },
    media_entities2: [{
      type: "video",
      video_info: { variants: [
        { content_type: "application/x-mpegURL", url: "https://video.twimg.com/amplify_video/2026/pl/master.m3u8" },
        { bitrate: 8320000, content_type: "video/mp4", url: hdUrl }
      ] }
    }]
  };
  const outerText = "Relay 2026 retweet with details, counts, and a nested HD video.";
  const outer = {
    __typename: "Tweet",
    rest_id: "2131430554851811792",
    core: { user_results: { result: { __typename: "User", core: { screen_name: "relay_poster", name: "Relay Poster" } } } },
    details: { full_text: outerText, created_at_ms: "1772001000000", display_text_range: [0, outerText.length], hashtag_entities: [], cashtag_entities: [] },
    counts: { favorite_count: 123, retweet_count: 45, reply_count: 6, quote_count: 2, bookmark_count: 10 },
    views: { count: "85393" },
    legacy: { conversation_id_str: "2131430554851811792", entities: { hashtags: [], symbols: [] }, lang: "en", retweeted_status_results: { result: inner } },
    media_entities2: []
  };
  const entry = { entryId: "tweet-2131430554851811792", content: { entryType: "TimelineTimelineItem", itemContent: { __typename: "TimelineTweet", tweet_results: { result: outer } } } };
  const d = { data: { home: { home_timeline_urt: { instructions: [{ entries: [entry] }] } } } };
  const r = api.filterGraphQLPayload("https://api.x.com/graphql/q/HomeTimeline", d);
  const t = api.extractTweet(entry);
  assert.equal(t.text, outerText);
  assert.equal(t.likes, 123);
  assert.equal(t.retweets, 45);
  assert.equal(t.views, 85393);
  assert.equal(t.createdAt, "1772001000000");
  assert.equal(t.isRetweet, true);
  assert.equal(api.extractTweetText({ ...outer, details: { ...outer.details, full_text: "" } }, null), "RT @orig_relay: " + innerText);
  assert.equal(api.extractTweet({ ...entry, content: { itemContent: { tweet_results: { result: { ...outer, counts: { ...outer.counts, favorite_count: "456", retweet_count: "78" } } } } } }).likes, 456);
  assert.ok(idsOf(r.filtered).includes("tweet-2131430554851811792"));
  assert.equal(r.organicBatch.length, 1);
  assert.equal(r.organicBatch[0].text, outerText);
  assert.equal(r.organicBatch[0].likes, 123);
  assert.equal(r.organicBatch[0].isRepost, true);
  assert.equal(r.organicBatch[0].views, 85393);
  assert.equal(api.videoMediaMap.get("2131430554851811793")?.url, hdUrl);
  assert.equal(api.videoMediaMap.get("2131430554851811793")?.label, "1080p");
  assert.equal(api.videoMediaMap.get("2131430554851811792")?.url, hdUrl);
});

// ---- regression: filter-rule telemetry, 2026 Relay, profile surface, dedup ----
test("filter rules emit exact reasons/categories, not slop", () => {
  api.resetSessionState();
  const d = wrap([
    makeEntry("tweet-rp", { restId: "rp1", text: "RT @x: hi", handle: "a", retweet: true }),
    makeEntry("tweet-qt", { restId: "qt1", text: "q", handle: "b", quote: true }),
    makeEntry("tweet-rp2", { restId: "rp2", text: "reply", handle: "c", reply: true }),
    makeEntry("tweet-mu", { restId: "mu1", text: "buy crypto now", handle: "d" }),
    makeEntry("tweet-keep", { restId: "keep1", text: "keep me", handle: "e" }),
  ]);
  const r = api.filterGraphQLPayload(d, { hideReposts: true, hideQuotes: true, hideReplies: true, mutedKeywords: ["buy crypto now"] });
  const byId = Object.fromEntries(r.events.map((e) => [e.tweetId, e]));
  assert.deepEqual([byId.rp1?.reason, byId.rp1?.category], ["repost", "filter"]);
  assert.deepEqual([byId.qt1?.reason, byId.qt1?.category], ["quote", "filter"]);
  assert.deepEqual([byId.rp2?.reason, byId.rp2?.category], ["reply", "filter"]);
  assert.deepEqual([byId.mu1?.reason, byId.mu1?.category], ["muted", "muted"]);
  assert.ok(idsOf(r.filtered).includes("tweet-keep"));
});
test("2026 Relay verification + details.in_reply_to_status_id_str", () => {
  const entry = { entryId: "tweet-relay", content: { entryType: "TimelineTimelineItem", itemContent: { __typename: "TimelineTweet", tweet_results: { result: {
    __typename: "Tweet", rest_id: "relay1", verification: { is_blue_verified: true },
    core: { user_results: { result: { __typename: "User", verification: { is_blue_verified: true }, core: { screen_name: "relay" } } } },
    details: { full_text: "relay reply", in_reply_to_status_id_str: "42" }, legacy: {} } } } } };
  const t = api.extractTweet(entry);
  assert.equal(t.isBlueVerified, true); assert.equal(t.isReply, true);
  assert.equal(api.parseUser({ verification: { verified: true }, core: { screen_name: "v" } }).verified, true);
});
test("detectSurface profile: /mitsuhiko and UserTweetsAndReplies", () => {
  assert.equal(api.detectSurface("", "/mitsuhiko"), "profile");
  assert.equal(api.detectSurface("https://x.com/i/api/graphql/abc/UserTweetsAndReplies"), "profile");
  assert.equal(api.detectSurface("", "/home"), "home_for_you");
});
test("blocked dedup: same tweet stripped twice, 1 event; reset clears", () => {
  api.resetSessionState();
  const d = () => wrap([makeEntry("tweet-dup", { restId: "dup1", text: "RT @x: hi", handle: "a", retweet: true })]);
  const r1 = api.filterGraphQLPayload(d(), { hideReposts: true });
  const r2 = api.filterGraphQLPayload(d(), { hideReposts: true });
  assert.ok(!idsOf(r1.filtered).includes("tweet-dup") && !idsOf(r2.filtered).includes("tweet-dup"));
  assert.equal(r1.events.filter((e) => e.tweetId === "dup1").length, 1);
  assert.equal(r2.events.filter((e) => e.tweetId === "dup1").length, 0);
  api.resetSessionState();
  assert.equal(api.filterGraphQLPayload(d(), { hideReposts: true }).events.filter((e) => e.tweetId === "dup1").length, 1);
});

// ---- landscape / fullscreen / blue-check telemetry ----
test("hideBlueCheckSlop: low-score reply emits blue-reply/filter; scored post emits blue-slop/slop with real score", () => {
  api.resetSessionState();
  const d = wrap([
    makeEntry("tweet-br", { restId: "br1", text: "just replying hello", handle: "blue1", verified: true, reply: true }),
    makeEntry("tweet-bs", { restId: "bs1", text: "follow for follow", handle: "blue2", verified: true }),
    makeEntry("tweet-keep", { restId: "keep1", text: "normal post", handle: "bob" }),
  ]);
  const r = api.filterGraphQLPayload(d, { hideBlueCheckSlop: true, slopAction: "hide" });
  const br = r.events.find((e) => e.tweetId === "br1");
  assert.equal(br?.reason, "blue-reply");
  assert.equal(br?.category, "filter");
  const bs = r.events.find((e) => e.tweetId === "bs1");
  assert.equal(bs?.reason, "blue-slop");
  assert.equal(bs?.category, "slop");
  assert.ok(bs.score >= 0.30, JSON.stringify(bs));
  assert.ok(idsOf(r.filtered).includes("tweet-keep"));
});
test("window.__xgateSyncLayout is exposed and runs cleanly without throwing", () => {
  const sb = loadInSandbox();
  assert.equal(typeof sb.__xgateSyncLayout, "function");
  assert.doesNotThrow(() => sb.__xgateSyncLayout());
});
test("applyCosmeticCSS includes landscape responsive pinned-tab CSS", () => {
  let cssText = "";
  const styleEl = { id: "", set textContent(v) { cssText = v; }, get textContent() { return cssText; } };
  const docStub = { getElementById: () => null, createElement: () => styleEl, head: { appendChild(el) { cssText = el.textContent; } }, addEventListener() {} };
  const sb = loadInSandbox({ document: docStub });
  sb.__XGATE_TEST_EXPORT__.applyCosmeticCSS();
  assert.ok(cssText.includes("@media (orientation: landscape) and (max-height: 500px)"), cssText);
  assert.ok(cssText.includes("[data-xgate-pinned-tab]{height:44px!important;min-width:76px!important;padding:0 12px!important;font-size:14px!important;}"), cssText);
  assert.ok(cssText.includes("[data-xgate-pinned-tab] [data-xgate-tab-bar='1']{left:12px!important;right:12px!important;height:3px!important;}"), cssText);
  assert.ok(cssText.includes(".xgate-collapsed-bar{box-sizing:border-box;max-width:100%;line-height:1.35;white-space:normal;}"), cssText);
});
