// Scale harness: 32 parallel headless Playwright WebKit iPhone sandboxes (16 core + 16 adversarial/stress).
// Zero private strings: all fixtures are synthetic. Run: node scale-webkit.mjs
import { createServer } from "node:http";
import { readFileSync, existsSync } from "node:fs";
import { fileURLToPath } from "node:url";
import path from "node:path";
import { webkit, devices } from "playwright";

const here = path.dirname(fileURLToPath(import.meta.url));
const filterCandidates = [
  process.env.XGATE_FILTER,
  path.join(here, "../App/Resources/x-gate-filter.js"),
  path.join(here, "x-gate-filter.js"),
  path.join(process.cwd(), "x-gate-filter.js"),
].filter(Boolean);
const filterPath = filterCandidates.find(existsSync);
if (!filterPath) throw new Error("x-gate-filter.js not found; set XGATE_FILTER");
const FILTER = readFileSync(filterPath, "utf8");

/* ---------- fixture builders ---------- */
const V = (res, bitrate, ct = "video/mp4") => ({ content_type: ct, url: `https://video.twimg.com/ext_tw_video/1/${res}.mp4?tag=12`, bitrate });
const STD_VARIANTS = [V("1280x720", 2176000), V("720x1280", 836000), V("640x360", 603200), V("480x640", 320000), V("320x320", 117600)];
const HI_VARIANTS = [V("3840x2160", 12000000), V("1920x1080", 8000000), V("1280x720", 2176000), V("640x360", 603200)];
const HLS_ONLY = [{ content_type: "application/x-mpegURL", url: "https://video.twimg.com/ext_tw_video/1/pl/master.m3u8" }];
function tweetResult(id, { handle, text, created = "Wed Oct 10 20:19:24 +0000 2018", verified = false, reply = false, rtInner = null, quoteInner = null, media = null, mediaList = null, gif = false } = {}) {
  const legacy = { full_text: text, created_at: created, ...(reply ? { in_reply_to_status_id_str: "1" } : {}) };
  if (mediaList) legacy.extended_entities = { media: mediaList };
  else if (media) legacy.extended_entities = { media: [{ type: gif ? "animated_gif" : "video", video_info: { variants: media } }] };
  if (rtInner) legacy.retweeted_status_result = { result: rtInner };
  if (quoteInner) legacy.quoted_status_result = { result: quoteInner };
  return { __typename: "Tweet", rest_id: String(id), is_blue_verified: verified,
    core: { user_results: { result: { __typename: "User", is_blue_verified: verified, core: { screen_name: handle, name: handle } } } },
    legacy };
}
const HOSTILE_VARIANTS = [
  { content_type: "video/mp4", url: "http://169.254.169.254/latest/meta-data/640x360.mp4", bitrate: 9000000 },
  { content_type: "video/mp4", url: "https://video.twimg.com.evil.example/ext_tw_video/1/640x360.mp4", bitrate: 8000000 },
  { content_type: "video/mp4", url: "https://evil.example/640x360.mp4", bitrate: 7000000 },
  ...STD_VARIANTS,
];
function entry(id, result, extra = {}) {
  return { entryId: id, content: { entryType: "TimelineTimelineItem", itemContent: { __typename: "TimelineTweet", tweet_results: { result }, ...extra } } };
}
const cursor = (id, type) => ({ entryId: id, content: { __typename: "TimelineTimelineCursor", cursorType: type, value: type } });
const wrap = (entries) => ({ data: { timeline: { instructions: [{ entries }] } } });
const organic = (id, handle = "alice", text = "a perfectly ordinary post about gardening and weather today", created) =>
  entry(`tweet-${id}`, tweetResult(id, { handle, text, created }));
const adEntry = (id) => entry(`promoted-tweet-${id}`, tweetResult(id, { handle: "advertiser", text: "buy this wonderful thing now" }), { promotedMetadata: { advertiser_results: { result: { rest_id: String(id) } } } });
const slopEntry = (id) => entry(`tweet-${id}`, tweetResult(id, { handle: "grifter", text: "Follow for follow! RT for RT. Like and retweet and I will follow back for follow" }));

function variantsOf(filtered) {
  const out = [];
  (function walk(x) { if (Array.isArray(x)) x.forEach(walk); else if (x && typeof x === "object") { if (Array.isArray(x.variants)) out.push(x.variants); Object.values(x).forEach(walk); } })(filtered);
  return out;
}

/* ---------- lane payloads: lane -> {op, cfg, build()} ---------- */
const D = (d) => new Date(d).toUTCString();
const LANES = [
  // 1-4 HomeTimeline
  { op: "HomeTimeline", cfg: {}, build: () => wrap([adEntry(101), organic(102), cursor("cursor-top-1", "Top"), cursor("cursor-bottom-1", "Bottom")]),
    check: async (p, s) => s.assert(await p.evaluate(() => ({
      ads: document.querySelectorAll('article[data-testid="tweet"]').length,
      ids: [...document.querySelectorAll('article[data-testid="tweet"]')].map(a => a.dataset.tweetId),
    })), r => r.ids.length === 1 && r.ids[0] === "102") },
  { op: "HomeTimeline", cfg: { videoQuality: "highest" }, build: () => wrap([
      entry("tweet-201", tweetResult(201, { handle: "clipper", text: "watch this amazing clip of the storm rolling in", media: STD_VARIANTS })),
      organic(202)]),
    tap: { sel: "[data-xgate-dl-btn]", expectMsg: "downloadVideo", expectNoArticleClick: true } },
  { op: "HomeTimeline", cfg: {}, build: () => wrap([
      entry("tweet-301", tweetResult(301, { handle: "clipper", text: "watch this amazing clip of the storm rolling in", media: STD_VARIANTS })),
      organic(302)]),
    tap: { sel: ".xgate-qb-btn", expectMsg: "quickBlockPost", expectNoArticleClick: true } },
  { op: "HomeTimeline", cfg: {}, build: () => wrap([adEntry(401), entry("tweet-402", tweetResult(402, { handle: "clipper", text: "watch this amazing clip of the storm rolling in", media: STD_VARIANTS })), cursor("cursor-bottom-1", "Bottom")]),
    check: async (p, s) => s.assert(await p.evaluate(() => ({ ids: [...document.querySelectorAll('article[data-testid="tweet"]')].map(a => a.dataset.tweetId), dl: !!document.querySelector("[data-xgate-dl-btn]") })), r => r.ids.join() === "402" && r.dl) },
  // 5-8 Search
  { op: "SearchTimeline", cfg: {}, build: () => wrap([{ entryId: "sq-I-t-501", content: { __typename: "TimelineTimelineItem" } }, adEntry(502), organic(503), cursor("cursor-bottom-1", "Bottom")]),
    check: async (p, s) => s.assert(await p.evaluate(() => [...document.querySelectorAll('article[data-testid="tweet"]')].map(a => a.dataset.tweetId)), ids => ids.join() === "503") },
  { op: "SearchTimeline", cfg: {}, build: () => wrap([slopEntry(601), organic(602)]),
    tap: { sel: ".xgate-collapsed-bar", expectMsg: "userFeedback", expectMsgField: ["action", "revealed_fp"] } },
  { op: "searchAdaptive", cfg: {}, build: () => ({ globalObjects: { tweets: {
      "701": { id_str: "701", full_text: "Follow for follow! RT for RT and like and retweet now", user_id_str: "u1" },
      "702": { id_str: "702", full_text: "a perfectly ordinary post about gardening and weather today", user_id_str: "u2" } },
      users: { u1: { screen_name: "grifter" }, u2: { screen_name: "alice" } } } }),
    check: async (p, s) => s.assert(await p.evaluate(() => ({ ids: [...document.querySelectorAll('article[data-testid="tweet"]')].map(a => a.dataset.tweetId), collapsed: !!document.querySelector(".xgate-collapsed-bar") })), r => r.ids.includes("702") && r.collapsed) },
  { op: "SearchTimeline", cfg: {}, build: () => wrap([
      entry("tweet-801", tweetResult(801, { handle: "grifter", text: "Never pay for months free — check if you qualify, save this now, thank me later" })),
      organic(802)]),
    check: async (p, s) => s.assert(await p.evaluate(() => ({ ids: [...document.querySelectorAll('article[data-testid="tweet"]')].map(a => a.dataset.tweetId), collapsed: !!document.querySelector(".xgate-collapsed-bar") })), r => r.ids.includes("802") && r.collapsed) },
  // 9-12 video pinning
  { op: "HomeTimeline", cfg: { videoQuality: "highest" }, build: () => wrap([entry("tweet-901", tweetResult(901, { handle: "clipper", text: "watch this amazing clip of the storm rolling in", media: HI_VARIANTS }))]),
    check: async (p, s) => s.assert(await p.evaluate(() => window.__filtered), f => { const v = variantsOf(f); return v.length === 1 && v[0].length === 1 && /3840x2160/.test(v[0][0].url); }) },
  { op: "HomeTimeline", cfg: { videoQuality: "hd720" }, build: () => wrap([entry("tweet-1001", tweetResult(1001, { handle: "clipper", text: "watch this amazing clip of the storm rolling in", media: HI_VARIANTS }))]),
    check: async (p, s) => s.assert(await p.evaluate(() => window.__filtered), f => { const v = variantsOf(f); return v.length === 1 && v[0].length === 1 && /1280x720/.test(v[0][0].url); }) },
  { op: "HomeTimeline", cfg: { videoQuality: "sd480" }, build: () => wrap([
      entry("tweet-1101", tweetResult(1101, { handle: "clipper", text: "watch this amazing clip of the storm rolling in", media: HI_VARIANTS })),
      entry("tweet-1102", tweetResult(1102, { handle: "rtuser", text: "RT @clipper: watch this amazing clip of the storm rolling in", rtInner: tweetResult(1103, { handle: "clipper", text: "watch this amazing clip of the storm rolling in", media: HI_VARIANTS }) }))]),
    check: async (p, s) => s.assert(await p.evaluate(() => window.__filtered), f => { const v = variantsOf(f); return v.length === 2 && v.every(set => set.length === 1 && /640x360/.test(set[0].url)); }) },
  { op: "HomeTimeline", cfg: { videoQuality: "auto" }, build: () => wrap([
      entry("tweet-1201", tweetResult(1201, { handle: "clipper", text: "watch this amazing clip of the storm rolling in", media: HLS_ONLY })),
      entry("tweet-1202", tweetResult(1202, { handle: "clipper", text: "watch this amazing clip of the storm rolling in", media: [...STD_VARIANTS, ...HLS_ONLY] }))]),
    check: async (p, s) => s.assert(await p.evaluate(() => window.__filtered), f => { const v = variantsOf(f); return v.length === 2 && v.some(set => set.length === 6 && set.some(x => x.content_type === "application/x-mpegURL")) && v.some(set => set.length === 1 && set[0].content_type === "application/x-mpegURL"); }) },
  // 13-16
  { op: "HomeLatestTimeline", cfg: {}, build: () => wrap([
      organic(1301, "alice", "oldest post about gardening and weather today", D("2026-01-01T10:00:00Z")),
      organic(1302, "bob", "newest post about gardening and weather today", D("2026-01-03T10:00:00Z")),
      organic(1303, "carol", "middle post about gardening and weather today", D("2026-01-02T10:00:00Z")),
      cursor("cursor-top-1", "Top"), cursor("cursor-bottom-1", "Bottom")]),
    check: async (p, s) => s.assert(await p.evaluate(() => [...document.querySelectorAll('article[data-testid="tweet"]')].map(a => a.dataset.tweetId)), ids => ids.join() === "1302,1303,1301") },
  { op: "TweetDetail", cfg: { hideReplies: true }, build: () => wrap([
      organic(1401),
      { entryId: "conversationthread-1402", content: { __typename: "TimelineTimelineModule", items: [
        { entryId: "conversationthread-x-tweet-1402", item: { entryId: "conversationthread-x-tweet-1402", content: { itemContent: { __typename: "TimelineTweet", tweet_results: { result: tweetResult(1402, { handle: "replier", text: "a reply inside the thread about gardening today", reply: true }) } } } } },
      ] } },
      entry("tweet-1403", tweetResult(1403, { handle: "replier", text: "a top level reply about gardening today", reply: true }))]),
    check: async (p, s) => s.assert(await p.evaluate(() => [...document.querySelectorAll('article[data-testid="tweet"]')].map(a => a.dataset.tweetId)), ids => ids.includes("1402") && !ids.includes("1403") && ids.includes("1401")) },
  { op: "HomeTimeline", cfg: { enabled: false }, build: () => wrap([adEntry(1501), entry("tweet-1502", tweetResult(1502, { handle: "clipper", text: "watch this amazing clip of the storm rolling in", media: STD_VARIANTS }))]),
    check: async (p, s) => s.assert(await p.evaluate(() => ({ n: document.querySelectorAll('article[data-testid="tweet"]').length, dl: document.querySelectorAll("[data-xgate-dl-btn]").length })), r => r.n === 2 && r.dl === 0) },
  { op: "HomeTimeline", cfg: {}, build: () => wrap(Array.from({ length: 200 }, (_, i) => organic(1600 + i, `user${i % 20}`, `stress post number ${i} about gardening and weather today`))),
    stress: true },
  // 17-32 adversarial / stress
  { op: "HomeTimeline", cfg: { videoQuality: "highest" }, build: () => wrap([entry("tweet-1701", tweetResult(1701, { handle: "clipper", text: "watch this amazing clip of the storm rolling in", media: HOSTILE_VARIANTS }))]),
    check: async (p, s) => s.assert(await p.evaluate(() => { const v = window.__xgate.videoMediaMap.get("1701"); return v ? v.url : ""; }), url => !url || /^https:\/\/video\.twimg\.com\//.test(url)) },
  { op: "HomeTimeline", cfg: {}, build: () => wrap(Array.from({ length: 500 }, (_, i) => organic(1800 + i, `user${i % 20}`, `dom storm post number ${i} about gardening and weather today`))),
    stress: { articles: 500, iters: 10, p95Limit: 1000 } },
  { op: "HomeTimeline", cfg: {}, build: () => wrap([adEntry(1901), organic(1902)]), xhrCycles: 5,
    check: async (p, s) => s.assert(await p.evaluate(() => [...document.querySelectorAll('article[data-testid="tweet"]')].map(a => a.dataset.tweetId)), ids => ids.join() === "1902") },
  { op: "HomeTimeline", cfg: {}, rawBody: '{"data": {"timeline": broken', waitLoadDone: true,
    check: async (p, s) => { s.assert(await p.evaluate(() => document.querySelectorAll('article[data-testid="tweet"]').length), n => n === 0);
      s.assert(await p.evaluate(() => { try { for (const x of [null, [], "x", 42, { data: { timeline: { instructions: [{ entries: "nope" }] } } }, { data: null }]) window.__xgate.filterGraphQLPayload(x, null, { url: "/i/api/graphql/abc/HomeTimeline" }); return true; } catch { return false; } }), ok => ok === true); } },
  { op: "HomeTimeline", cfg: { videoQuality: "hd720" }, build: () => wrap([entry("tweet-2101", tweetResult(2101, { handle: "quoter", text: "quoting this amazing clip of the storm rolling in today", quoteInner: tweetResult(2102, { handle: "clipper", text: "watch this amazing clip of the storm rolling in", media: HI_VARIANTS }) }))]),
    check: async (p, s) => s.assert(await p.evaluate(() => window.__filtered), f => { const v = variantsOf(f); return v.length === 1 && v[0].length === 1 && /1280x720/.test(v[0][0].url); }) },
  { op: "HomeTimeline", cfg: { videoQuality: "highest" }, build: () => wrap([entry("tweet-2201", tweetResult(2201, { handle: "clipper", text: "watch this amazing clip and gif of the storm rolling in", mediaList: [{ type: "video", video_info: { variants: STD_VARIANTS } }, { type: "animated_gif", video_info: { variants: [{ content_type: "video/mp4", url: "https://video.twimg.com/ext_tw_video/2/640x360.mp4?tag=12", bitrate: 9999999 }] } }] }))]),
    check: async (p, s) => s.assert(await p.evaluate(() => { const v = window.__xgate.videoMediaMap.get("2201"); return v ? { url: v.url, isGif: v.isGif } : null; }), v => !!v && v.isGif === false && /\/1\//.test(v.url)) },
  { op: "HomeTimeline", cfg: {}, build: () => wrap([cursor("cursor-top-1", "Top"), cursor("cursor-bottom-1", "Bottom")]), waitLoadDone: true, assertNoPageErrors: true,
    check: async (p, s) => s.assert(await p.evaluate(() => document.querySelectorAll('article[data-testid="tweet"]').length), n => n === 0) },
  { op: "searchAdaptive", cfg: {}, build: () => ({ globalObjects: { tweets: {
        "2401": { id_str: "2401", full_text: "a perfectly ordinary post about gardening and weather today", user_id_str: "u1" },
        "2402": { id_str: "2402", full_text: "another perfectly ordinary post about gardening today", user_id_str: "uMissing" },
        "2403": { id_str: "2403", user_id_str: "u1" } },
      users: { u1: { screen_name: "alice" } } } }),
    check: async (p, s) => s.assert(await p.evaluate(() => [...document.querySelectorAll('article[data-testid="tweet"]')].map(a => a.dataset.tweetId)), ids => ids.includes("2401") && ids.includes("2402") && !ids.includes("2403")) },
  { op: "HomeTimeline", cfg: { enabled: false }, build: () => wrap([adEntry(2501), slopEntry(2502), entry("tweet-2503", tweetResult(2503, { handle: "clipper", text: "watch this amazing clip of the storm rolling in", media: STD_VARIANTS }))]),
    check: async (p, s) => s.assert(await p.evaluate(() => ({ ids: [...document.querySelectorAll('article[data-testid="tweet"]')].map(a => a.dataset.tweetId), dl: document.querySelectorAll("[data-xgate-dl-btn]").length, collapsed: document.querySelectorAll(".xgate-collapsed-bar").length })), r => r.ids.join() === "2501,2502,2503" && r.dl === 0 && r.collapsed === 0) },
  { op: "HomeTimeline", cfg: {}, build: () => wrap([organic(2601)]),
    check: async (p, s) => s.assert(await p.evaluate(() => { for (let i = 0; i < 20; i++) window.__xgateUpdateConfig({ enabled: i % 2 === 0 }); window.__xgateUpdateConfig({ enabled: true }); window.__xgate.annotateArticles(); return { enabled: window.__xgate.getConfig().enabled, articles: document.querySelectorAll('article[data-testid="tweet"]').length }; }), r => r.enabled === true && r.articles === 1) },
  { op: "HomeTimeline", cfg: {}, build: () => wrap([organic(2701, "alice", "x".repeat(100000) + " gardening and weather today")]),
    check: async (p, s) => s.assert(await p.evaluate(() => { const o = { data: { timeline: { instructions: [{ entries: [] }] } } }; o.self = o; try { window.__xgate.filterGraphQLPayload(o, null, { url: "/i/api/graphql/abc/HomeTimeline" }); return document.querySelectorAll('article[data-testid="tweet"]').length === 1; } catch { return false; } }), ok => ok === true) },
  { op: "HomeTimeline", cfg: {}, build: () => wrap([organic(2801, "alice", "<script>alert(1)</script><img src=x onerror=alert(2)> gardening and weather today")]),
    check: async (p, s) => s.assert(await p.evaluate(() => ({ scripts: document.querySelectorAll("script").length, imgs: document.querySelectorAll("img").length, txt: document.querySelector('[data-testid="tweetText"]')?.textContent || "" })), r => r.scripts === 1 && r.imgs === 0 && r.txt.includes("<script>alert(1)</script>")) },
  { op: "HomeTimeline", cfg: { mutedHandles: ["grifter"] }, build: () => wrap([organic(2901, "grifter"), organic(2902, "alice")]),
    check: async (p, s) => s.assert(await p.evaluate(() => [...document.querySelectorAll('article[data-testid="tweet"]')].map(a => a.dataset.tweetId)), ids => ids.join() === "2902") },
  { op: "HomeTimeline", cfg: { videoQuality: "sd480" }, build: () => wrap([entry("tweet-3001", tweetResult(3001, { handle: "clipper", text: "watch this amazing clip of the storm rolling in", media: [V("3840x2160", 12000000), V("1920x1080", 8000000)] }))]),
    check: async (p, s) => s.assert(await p.evaluate(() => window.__filtered), f => { const v = variantsOf(f); return v.length === 1 && v[0].length === 1 && /1920x1080/.test(v[0][0].url); }) },
  { op: "HomeLatestTimeline", cfg: {}, build: () => wrap([cursor("cursor-bottom-1", "Bottom"), organic(3101, "alice", "oldest post about gardening and weather today", D("2026-01-01T10:00:00Z")), cursor("cursor-top-1", "Top"), organic(3102, "bob", "newest post about gardening and weather today", D("2026-01-03T10:00:00Z"))]),
    check: async (p, s) => s.assert(await p.evaluate(() => [...document.querySelectorAll('article[data-testid="tweet"]')].map(a => a.dataset.tweetId)), ids => ids.join() === "3102,3101") },
  { op: "HomeTimeline", cfg: {}, build: () => wrap([adEntry(3201), organic(3202)]), fetchStorm: 10,
    check: async (p, s) => s.assert(await p.evaluate(() => [...document.querySelectorAll('article[data-testid="tweet"]')].map(a => a.dataset.tweetId)), ids => ids.join() === "3202") },
];

/* ---------- fixture page: fetch (or XHR for lane 7) -> render articles ---------- */
const PAGE = `<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"></head>
<body><div id="feed"></div><script>
window.__messages=[]; window.__articleClicks=0;
function collectTweets(node, out){
  if(Array.isArray(node)) node.forEach(n=>collectTweets(n,out));
  else if(node && typeof node==='object'){
    const r=node.tweet_results && node.tweet_results.result;
    if(r && r.legacy && typeof r.legacy.full_text==='string') out.push({entryId:node.entryId||'', result:r});
    else if(typeof node.full_text==='string' && node.id_str) out.push({entryId:'', result:{rest_id:node.id_str, legacy:node}});
    Object.values(node).forEach(v=>collectTweets(v,out));
  }
}
function render(filtered){
  window.__filtered=filtered;
  const tweets=[]; collectTweets(filtered, tweets);
  console.log('RENDER tweets='+tweets.length);
  const feed=document.getElementById('feed'); feed.innerHTML='';
  for(const t of tweets){
    const r=t.result, leg=r.legacy||{};
    const handle=(r.core&&r.core.user_results&&r.core.user_results.result&&r.core.user_results.result.core&&r.core.user_results.result.core.screen_name)||'unknown';
    const id=String(r.rest_id||leg.id_str||'');
    const art=document.createElement('article'); art.dataset.testid='tweet'; art.dataset.tweetId=id;
    art.innerHTML='<div data-testid="User-Name"><a href="/'+handle+'/status/'+id+'">'+handle+'</a></div>'
      +'<a href="/'+handle+'/status/'+id+'"><time datetime="x"></time></a>'
      +'<div data-testid="tweetText">'+leg.full_text.replace(/</g,'&lt;')+'</div>'
      +'<div style="position:relative"><button data-testid="caret">v</button></div>';
    art.addEventListener('click',()=>{window.__articleClicks++});
    feed.appendChild(art);
  }
}
(async()=>{
  const lane=new URLSearchParams(location.search).get('lane');
  const useXhr=lane==='7'||lane==='19';
  const url='/i/api/graphql/abc/'+(new URLSearchParams(location.search).get('op')||'HomeTimeline')+'?lane='+lane;
  try{
    if(useXhr){ const xhr=new XMLHttpRequest(); xhr.open('GET',url); xhr.onload=()=>{ try{render(JSON.parse(xhr.responseText))}catch(e){} window.__loadDone=true; }; xhr.onerror=()=>{window.__loadDone=true;}; xhr.send(); }
    else { const res=await fetch(url); render(await res.json()); }
  }catch(e){}
  window.__loadDone=true;
})();
</script></body></html>`;

/* ---------- HTTP fixture server ---------- */
const server = createServer((req, res) => {
  const u = new URL(req.url, "http://127.0.0.1");
  if (u.pathname === "/") { res.writeHead(200, { "content-type": "text/html" }); res.end(PAGE); return; }
  const m = u.pathname.match(/^\/i\/api\/graphql\/[^/]+\/(\w+)/);
  if (m) {
    const lane = Number(u.searchParams.get("lane")) - 1;
    const spec = LANES[lane];
    if (spec?.rawBody) { res.writeHead(200, { "content-type": "application/json" }); res.end(spec.rawBody); return; }
    const payload = spec ? spec.build() : {};
    res.writeHead(200, { "content-type": "application/json" }); res.end(JSON.stringify(payload)); return;
  }
  if (u.pathname === "/i/api/2/search/adaptive.json") { const lane = Number(u.searchParams.get("lane")) - 1; res.writeHead(200, { "content-type": "application/json" }); res.end(JSON.stringify(LANES[lane]?.build() || {})); return; }
  if (u.pathname === "/i/api/1.1/jot/client_event.json") { res.writeHead(200, { "content-type": "application/json" }); res.end("{}"); return; }
  res.writeHead(404); res.end("{}");
});
await new Promise(r => server.listen(0, "127.0.0.1", r));
const base = `http://127.0.0.1:${server.address().port}`;
const memBefore = process.memoryUsage().rss / 1048576;

async function runLane(browser, idx) {
  const laneNo = idx + 1, spec = LANES[idx];
  const t0 = Date.now();
  const ctx = await browser.newContext({ ...devices["iPhone 15 Pro"], viewport: { width: 393, height: 852 } });
  const page = await ctx.newPage();
  const fails = [];
  const assert = (val, fn) => { try { if (!fn(val)) fails.push(`assert failed: ${JSON.stringify(val).slice(0, 200)}`); } catch (e) { fails.push(`assert error: ${e.message}`); } };
  await ctx.addInitScript((cfg) => {
    window.__XGATE_CONFIG__ = cfg;
    window.webkit = { messageHandlers: { xGate: { postMessage: (m) => window.__messages.push(m) } } };
  }, spec.cfg);
  await ctx.addInitScript(FILTER);
  const pageErrors = [];
  try {
    const pageOp = spec.op === "searchAdaptive" ? "SearchTimeline" : spec.op;
  page.on("pageerror", e => { pageErrors.push(e.message); console.log(`  lane${laneNo} PAGEERROR`, e.message); });
  page.on("console", m => { if (m.text().startsWith("RENDER")) console.log(`  lane${laneNo}`, m.text()); });
  await page.goto(`${base}/?lane=${laneNo}&op=${pageOp}`, { waitUntil: "load" });
    if (spec.waitLoadDone) await page.waitForFunction(() => window.__loadDone === true, null, { timeout: 15000 });
    else await page.waitForFunction(() => document.querySelectorAll('article[data-testid="tweet"]').length > 0 || window.__filtered, null, { timeout: 15000 });
    await page.waitForTimeout(400); // MutationObserver (100ms) annotates / collapses
    if (spec.assertNoPageErrors) assert(pageErrors, errs => errs.length === 0);
    if (spec.xhrCycles) {
      const cyc = await page.evaluate(async (n) => { const out = []; for (let i = 0; i < n; i++) { const st = await new Promise(res => { const x = new XMLHttpRequest(); x.open("GET", location.pathname + "?lane=" + new URLSearchParams(location.search).get("lane") + "&op=" + new URLSearchParams(location.search).get("op")); x.onload = () => res(x.status); x.onerror = () => res(0); x.send(); }); out.push(st); try { JSON.parse(await (await fetch("/i/api/graphql/abc/HomeTimeline?lane=19")).text()); } catch {} } return out; }, spec.xhrCycles);
      assert(cyc, r => r.length === spec.xhrCycles && r.every(s => s >= 200 && s < 300));
    }
    if (spec.fetchStorm) {
      const storm = await page.evaluate(async (n) => { const rs = await Promise.all(Array.from({ length: n }, async () => { const r = await fetch("/i/api/graphql/abc/HomeTimeline?lane=32"); const j = await r.json(); const entries = j?.data?.timeline?.instructions?.[0]?.entries || []; return { ok: r.ok, entries: entries.length, ids: entries.map(e => e.entryId) }; })); return rs; }, spec.fetchStorm);
      // patched fetch already filters: every storm response must arrive ad-free (only tweet-3202)
      assert(storm, r => r.length === spec.fetchStorm && r.every(x => x.ok && x.entries === 1 && x.ids[0] === "tweet-3202"));
    }
    if (spec.stress) {
      const cfg = spec.stress === true ? { articles: 200, iters: 20, p95Limit: 500 } : spec.stress;
      const timing = await page.evaluate(async (cfg) => {
        const payload = await (await fetch("/i/api/graphql/abc/HomeTimeline?lane=" + cfg.laneNo)).json().catch(() => null);
        const times = [];
        for (let i = 0; i < cfg.iters; i++) { const s = performance.now(); window.__xgate.filterGraphQLPayload(JSON.parse(JSON.stringify(payload)), null, { url: "/i/api/graphql/abc/HomeTimeline" }); times.push(performance.now() - s); }
        times.sort((a, b) => a - b);
        const domStart = performance.now(); window.__xgate.annotateArticles(); const domMs = performance.now() - domStart;
        return { p50: times[Math.floor(cfg.iters / 2)], p95: times[Math.min(cfg.iters - 1, Math.floor(cfg.iters * 0.95))], max: times[cfg.iters - 1], domMs, articles: document.querySelectorAll('article[data-testid="tweet"]').length };
      }, { ...cfg, laneNo });
      console.log(`  lane${laneNo} timing: p50=${timing.p50.toFixed(2)}ms p95=${timing.p95.toFixed(2)}ms max=${timing.max.toFixed(2)}ms domAnnotate=${timing.domMs.toFixed(2)}ms articles=${timing.articles}`);
      assert(timing, r => r.articles === cfg.articles && r.p95 < cfg.p95Limit);
    } else if (spec.tap) {
      const el = page.locator(spec.tap.sel).first();
      await el.waitFor({ state: "visible", timeout: 10000 });
      const box = await el.boundingBox(); if (!box) throw new Error(`no box for ${spec.tap.sel}`);
      const before = await page.evaluate(() => window.__articleClicks);
      await page.touchscreen.tap(box.x + box.width / 2, box.y + box.height / 2);
      await page.waitForTimeout(300);
      const msgs = await page.evaluate(() => window.__messages);
      const hit = msgs.find(m => m.type === spec.tap.expectMsg && (!spec.tap.expectMsgField || m[spec.tap.expectMsgField[0]] === spec.tap.expectMsgField[1]));
      assert(hit, () => !!hit);
      if (spec.tap.expectNoArticleClick) {
        const after = await page.evaluate(() => window.__articleClicks);
        assert(after, a => a === before);
      }
    } else if (spec.check) {
      await spec.check(page, { assert });
    }
    // jot telemetry stub check on every lane (fetch intercepted)
    await page.evaluate(async () => { await fetch("/i/api/1.1/jot/client_event.json", { method: "POST", body: "{}" }); });
    await page.waitForTimeout(100);
    const jotInfo = await page.evaluate(() => ({ jot: window.__messages.some(m => m.type === "blocked" && m.reason === "telemetry"), msgs: window.__messages.map(m => m.type + ":" + (m.reason || "")).slice(0, 6) }));
    // enabled:false bypasses every stub, including telemetry (filter gates on enabled !== false)
    if (spec.cfg.enabled !== false) assert(jotInfo, r => r.jot);
  } catch (e) { fails.push(`exception: ${e.message}`); }
  await ctx.close();
  return { lane: laneNo, op: spec.op, pass: fails.length === 0, fails, ms: Date.now() - t0 };
}

const browser = await webkit.launch();
const t0 = Date.now();
const only = process.env.ONLY ? [Number(process.env.ONLY) - 1] : LANES.map((_, i) => i);
const results = await Promise.all(only.map(i => runLane(browser, i)));
await browser.close();
server.close();
const wall = ((Date.now() - t0) / 1000).toFixed(1);
const memAfter = process.memoryUsage().rss / 1048576;
console.log("\n=== 32-parallel WebKit iPhone scale report ===");
for (const r of results) console.log(`Lane ${String(r.lane).padStart(2)} ${r.op.padEnd(20)} ${r.pass ? "PASS" : "FAIL"} ${r.ms}ms${r.fails.length ? " — " + r.fails.join("; ") : ""}`);
console.log(`Summary: ${results.filter(r => r.pass).length}/${results.length} PASS | wall ${wall}s | node RSS ${memBefore.toFixed(0)}MB -> ${memAfter.toFixed(0)}MB | peak RSS delta ${(memAfter - memBefore).toFixed(0)}MB | filter: ${filterPath}`);
process.exit(results.every(r => r.pass) ? 0 : 1);