/* XGate filter v2 — injected at documentStart. Pure functions exported for
 * Node tests via globalThis.__XGATE_TEST_EXPORT__ / module.exports. */
(function () {
  "use strict";
  var DEFAULT_CONFIG = { enabled: true, stripAds: true, stripClutter: true, stripTelemetry: true, cleanLinks: true, defaultFollowing: false, chronologicalFollowing: true, hideReposts: false, hideQuotes: false, hideReplies: false, hideBlueCheckReplies: false, hideBlueCheckSlop: false, hideParodyAccounts: true, hideVanityMetrics: false, hideGrokAndPremium: true, heuristicSlopEnabled: true, heuristicSlopThreshold: 60, slopAction: "collapse", mutedRules: [], mutedKeywords: [], mutedHandles: [], vipHandles: [], extraBlockedURLs: [], extraCosmeticCSS: [], extraMutedHandles: [], extraMutedKeywords: [], hiddenTweetIds: [], showInFeedQuickBlock: true, videoQuality: "auto", showVideoDownloadButton: true, pinnedLists: [], activePinnedListId: null };
  function isPageHidden() { return Boolean(typeof document !== "undefined" && document.hidden === true); }
  function isObj(v) { return v !== null && typeof v === "object"; }
  function finiteNum(v) {
    if (typeof v === "number") return isFinite(v) ? v : null;
    if (typeof v === "string" && v.trim() !== "") { var n = Number(v); return isFinite(n) ? n : null; }
    return null;
  }
  function unwrapTweetResult(obj) {
    var cur = obj;
    while (isObj(cur) && cur.__typename === "TweetWithVisibilityResults" && isObj(cur.tweet)) cur = cur.tweet;
    return cur;
  }
  function parseUser(user) {
    var u = isObj(user) ? user : {};
    var core = isObj(u.core) ? u.core : null;
    var leg = isObj(u.legacy) ? u.legacy : null;
    var bioSrc = isObj(u.profile_bio) ? u.profile_bio : null;
    return {
      handle: String((core && core.screen_name) || (leg && leg.screen_name) || u.screen_name || ""),
      name: String((core && core.name) || (leg && leg.name) || u.name || ""),
      bio: String((bioSrc && bioSrc.description) || (leg && leg.description) || (core && core.description) || u.description || ""),
      followers: Number((isObj(u.relationship_counts) && u.relationship_counts.followers != null ? u.relationship_counts.followers : (leg ? leg.followers_count : undefined)) ?? 0) || 0,
      avatar: String((isObj(u.avatar) && u.avatar.image_url) || (leg && leg.profile_image_url_https) || u.profile_image_url_https || ""),
      verified: Boolean(u.is_blue_verified === true || u.is_blue_verified || (leg && leg.verified) || (core && core.is_blue_verified) || (isObj(u.verification) && (u.verification.is_blue_verified === true || u.verification.verified === true)) || (isObj(u.verification_info) && u.verification_info.is_blue_verified === true))
    };
  }
  function getConfig(override) {
    var base = {};
    var w = typeof window !== "undefined" ? window : undefined;
    if (w && isObj(w.__XGATE_CONFIG__)) base = w.__XGATE_CONFIG__;
    var cfg = {};
    Object.keys(DEFAULT_CONFIG).forEach(function (k) { cfg[k] = base[k] !== undefined ? base[k] : DEFAULT_CONFIG[k]; });
    if (override) Object.keys(override).forEach(function (k) { cfg[k] = override[k]; });
    return cfg;
  }
  function asList(v) {
    if (Array.isArray(v)) return v.map(function (x) { return String(x); });
    if (typeof v === "string") return v.split(/[\s,]+/).filter(Boolean);
    return [];
  }
  /* ---------- folding / whole-word (YCore MuteEngine port) ---------- */
  function foldText(s) { return String(s == null ? "" : s).normalize("NFKD").replace(/[\u0300-\u036f]/g, "").toLowerCase(); }
  function stripZeroWidth(s) { return String(s == null ? "" : s).replace(/[\u200B-\u200D\uFEFF]/g, ""); }
  function zeroWidthToSpace(s) { return String(s == null ? "" : s).replace(/[\u200B-\u200D\uFEFF]/g, " "); }
  function isWordChar(ch) { return /[\p{L}\p{N}_]/u.test(ch); }
  function groundFaces(text) {
    var stripped = foldText(stripZeroWidth(text));
    var spaced = foldText(zeroWidthToSpace(text));
    var collapsed = "", pendingGap = false;
    for (var i = 0; i < spaced.length; i++) {
      var ch = spaced[i];
      if (isWordChar(ch)) { if (pendingGap && collapsed) collapsed += " "; pendingGap = false; collapsed += ch; }
      else pendingGap = true;
    }
    return { stripped: stripped, spaced: spaced, collapsed: collapsed };
  }
  function scanWholeWord(hay, needle) {
    if (!needle || hay.length < needle.length) return false;
    for (var start = 0; start <= hay.length - needle.length; start++) {
      if (hay.substr(start, needle.length) !== needle) continue;
      var beforeOK = start === 0 || !isWordChar(hay[start - 1]);
      var afterOK = start + needle.length === hay.length || !isWordChar(hay[start + needle.length]);
      if (beforeOK && afterOK) return true;
    }
    return false;
  }
  function containsWholeWord(text, word) {
    var needle = foldText(stripZeroWidth(word));
    if (!needle) return false;
    var g = groundFaces(text);
    if (scanWholeWord(g.stripped, needle) || scanWholeWord(g.spaced, needle)) return true;
    var hasSep = Array.prototype.some.call(needle, function (c) { return !isWordChar(c); });
    return hasSep && scanWholeWord(g.collapsed, needle);
  }
  function containsPhrase(text, phrase) {
    var needle = foldText(stripZeroWidth(phrase));
    if (!needle) return false;
    var g = groundFaces(text);
    return g.stripped.indexOf(needle) >= 0 || g.spaced.indexOf(needle) >= 0 || g.collapsed.indexOf(needle) >= 0;
  }
  function isValidRegex(pattern) {
    if (typeof pattern !== "string" || !pattern || pattern.length > 120) return false;
    if (/\([^)]*[+*][^)]*\)[+*?]/.test(pattern)) return false;
    try { var re = new RegExp(pattern, "i"); } catch (_) { return false; }
    return !re.test("");
  }
  function normHandle(h) { return foldText(stripZeroWidth(String(h == null ? "" : h).replace(/^@+/, ""))); }
  function ruleActive(r, now) {
    if (!isObj(r) || r.enabled === false) return false;
    if (r.expiresAtMs != null && now >= r.expiresAtMs) return false;
    return true;
  }
  function isMuted(text, screenName, cfgOrRules) {
    var cfg = isObj(cfgOrRules) && !Array.isArray(cfgOrRules) ? cfgOrRules : { mutedRules: cfgOrRules };
    if (isVIP(screenName, cfg)) return false;
    var now = Date.now();
    var rules = Array.isArray(cfg.mutedRules) ? cfg.mutedRules : [];
    var i, r;
    for (i = 0; i < rules.length; i++) {
      r = rules[i]; if (!ruleActive(r, now)) continue;
      var kind = String(r.kind || "phrase").toLowerCase();
      var scope = kind === "author" ? "author" : String(r.scope || "text").toLowerCase();
      if (scope === "author") {
        if (kind === "regex") { if (!isValidRegex(r.pattern)) continue; if (new RegExp(r.pattern, "i").test(foldText(stripZeroWidth(screenName || "")))) return true; }
        else if (kind === "phrase") { if (normHandle(r.pattern) && normHandle(screenName).indexOf(normHandle(r.pattern)) >= 0) return true; }
        else if (normHandle(r.pattern) && normHandle(screenName) === normHandle(r.pattern)) return true; // word / author exact
      } else {
        if (kind === "regex") { if (!isValidRegex(r.pattern)) continue; if (new RegExp(r.pattern, "i").test(stripZeroWidth(text || ""))) return true; }
        else if (kind === "word") { if (containsWholeWord(text || "", r.pattern)) return true; }
        else if (containsPhrase(text || "", r.pattern)) return true; // phrase
      }
    }
    // flat backward-compat: keywords (phrase if multi-word else word), handles exact
    var kws = asList(cfg.mutedKeywords).concat(asList(cfg.extraMutedKeywords)).filter(Boolean);
    for (i = 0; i < kws.length; i++) {
      if (/\s/.test(kws[i].trim())) { if (containsPhrase(text || "", kws[i])) return true; }
      else if (containsWholeWord(text || "", kws[i])) return true;
    }
    var handles = asList(cfg.mutedHandles).concat(asList(cfg.extraMutedHandles)).map(normHandle).filter(Boolean);
    if (handles.indexOf(normHandle(screenName)) >= 0) return true;
    return false;
  }
  var MuteEngine = { isMuted: isMuted, containsWholeWord: containsWholeWord, isValidRegex: isValidRegex, fold: foldText, foldText: foldText };
  function isVIP(handle, cfg) {
    if (!handle) return false;
    var vips = asList(cfg && cfg.vipHandles).map(normHandle).filter(Boolean);
    return vips.indexOf(normHandle(handle)) >= 0;
  }
  /* ---------- entries ---------- */
  function entryIdOf(e) { if (!isObj(e)) return ""; return String(e.entryId || e.entry_id || ""); }
  function isCursorEntry(e) {
    var id = entryIdOf(e).toLowerCase();
    if (id === "cursor" || id.indexOf("cursor-") === 0) return true;
    var c = e && e.content;
    if (isObj(c)) {
      if (c.entryType === "TimelineTimelineCursor" || c.__typename === "TimelineTimelineCursor") return true;
      if (c.cursorType !== undefined && c.cursorType !== null) return true;
      if (String(c.entryType || "").toLowerCase().indexOf("cursor") >= 0) return true;
    }
    return false;
  }
  function cursorKind(e) {
    var id = entryIdOf(e).toLowerCase();
    if (id.indexOf("cursor-top") === 0) return "top";
    if (id.indexOf("cursor-bottom") === 0) return "bottom";
    var c = e && e.content;
    if (isObj(c) && String(c.cursorType || "").toLowerCase() === "top") return "top";
    if (isObj(c) && String(c.cursorType || "").toLowerCase() === "bottom") return "bottom";
    return "";
  }
  function hasAdMarker(node, depth) {
    if (!isObj(node) || depth > 12) return false;
    var keys = Object.keys(node);
    for (var i = 0; i < keys.length; i++) {
      var k = keys[i], v = node[k];
      if (k === "items" || k === "moduleItems") continue;
      if (k === "promotedMetadata" || k === "promoted_metadata" || k === "prerollMetadata" || k === "preroll_metadata") { if (v !== null && v !== undefined) return true; }
      if (k === "promotion" && isObj(v) && Object.keys(v).length) return true;
      if (isObj(v) && hasAdMarker(v, depth + 1)) return true;
    }
    return false;
  }
  function isPromotedEntry(e, cfg) {
    if (!isObj(e)) return false;
    var id = entryIdOf(e).toLowerCase();
    if (id.indexOf("promoted-") === 0 || id.indexOf("promoted-") >= 0) return true;
    var c = e.content;
    if (isObj(c)) { var ec = String(c.entryContent || c.entryType || "").toLowerCase(); if (ec.indexOf("promoted") >= 0) return true; }
    return hasAdMarker(e, 0);
  }
  var CLUTTER_PREFIXES = ["who-to-follow-", "who-to-subscribe-", "who-to-connect-", "prompts-", "messageprompt-", "inline-prompt-", "topics-", "super-followers-", "timelinetrend-", "timeline-trend-", "timelineeventsummary-", "timeline-event-summary-", "timelinecommunity-", "timeline-community-", "sq-i-t-"];
  function isClutterEntry(e, cfg) {
    if (!isObj(e)) return false;
    var id = entryIdOf(e).toLowerCase();
    if (id.indexOf("conversationthread-") === 0 || id.indexOf("home-conversation-") === 0) return false;
    for (var i = 0; i < CLUTTER_PREFIXES.length; i++) if (id.indexOf(CLUTTER_PREFIXES[i]) === 0) return true;
    if (id.indexOf("sq-i-t-") >= 0) return true;
    if (id.indexOf("prompt") >= 0) return true;
    var c = e.content;
    if (isObj(c)) {
      var ic = isObj(c.itemContent) ? c.itemContent : null;
      if (ic && (ic.__typename === "TimelinePrompt" || ic.__typename === "TimelineMessagePrompt" || ic.__typename === "TimelineTrend" || ic.__typename === "TimelineEventSummary" || ic.__typename === "TimelineCommunity")) return true;
      if (["TimelinePrompt", "TimelineMessagePrompt", "TimelineTrend", "TimelineEventSummary", "TimelineCommunity"].indexOf(c.__typename) >= 0) return true;
      if (id.indexOf("module-") === 0 && (c.__typename === "TimelinePrompt" || c.__typename === "TimelineMessagePrompt")) return true;
      var et = String(c.entryType || "").toLowerCase();
      if (et.indexOf("trend") >= 0 || et.indexOf("eventsummary") >= 0 || et.indexOf("community") >= 0) return true;
    }
    return false;
  }
  function findTweetResult(node, depth) {
    if (!isObj(node) || depth > 10) return null;
    if (isObj(node.tweet_results) && isObj(node.tweet_results.result)) return unwrapTweetResult(node.tweet_results.result);
    var keys = Object.keys(node);
    for (var i = 0; i < keys.length; i++) {
      if (keys[i] === "retweeted_status_result" || keys[i] === "quoted_status_result") continue;
      var r = findTweetResult(node[keys[i]], depth + 1);
      if (r) return r;
    }
    return null;
  }
  function hasCommunityNoteIn(node, depth) {
    if (!isObj(node) || depth > 4) return false;
    var keys = Object.keys(node);
    for (var i = 0; i < keys.length; i++) {
      var k = keys[i].toLowerCase();
      if (k === "communitynote" || k === "community_note" || k === "birdwatch_pivot" || k === "birdwatchpivot") {
        var v = node[keys[i]]; if (v !== null && v !== undefined && !(Array.isArray(v) && !v.length)) return true;
      }
      if (isObj(node[keys[i]]) && hasCommunityNoteIn(node[keys[i]], depth + 1)) return true;
    }
    return false;
  }
  function collectLabels(node, out, depth) {
    if (!isObj(node) || depth > 3) return;
    Object.keys(node).forEach(function (k) {
      var lk = k.toLowerCase();
      if ((lk.indexOf("label") >= 0 || lk.indexOf("affiliate") >= 0 || lk.indexOf("parody") >= 0) && typeof node[k] === "string") out.push(node[k]);
      else if (isObj(node[k])) collectLabels(node[k], out, depth + 1);
    });
  }
  function noteTweetText(obj) {
    if (!isObj(obj)) return "";
    var leg = isObj(obj.legacy) ? obj.legacy : null;
    var nr = isObj(obj.note_tweet_results) ? obj.note_tweet_results : (leg && isObj(leg.note_tweet_results) ? leg.note_tweet_results : null);
    if (isObj(nr) && isObj(nr.result) && typeof nr.result.text === "string" && nr.result.text) return nr.result.text;
    var nt = isObj(obj.note_tweet) ? obj.note_tweet : (leg && isObj(leg.note_tweet) ? leg.note_tweet : null);
    if (!isObj(nt)) return "";
    if (typeof nt.text === "string" && nt.text) return nt.text;
    if (isObj(nt.note_tweet_results) && isObj(nt.note_tweet_results.result)) return String(nt.note_tweet_results.result.text || "");
    return "";
  }
  function unwrapNestedResult(w) {
    if (!isObj(w)) return null;
    var r = isObj(w.result) ? unwrapTweetResult(w.result) : (w.rest_id || w.legacy || w.full_text || w.text ? unwrapTweetResult(w) : null);
    return isObj(r) ? r : null;
  }
  function quotedResultOf(obj) {
    if (!isObj(obj)) return null;
    var leg = isObj(obj.legacy) ? obj.legacy : null;
    var keys = ["quoted_status_result", "quoted_tweet_results", "nested_quoted_tweet_results"];
    for (var s = 0; s < 2; s++) {
      var src = s === 0 ? obj : leg;
      if (!isObj(src)) continue;
      for (var i = 0; i < keys.length; i++) {
        var r = unwrapNestedResult(src[keys[i]]);
        if (r) return r;
      }
    }
    return null;
  }
  function retweetedResultOf(obj) {
    if (!isObj(obj)) return null;
    var leg = isObj(obj.legacy) ? obj.legacy : null;
    var keys = ["retweeted_tweet_results", "retweeted_status_results", "retweeted_status_result"];
    for (var s = 0; s < 2; s++) {
      var src = s === 0 ? obj : leg;
      if (!isObj(src)) continue;
      for (var i = 0; i < keys.length; i++) {
        var r = unwrapNestedResult(src[keys[i]]);
        if (r) return r;
      }
    }
    return null;
  }
  function meaningfulTextLength(text) {
    return String(text == null ? "" : text).replace(/(\s*https:\/\/t\.co\/\S+)+\s*$/, "").trim().length;
  }
  function isOnlyTcoLinks(text) {
    var t = String(text == null ? "" : text).trim();
    return !!t && /^https:\/\/t\.co\/\S+(\s+https:\/\/t\.co\/\S+)*$/.test(t);
  }
  function innerHandleOf(obj) {
    if (!isObj(obj)) return "";
    var u = (isObj(obj.core) && isObj(obj.core.user_results) && isObj(obj.core.user_results.result)) ? obj.core.user_results.result : (isObj(obj.user_results) && isObj(obj.user_results.result) ? obj.user_results.result : null);
    if (!u) return "";
    return String((isObj(u.core) && u.core.screen_name) || (isObj(u.legacy) && u.legacy.screen_name) || u.screen_name || "");
  }
  function extractTweetText(obj, legacy, depth) {
    var d = depth || 0;
    var leg = isObj(legacy) ? legacy : (isObj(obj) && isObj(obj.legacy) ? obj.legacy : {});
    var det = isObj(obj) && isObj(obj.details) ? obj.details : null;
    var article = isObj(obj) && isObj(obj.article) && isObj(obj.article.article_results) && isObj(obj.article.article_results.result) ? obj.article.article_results.result : null;
    var text = String((leg && leg.full_text) || (det && det.full_text) || (obj && obj.full_text) || (obj && obj.text) || (obj && obj.tweet_text) || (isObj(obj && obj.rich_text) && obj.rich_text.text) || (article && (article.title || article.preview_text)) || "");
    var nt = noteTweetText(obj);
    if (nt && (!text || isOnlyTcoLinks(text) || meaningfulTextLength(nt) > meaningfulTextLength(text))) text = nt;
    if ((!text || isOnlyTcoLinks(text) || (/^RT @/.test(text) && /…$/.test(text))) && d <= 2) {
      var rt = retweetedResultOf(obj);
      if (rt) {
        var inner = extractTweetText(rt, isObj(rt.legacy) ? rt.legacy : null, d + 1);
        if (inner) {
          var rtPrefix = /^(RT @[^\s:]+:\s*)/.exec(text);
          var prefix = rtPrefix ? rtPrefix[1] : (innerHandleOf(rt) ? "RT @" + innerHandleOf(rt) + ": " : "");
          text = prefix + inner;
        }
      }
    }
    if ((!text || isOnlyTcoLinks(text)) && d <= 2) {
      var quoted = quotedResultOf(obj);
      if (quoted) { var qt = extractTweetText(quoted, isObj(quoted.legacy) ? quoted.legacy : null, d + 1); if (qt) return qt; }
    }
    return text;
  }
  function extractTweet(e) {
    var r = unwrapTweetResult(findTweetResult(e, 0));
    if (!r) return null;
    var legacy = isObj(r.legacy) ? r.legacy : {};
    var counts = isObj(r.counts) ? r.counts : {};
    var det = isObj(r.details) ? r.details : {};
    var text = extractTweetText(r, legacy);
    var user = null;
    if (isObj(r.core) && isObj(r.core.user_results) && isObj(r.core.user_results.result)) user = r.core.user_results.result;
    if (!user && isObj(r.user_results) && isObj(r.user_results.result)) user = r.user_results.result;
    var pu = parseUser(user);
    var handle = pu.handle, displayName = pu.name, bio = pu.bio;
    var isBlue = r.is_blue_verified === true || pu.verified || (isObj(r.core) && r.core.is_blue_verified === true) || (isObj(r.verification) && r.verification.is_blue_verified === true);
    var isRetweet = legacy.retweeted_status_result != null || r.retweeted_status_result != null || legacy.retweeted_status_results != null || r.retweeted_status_results != null || r.retweeted_tweet_results != null || legacy.retweeted_tweet_results != null || /^RT @/.test(text);
    var isReply = legacy.in_reply_to_status_id_str != null || legacy.in_reply_to_status_id != null || r.in_reply_to_status_id_str != null || det.in_reply_to_status_id_str != null || det.in_reply_to_status_id != null || det.in_reply_to_user_id_str != null || r.in_reply_to_status_id != null || r.reply_to != null;
    var isQuote = legacy.quoted_status_result != null || r.quoted_status_result != null || legacy.quoted_status_id_str != null || r.quoted_status_id_str != null || r.quoted_tweet_results != null || legacy.quoted_tweet_results != null;
    var hasMedia = !!(isObj(legacy.extended_entities) && legacy.extended_entities.media && legacy.extended_entities.media.length) || !!(isObj(legacy.entities) && legacy.entities.media && legacy.entities.media.length) || !!(isObj(r.media) && r.media.length);
    var labels = []; if (user) collectLabels(user, labels, 0); collectLabels(r, labels, 0);
    var id = String(r.rest_id || legacy.id_str || r.id_str || "");
    var rawViews = isObj(r.views) && r.views.count != null ? r.views.count : (r.view_count != null ? r.view_count : legacy.view_count);
    var numViews = Number(rawViews);
    var views = isFinite(numViews) && numViews > 0 ? numViews : 0;
    var likes = finiteNum(legacy.favorite_count) ?? finiteNum(counts.favorite_count) ?? finiteNum(r.favorite_count);
    var retweets = finiteNum(legacy.retweet_count) ?? finiteNum(counts.retweet_count) ?? finiteNum(r.retweet_count);
    return { text: text, handle: handle, displayName: displayName, bio: bio, followers: pu.followers, avatar: pu.avatar, verified: pu.verified, labels: labels, isRetweet: isRetweet, isQuote: isQuote, isReply: isReply, isBlueVerified: !!isBlue, isBlue: !!isBlue, result: r, id: id, hasMedia: !!hasMedia, hasCommunityNote: hasCommunityNoteIn(r, 0), likes: likes || 0, retweets: retweets || 0, views: views, createdAt: String(legacy.created_at || r.created_at || (det.created_at_ms != null ? String(det.created_at_ms) : "")) };
  }
  function isParody(t) {
    var hay = [t.bio || "", t.displayName || ""].concat(t.labels || []).join(" ");
    var low = foldText(hay);
    return ["fan account", "parody", "unofficial", "not affiliated"].some(function (p) { return containsPhrase(hay, p); }) || low.indexOf("fan account") >= 0 || low.indexOf("parody") >= 0;
  }
  /* ---------- Slop scorer ---------- */
  var YCORE_RULES = [
    { reason: "follow-for-follow", needles: [["follow for follow"], ["follow back for"], ["f4f"]], score: 75 },
    { reason: "like-gate", needles: [["like and retweet"], ["like rt"], ["like & retweet"]], score: 75 },
    { reason: "quote-gate", needles: [["quote tweet if"], ["qt if"]], score: 75 },
    { reason: "rt-for-rt", needles: [["rt for rt"], ["retweet for retweet"]], score: 75 },
    { reason: "reply-gate", needles: [["reply", "retweet"]], score: 75 }
  ];
  var GIVEAWAY = ["never pay for", "months free", "year free", "all $0", "free plans", "check if you qualify", "save this now", "thank me later", "bookmark this", "limited time free"];
  var HYPE = ["a thread", "99% of people", "stop using", "will replace", "sooner than most people think", "nobody is talking about", "most people miss", "change your life"];
  function tweetTextOf(t) { return typeof t === "string" ? t : String((t && (t.text || t.full_text || "")) || ""); }
  function scoreSlop(tweet, cfgOverride) {
    var cfg = getConfig(cfgOverride);
    var text = tweetTextOf(tweet);
    var reasons = [], score = 0;
    function add(s, reason) { score += s; if (reasons.indexOf(reason) < 0) reasons.push(reason); }
    YCORE_RULES.forEach(function (rule) {
      var hit = rule.needles.some(function (set) { return set.every(function (n) { return containsWholeWord(text, n); }); });
      if (hit) add(rule.score, rule.reason);
    });
    var gHit = GIVEAWAY.some(function (p) { return containsPhrase(text, p); });
    if (gHit) add(65, "giveaway-hype");
    var dmHit = (containsWholeWord(text, "reply") && containsWholeWord(text, "dm")) ||
      (containsWholeWord(text, "comment") && containsPhrase(text, "send you")) ||
      (containsWholeWord(text, "comment") && containsWholeWord(text, "dm")) ||
      (containsPhrase(text, "drop a") && containsWholeWord(text, "below")) ||
      containsPhrase(text, "link in bio");
    if (dmHit) add(65, "dm-funnel");
    var bio = (tweet && typeof tweet === "object") ? String(tweet.bio || "") + " " + String(tweet.displayName || "") + " " + ((tweet.labels || []).join(" ")) : "";
    if (isObj(tweet) && tweet.result) { var ls = []; collectLabels(tweet.result, ls, 0); bio += " " + ls.join(" "); }
    if (containsPhrase(bio, "fan account") || containsPhrase(bio, "parody") || containsPhrase(bio, "unofficial") || containsPhrase(bio, "not affiliated")) add(55, "parody-fan");
    else if (isObj(tweet) && typeof tweet === "object" && tweet.isParody) add(55, "parody-fan");
    HYPE.forEach(function (p) { if (containsPhrase(text, p)) add(35, "hype-bait"); });
    var hasBullet = /(^|\n)\s*(- |• |-> )/.test(text) || /(^|\n)\s*(?:-|\u2022)\s/.test(text);
    var hasEmoji = /[\u{1F6A8}\u{1F525}\u{1F9F5}]/u.test(text);
    if ((containsWholeWord(text, "crazy") || containsWholeWord(text, "insane")) && (hasBullet || hasEmoji)) add(20, "hype-bait");
    if (score > 100) score = 100;
    return { score: score, reasons: reasons };
  }
  /* ---------- links ---------- */
  function cleanExpandedUrl(u) {
    try {
      var url = new URL(String(u));
      var keys = [];
      url.searchParams.forEach(function (_, k) { keys.push(k); });
      keys.forEach(function (k) { if (k === "twclid" || k === "s" || k === "t" || k === "ref_src" || k === "ref_url" || k.indexOf("utm_") === 0) url.searchParams.delete(k); });
      return url.href;
    } catch (_) { return u; }
  }
  function cleanLinksIn(node, seen) {
    if (!isObj(node) || (seen && seen.has(node))) return;
    if (seen) seen.add(node);
    if (Array.isArray(node)) { node.forEach(function (v) { cleanLinksIn(v, seen); }); return; }
    if (isObj(node.entities) && Array.isArray(node.entities.urls)) node.entities.urls.forEach(function (e) { if (isObj(e) && e.expanded_url) { var c = cleanExpandedUrl(e.expanded_url); if (c !== e.expanded_url) { e.expanded_url = c; videoVariantMutated = true; } } });
    if (isObj(node.legacy) && isObj(node.legacy.entities) && Array.isArray(node.legacy.entities.urls)) node.legacy.entities.urls.forEach(function (e) { if (isObj(e) && e.expanded_url) { var c = cleanExpandedUrl(e.expanded_url); if (c !== e.expanded_url) { e.expanded_url = c; videoVariantMutated = true; } } });
    Object.keys(node).forEach(function (k) { cleanLinksIn(node[k], seen); });
  }
  /* ---------- surface detection ---------- */
  function detectSurface(url, pagePath) {
    var u = String(url == null ? "" : url);
    var p = String(pagePath == null ? "" : pagePath);
    if (!p && u.charAt(0) === "/") p = u;
    if (u.indexOf("HomeLatestTimeline") >= 0) return "home_following";
    if (u.indexOf("HomeTimeline") >= 0) return "home_for_you";
    if (u.indexOf("SearchTimeline") >= 0 || u.indexOf("/search/adaptive.json") >= 0) return "search";
    if (u.indexOf("TweetDetail") >= 0) return "tweet_detail";
    if (u.indexOf("UserTweets") >= 0 || u.indexOf("UserTweetsAndReplies") >= 0 || u.indexOf("UserHighlights") >= 0 || u.indexOf("ProfileTimeline") >= 0 || u.indexOf("UserMedia") >= 0) return "profile";
    if (u.indexOf("ListLatestTweetsTimeline") >= 0) return "list";
    if (p.indexOf("/search") === 0) return "search";
    if (p.indexOf("/status/") >= 0) return "tweet_detail";
    if (p.indexOf("/i/lists/") === 0) return "list";
    if (p === "/home" || p.indexOf("/home") === 0) return "home_for_you";
    var seg = p.replace(/^\/+/, "").split("/")[0] || "";
    if (seg && ["home", "explore", "search", "notifications", "messages", "i", "settings", "compose", "login", "logout", "signup", "tos", "privacy"].indexOf(seg.toLowerCase()) < 0 && p.replace(/^\/+/, "").split("/").length === 1) return "profile";
    return "unknown";
  }
  function isGraphQLOrTimeline(u) {
    u = String(u == null ? "" : u);
    return u.indexOf("/graphql/") >= 0 || u.indexOf("/i/api/2/timeline/") >= 0 || u.indexOf("/i/api/1.1/timeline/") >= 0 || u.indexOf("/i/api/2/search/") >= 0 || u.indexOf("/i/api/1.1/search/") >= 0;
  }
  function currentPathname() { try { if (typeof location !== "undefined" && location && location.pathname) return location.pathname; if (typeof window !== "undefined" && window.location) return window.location.pathname || ""; } catch (_) {} return ""; }
  function surfaceForUrl(u) { return detectSurface(u, currentPathname()); }
  /* ---------- filtering ---------- */
  var verdictMap = new Map();
  var reportedBlockedIds = new Set();
  var revealedIds = new Set();
  var organicSeen = new Set();
  var organicMetadataMap = new Map();
  var hiddenIdSet = new Set();
  var videoMediaMap = new Map();
  var videoVariantMutated = false;
  var pendingNativeSearch = null;
  function readPendingSearch() {
    if (pendingNativeSearch && (Date.now() - pendingNativeSearch.startedAt < 25000)) return pendingNativeSearch;
    try {
      if (typeof window !== "undefined" && window.sessionStorage) {
        var raw = window.sessionStorage.getItem("__xgate_pending_search");
        if (raw) {
          var obj = JSON.parse(raw);
          if (obj && obj.requestId && (Date.now() - Number(obj.startedAt || 0) < 25000)) { pendingNativeSearch = obj; return obj; }
          window.sessionStorage.removeItem("__xgate_pending_search");
        }
      }
    } catch (_) {}
    return null;
  }
  function writePendingSearch(obj) {
    pendingNativeSearch = obj;
    try {
      if (typeof window !== "undefined" && window.sessionStorage) {
        if (obj) window.sessionStorage.setItem("__xgate_pending_search", JSON.stringify(obj));
        else window.sessionStorage.removeItem("__xgate_pending_search");
      }
    } catch (_) {}
  }
  function tweetArticles() {
    if (typeof document === "undefined" || !document.querySelectorAll) return [];
    var list = document.querySelectorAll('article[data-testid="tweet"]');
    if (list && list.length) return Array.prototype.slice.call(list);
    var all = document.querySelectorAll("article");
    if (!all || !all.length) return [];
    return Array.prototype.slice.call(all).filter(function (a) { return a && a.querySelector && !!a.querySelector('a[href*="/status/"]'); });
  }
  function capMap(m) { while (m.size > 2000) { var k = m.keys().next().value; if (k === undefined) break; m.delete(k); } }
  function capSet(s) { while (s.size > 2000) { var v = s.values().next().value; if (v === undefined) break; s.delete(v); } }
  function parseVideoResolution(url) {
    var u = String(url == null ? "" : url);
    var m = /\/vid\/(\d{2,4})x(\d{2,4})\//.exec(u);
    if (!m) { var all = u.match(/(\d{2,4})x(\d{2,4})/g); if (all && all.length) { var last = /(\d{2,4})x(\d{2,4})/.exec(all[all.length - 1]); if (last) m = last; } }
    if (!m) return { width: 0, height: 0, shortSide: 0, label: "HD" };
    var w = parseInt(m[1], 10), h = parseInt(m[2], 10);
    var shortSide = Math.min(w, h);
    return { width: w, height: h, shortSide: shortSide, label: shortSide + "p" };
  }
  function selectVideoVariant(variants, preference) {
    var mp4s = (Array.isArray(variants) ? variants : []).filter(function (v) {
      if (!v || typeof v.url !== "string") return false;
      var ct = String(v.content_type || v.contentType || "").toLowerCase();
      return ct === "video/mp4" || /\.mp4(\?|$)/i.test(v.url);
    });
    if (mp4s.length === 0) return { best: null, selected: null };
    mp4s.sort(function (a, b) {
      var d = Number(b.bitrate || 0) - Number(a.bitrate || 0);
      if (d !== 0) return d;
      return parseVideoResolution(b.url).shortSide - parseVideoResolution(a.url).shortSide;
    });
    var best = mp4s[0];
    var pref = String(preference || "highest").toLowerCase();
    var selected = null;
    if (pref === "auto") selected = null;
    else if (pref === "highest") selected = mp4s[0];
    else if (pref === "hd1080") {
      selected = mp4s.find(function (v) { var s = parseVideoResolution(v.url).shortSide; return s > 0 && s <= 1080; }) || null;
      if (!selected) { var withDim = mp4s.filter(function (v) { return parseVideoResolution(v.url).shortSide > 0; }); selected = withDim.length ? withDim[withDim.length - 1] : mp4s[0]; }
    } else if (pref === "hd720" || pref === "sd480") {
      var cap = pref === "hd720" ? 720 : 480;
      selected = mp4s.find(function (v) { var s = parseVideoResolution(v.url).shortSide; return s > 0 && s <= cap; }) || mp4s[mp4s.length - 1];
    } else selected = mp4s[0];
    return { best: best, selected: selected };
  }
  function tweetResultId(obj) {
    if (!isObj(obj)) return "";
    return String(obj.rest_id || (isObj(obj.legacy) && obj.legacy.id_str) || obj.id_str || (obj.id != null ? obj.id : "") || "");
  }
  function isAllowedVideoURL(url) {
    if (!url) return false;
    var u = String(url);
    try { var p = new URL(u); return p.protocol === "https:" && p.host === "video.twimg.com"; } catch (_) { return /^https:\/\/video\.twimg\.com\//.test(u); }
  }
  function processMediaArray(media, tweetId, c) {
    if (!Array.isArray(media)) return;
    media.forEach(function (m) {
      if (!isObj(m) || !isObj(m.video_info) || !Array.isArray(m.video_info.variants)) return;
      var r = selectVideoVariant(m.video_info.variants, c.videoQuality);
      if (r.best) {
        var bestUrl = String(r.best.url || ""); var hostOk = false; try { var parsed = new URL(bestUrl); hostOk = parsed.protocol === "https:" && parsed.host === "video.twimg.com"; } catch (_) { hostOk = /^https:\/\/video\.twimg\.com\//.test(bestUrl); }
        if (!hostOk) return;
        var isGif = m.type === "animated_gif" || m.__typename === "MediaAnimatedGif";
        var existing = videoMediaMap.get(String(tweetId));
        if (existing && existing.isGif === false && isGif) return;
        if (existing && !existing.isGif && !isGif && Number(r.best.bitrate || 0) < Number(existing.bitrate || 0)) return;
        videoMediaMap.set(String(tweetId), { url: r.best.url, bitrate: r.best.bitrate || 0, label: parseVideoResolution(r.best.url).label, isGif: isGif });
        if (videoMediaMap.size > 500) { var firstKey = videoMediaMap.keys().next().value; if (firstKey !== undefined) videoMediaMap.delete(firstKey); }
        try { if (typeof syncActivePost === "function") syncActivePost(); } catch (_) {}
      }
      var isVideo = (m.type === "video" || m.__typename === "MediaVideo" || (m.type !== "animated_gif" && m.__typename !== "MediaAnimatedGif"));
      if (r.selected && isVideo && isAllowedVideoURL(r.selected.url)) { m.video_info.variants = [r.selected]; videoVariantMutated = true; }
    });
  }
  function nestedResultOf(wrapper) {
    if (!isObj(wrapper)) return null;
    if (isObj(wrapper.result)) return wrapper.result;
    return wrapper;
  }
  var harvestedVideoObjs = typeof WeakSet !== "undefined" ? new WeakSet() : null;
  function collectCardMedia(card, id, c) {
    if (!isObj(card)) return;
    function handleMediaEntities(me) {
      if (Array.isArray(me)) processMediaArray(me, id, c);
      else if (isObj(me)) processMediaArray(Object.keys(me).map(function (k) { return me[k]; }), id, c);
    }
    if (isObj(card.unified_card)) handleMediaEntities(card.unified_card.media_entities);
    if (isObj(card.media_entities)) handleMediaEntities(card.media_entities);
    if (isObj(card.legacy) && Array.isArray(card.legacy.binding_values)) {
      card.legacy.binding_values.forEach(function (bv) {
        try {
          var parsed = typeof (bv && bv.value && bv.value.string_value) === "string" ? JSON.parse(bv.value.string_value) : null;
          if (isObj(parsed)) handleMediaEntities(parsed.media_entities);
        } catch (_) {}
      });
    }
    if (isObj(card.unified_card) && isObj(card.unified_card.legacy) && Array.isArray(card.unified_card.legacy.binding_values)) {
      card.unified_card.legacy.binding_values.forEach(function (bv) {
        try {
          var p2 = typeof (bv && bv.value && bv.value.string_value) === "string" ? JSON.parse(bv.value.string_value) : null;
          if (isObj(p2)) handleMediaEntities(p2.media_entities);
        } catch (_) {}
      });
    }
  }
  function processTweetVideoMedia(tweetObj, tweetId, cfg, depth) {
    tweetObj = unwrapTweetResult(tweetObj);
    if (!isObj(tweetObj) || !tweetId || (depth || 0) > 3) return;
    if (harvestedVideoObjs) { if (harvestedVideoObjs.has(tweetObj)) return; harvestedVideoObjs.add(tweetObj); }
    var c = cfg || getConfig();
    var id = String(tweetId);
    var sources = [tweetObj, isObj(tweetObj.legacy) ? tweetObj.legacy : null];
    sources.forEach(function (src) {
      if (!isObj(src)) return;
      if (Array.isArray(src.media_entities2)) processMediaArray(src.media_entities2, id, c);
      if (Array.isArray(src.media_entities)) processMediaArray(src.media_entities, id, c);
      if (isObj(src.extended_entities)) processMediaArray(src.extended_entities.media, id, c);
      if (isObj(src.entities)) processMediaArray(src.entities.media, id, c);
    });
    if (isObj(tweetObj.card)) collectCardMedia(tweetObj.card, id, c);
    if (isObj(tweetObj.legacy) && isObj(tweetObj.legacy.card)) collectCardMedia(tweetObj.legacy.card, id, c);
    function recurse(wrapper, label) {
      var inner = unwrapTweetResult(nestedResultOf(wrapper));
      if (!isObj(inner)) return;
      var innerId = tweetResultId(inner);
      processTweetVideoMedia(inner, innerId || id, c, (depth || 0) + 1);
      if (innerId && innerId !== id && videoMediaMap.has(innerId) && !videoMediaMap.has(id)) {
        var info = videoMediaMap.get(innerId);
        videoMediaMap.set(id, { url: info.url, bitrate: info.bitrate || 0, label: info.label, isGif: !!info.isGif });
      }
    }
    sources.forEach(function (src) {
      if (!isObj(src)) return;
      if (src.retweeted_status_result) recurse(src.retweeted_status_result, "rt");
      if (src.retweeted_status_results) recurse(src.retweeted_status_results, "rt2");
      if (src.retweeted_tweet_results) recurse(src.retweeted_tweet_results, "rt3");
      if (src.quoted_status_result) recurse(src.quoted_status_result, "quoted");
      if (src.quoted_tweet_results) recurse(src.quoted_tweet_results, "quoted2");
      if (src.nested_quoted_tweet_results) recurse(src.nested_quoted_tweet_results, "nested");
    });
  }
  function findArticleVideoFallback(art) {
    if (!art || !art.querySelectorAll) return null;
    var els;
    try { els = art.querySelectorAll("video, video source"); } catch (_) { return null; }
    if (!els) return null;
    for (var i = 0; i < els.length; i++) {
      var el = els[i]; if (!el) continue;
      if (el.closest) { var anc = el.closest("[data-testid=\"tweet\"]") || el.closest("article"); if (anc && anc !== art) continue; }
      var src = el.currentSrc || "";
      if (!src && el.getAttribute) { try { src = el.getAttribute("src") || ""; } catch (_) {} }
      if (!src && typeof el.src === "string") src = el.src;
      if (/^https:\/\/video\.twimg\.com\//.test(src) && /\.mp4(\?|$)/.test(src)) return { url: src, label: parseVideoResolution(src).label, isGif: false };
    }
    return null;
  }
  function extractLegacyTweet(obj, users) {
    if (!isObj(obj) || (typeof obj.full_text !== "string" && typeof obj.text !== "string")) return null;
    var user = null;
    if (isObj(users) && obj.user_id_str != null) user = users[String(obj.user_id_str)] || null;
    if (!user && isObj(obj.user)) user = obj.user;
    var pu2 = parseUser(user);
    var handle = pu2.handle, displayName = pu2.name, bio = pu2.bio;
    var text = extractTweetText(obj, obj);
    var id = String(obj.id_str || (obj.id != null ? obj.id : ""));
    var hasMedia = !!(isObj(obj.extended_entities) && obj.extended_entities.media && obj.extended_entities.media.length) || !!(isObj(obj.entities) && obj.entities.media && obj.entities.media.length);
    return { text: text, handle: handle, displayName: displayName, bio: bio, labels: [], isRetweet: !!(obj.retweeted_status_result || obj.retweeted_status_id_str || /^RT @/.test(text)), isQuote: !!(obj.quoted_status_result || obj.quoted_status_id_str), isReply: obj.in_reply_to_status_id_str != null || obj.in_reply_to_status_id != null, isBlueVerified: !!(user && user.verified), isBlue: !!(user && user.verified), result: obj, id: id, hasMedia: !!hasMedia, hasCommunityNote: false, likes: typeof obj.favorite_count === "number" ? obj.favorite_count : 0, views: typeof obj.view_count === "number" ? obj.view_count : 0, createdAt: String(obj.created_at || "") };
  }
  function buildLegacyIndex(data) {
    var map = new Map();
    try {
      if (isObj(data) && isObj(data.globalObjects) && isObj(data.globalObjects.tweets)) {
        var users = isObj(data.globalObjects.users) ? data.globalObjects.users : null;
        Object.keys(data.globalObjects.tweets).forEach(function (k) {
          var t = extractLegacyTweet(data.globalObjects.tweets[k], users);
          if (t && t.id) map.set(t.id, t);
        });
      }
    } catch (_) {}
    return map;
  }
  function matchFilterRule(t, cfg, e, ctx) {
    if (!t) return null;
    if (isVIP(t.handle, cfg)) return null;
    var isThread = !!(ctx && ctx.inThread) || (e && entryIdOf(e).toLowerCase().indexOf("conversationthread-") === 0);
    if (cfg.hideReposts && t.isRetweet) return "repost";
    if (cfg.hideQuotes && t.isQuote) return "quote";
    if (cfg.hideReplies && t.isReply && !isThread) return "reply";
    if (cfg.hideBlueCheckReplies && t.isReply && t.isBlueVerified) return "blue-reply";
    if (cfg.hideBlueCheckSlop && t.isBlueVerified) {
      var blueSlopScore = scoreSlop(t, cfg).score;
      if (blueSlopScore >= 30) return "blue-slop";
      if (isThread || t.isReply) return "blue-reply";
    }
    if (isMuted(t.text, t.handle, cfg)) return "muted";
    return null;
  }
  function matchesSlopWith(t, e, cfg, ctx) { return Boolean(matchFilterRule(t, cfg, e, ctx)); }
  function matchesSlop(e, cfg, ctx) { return matchesSlopWith(extractTweet(e), e, cfg, ctx); }
  function classify(e, cfg, ctx, preT) {
    if (!isObj(e) || isCursorEntry(e)) return null;
    if (cfg.stripAds && isPromotedEntry(e, cfg)) return "ad";
    if (cfg.stripClutter && isClutterEntry(e, cfg)) return "clutter";
    return matchFilterRule(preT !== undefined ? preT : extractTweet(e), cfg, e, ctx);
  }
  function slopDecision(t, cfg) {
    if (!t || isVIP(t.handle, cfg) || t.hasCommunityNote) return null;
    if (cfg.hideParodyAccounts && isParody(t)) return { score: Math.max(55, scoreSlop(t, cfg).score), reasons: ["parody-fan"] };
    if (!cfg.heuristicSlopEnabled) return null;
    var s = scoreSlop(t, cfg);
    if (s.score >= (cfg.heuristicSlopThreshold != null ? cfg.heuristicSlopThreshold : 60)) return s;
    return null;
  }
  function isOrganicWorthy(t) { return meaningfulTextLength(t && t.text) >= 25; }
  function organicMeta(t, surface) {
    return { id: t.id, handle: t.handle, displayName: t.displayName, bio: t.bio, followers: t.followers || 0, text: t.text, isBlue: !!t.isBlueVerified, isReply: !!t.isReply, isRepost: !!t.isRetweet, isQuote: !!t.isQuote, hasMedia: !!t.hasMedia, hasCommunityNote: !!t.hasCommunityNote, likes: t.likes || 0, views: t.views || 0, createdAt: t.createdAt || "", url: "https://x.com/" + t.handle + "/status/" + t.id, surface: surface || "unknown" };
  }
  function postMessage(obj) {
    try { var w = typeof window !== "undefined" ? window : undefined; if (w && w.webkit && w.webkit.messageHandlers && w.webkit.messageHandlers.xGate) w.webkit.messageHandlers.xGate.postMessage(obj); } catch (_) {}
  }
  function reportEvent(ev) { postMessage(Object.assign({ type: "xgate-blocked" }, ev)); }
  function reportStats(result) { if (result.removedCount > 0) postMessage({ type: "xgate-stats", removedCount: result.removedCount, events: result.events }); }
  function sortHomeLatest(out) {
    var top = [], bottom = [], tweets = [], others = [];
    out.forEach(function (el) {
      if (isObj(el) && entryIdOf(el)) {
        var k = cursorKind(el);
        if (k === "top") { top.push(el); return; }
        if (k === "bottom") { bottom.push(el); return; }
        if (isCursorEntry(el)) { top.push(el); return; }
        if (entryIdOf(el).toLowerCase().indexOf("tweet-") === 0) { tweets.push(el); return; }
      } else if (isCursorEntry(el)) { top.push(el); return; }
      others.push(el);
    });
    tweets.sort(function (a, b) {
      var ta = extractTweet(a), tb = extractTweet(b);
      var pa = function (s) { if (!s) return 0; if (/^\d{10,16}$/.test(s)) return Number(s); var d = Date.parse(s); return isNaN(d) ? 0 : d; };
      return pa(tb && tb.createdAt) - pa(ta && ta.createdAt);
    });
    return top.concat(tweets, others, bottom);
  }
  function filterGraphQLPayload(data, cfgOverride, options) {
    videoVariantMutated = false;
    if (typeof data === "string") { var _urlFirst = data; var _realData = cfgOverride; var _cfg = options; data = _realData; cfgOverride = _cfg; options = { url: _urlFirst }; }
    var cfg = getConfig(cfgOverride);
    var url = "";
    if (typeof options === "string") url = options;
    else if (isObj(options) && options.url) url = String(options.url);
    else if (isObj(cfgOverride) && cfgOverride.url) url = String(cfgOverride.url);
    var _pendingSearch = readPendingSearch();
    var _isSearchData = /SearchTimeline/i.test(url) || (isObj(data) && isObj(data.data) && (isObj(data.data.search_by_raw_query) || isObj(data.data.search_timeline)));
    if (_pendingSearch && _isSearchData) {
      try { var _parsed = parseSearchTimeline(data); if (_parsed.users.length > 0 || _parsed.tweets.length > 0) { var _msg = { type: "topicSearchResult", requestId: _pendingSearch.requestId, query: _pendingSearch.query, ok: true, status: 200, users: _parsed.users, tweets: _parsed.tweets }; postMessage(_msg); try { var _w = typeof window !== "undefined" ? window : undefined; if (_w && _w.webkit && _w.webkit.messageHandlers && _w.webkit.messageHandlers.xgate && _w.webkit.messageHandlers.xgate !== _w.webkit.messageHandlers.xGate) _w.webkit.messageHandlers.xgate.postMessage(_msg); } catch (_) {} writePendingSearch(null); } } catch (_) {}
    }
    if (cfg.enabled === false) return { filtered: data, data: data, removedCount: 0, events: [], organicBatch: [], mutated: false };
    var surface = detectSurface(url, currentPathname());
    var removedIds = new Set();
    var legacyById = buildLegacyIndex(data);
    var events = [], batch = [];
    var hiddenIds = new Set(asList(cfg.hiddenTweetIds));
    hiddenIdSet.forEach(function (id) { hiddenIds.add(id); });
    var pruneSeen = typeof WeakSet !== "undefined" ? new WeakSet() : null;
    function emitBlocked(ev) {
      videoVariantMutated = true;
      var tid = ev && ev.tweetId;
      if (tid) {
        if (reportedBlockedIds.has(tid)) return;
        if (reportedBlockedIds.size >= 4000) reportedBlockedIds.clear();
        reportedBlockedIds.add(tid);
      }
      events.push(ev);
    }
    function prune(node, ctx, isEntries) {
      if (pruneSeen && node && typeof node === "object") { if (pruneSeen.has(node)) return node; pruneSeen.add(node); }
      if (Array.isArray(node)) {
        var out = [];
        for (var i = 0; i < node.length; i++) {
          var el = node[i];
          if (isObj(el) && entryIdOf(el)) {
            var t = extractTweet(el);
            if (!t) { var suffix = entryIdOf(el).replace(/^.*-/, ""); if (suffix && legacyById.has(suffix)) t = legacyById.get(suffix); }
            if (t && t.id && t.result) processTweetVideoMedia(t.result, t.id, cfg);
            if (t && t.id && (hiddenIds.has(t.id) || removedIds.has(t.id))) {
              emitBlocked({ reason: "hidden-post", category: "slop", entryId: entryIdOf(el), handle: t.handle, snippet: t.text.slice(0, 80), tweetId: t.id, score: undefined, surface: surface, isBlue: !!t.isBlue, isReply: !!t.isReply, isRepost: !!t.isRetweet, hasMedia: !!t.hasMedia });
              continue;
            }
            var reason = classify(el, cfg, ctx, t);
            if (reason) { var isFilter = ["repost", "quote", "reply", "blue-reply", "blue-slop", "muted"].indexOf(reason) >= 0; emitBlocked({ reason: reason, category: reason === "muted" ? "muted" : (reason === "blue-slop" ? "slop" : (isFilter ? "filter" : reason)), entryId: entryIdOf(el), handle: t ? t.handle : "", snippet: (t ? t.text : "").slice(0, 80), tweetId: t ? t.id : "", score: reason === "blue-slop" && t ? scoreSlop(t, cfg).score / 100 : undefined, surface: surface, isBlue: !!(t && t.isBlue), isReply: !!(t && t.isReply), isRepost: !!(t && t.isRetweet), hasMedia: !!(t && t.hasMedia) }); continue; }
            if (t && t.id) {
              var m = organicMeta(t, surface);
              organicMetadataMap.set(t.id, m); capMap(organicMetadataMap);
              var dec = slopDecision(t, cfg);
              if (dec) {
                var metaF = { isBlue: !!t.isBlue, isReply: !!t.isReply, isRepost: !!t.isRetweet, hasMedia: !!t.hasMedia };
                if (cfg.slopAction === "hide") {
                  emitBlocked(Object.assign({ reason: dec.reasons[0] || "slop", category: "slop", entryId: entryIdOf(el), handle: t.handle, snippet: t.text.slice(0, 80), tweetId: t.id, score: dec.score / 100, reasons: dec.reasons, surface: surface }, metaF));
                  continue;
                }
                verdictMap.set(t.id, { id: t.id, handle: t.handle, isSlop: true, score: dec.score / 100, reason: dec.reasons[0] || "slop", reasons: dec.reasons, source: "heuristic", action: "collapse" }); capMap(verdictMap);
                emitBlocked(Object.assign({ reason: dec.reasons[0] || "slop", category: "slop", entryId: entryIdOf(el), handle: t.handle, snippet: t.text.slice(0, 80), tweetId: t.id, score: dec.score / 100, reasons: dec.reasons, surface: surface }, metaF));
              }
              if (isOrganicWorthy(t) && !organicSeen.has(t.id)) { organicSeen.add(t.id); capSet(organicSeen); batch.push(m); }
            }
            var childCtx = { inThread: ctx.inThread || entryIdOf(el).toLowerCase().indexOf("conversationthread-") === 0 };
            out.push(prune(el, childCtx));
          } else if (isObj(el) && !entryIdOf(el) && ctx && ctx.inItems === true && (isPromotedEntry(el, cfg) || hasAdMarker(el, 0))) { emitBlocked({ reason: "ad", category: "ad", entryId: "", handle: "", snippet: "", tweetId: "", score: undefined, surface: surface, isBlue: false, isReply: false, isRepost: false, hasMedia: false }); }
          else out.push(prune(el, ctx));
        }
        if (isEntries && cfg.chronologicalFollowing && url.indexOf("HomeLatestTimeline") >= 0 && out.some(function (el) { return isObj(el) && entryIdOf(el); })) { videoVariantMutated = true; return sortHomeLatest(out); }
        return out;
      }
      if (isObj(node)) {
        // Legacy adaptive.json: { globalObjects: { tweets: {id: legacyTweet}, users: {...} } }
        if (isObj(node.tweets) && !Array.isArray(node.tweets) && Object.keys(node.tweets).some(function (k) { return isObj(node.tweets[k]) && (typeof node.tweets[k].full_text === "string" || node.tweets[k].id_str != null); })) {
          var usersMap = isObj(node.users) ? node.users : null;
          var kept = {};
          Object.keys(node.tweets).forEach(function (tid) {
            var raw = node.tweets[tid];
            var lt = extractLegacyTweet(raw, usersMap);
            if (lt && lt.id) {
              if (lt.result) processTweetVideoMedia(lt.result, lt.id, cfg);
              var lmF = { isBlue: !!lt.isBlue, isReply: !!lt.isReply, isRepost: !!lt.isRetweet, hasMedia: !!lt.hasMedia };
              if (hiddenIds.has(lt.id)) { removedIds.add(lt.id); emitBlocked(Object.assign({ reason: "hidden-post", category: "slop", entryId: "tweet-" + lt.id, handle: lt.handle, snippet: lt.text.slice(0, 80), tweetId: lt.id, score: undefined, surface: surface }, lmF)); return; }
              var lrule = matchFilterRule(lt, cfg, null, ctx);
              if (lrule) { removedIds.add(lt.id); emitBlocked(Object.assign({ reason: lrule, category: lrule === "muted" ? "muted" : (lrule === "blue-slop" ? "slop" : "filter"), entryId: "tweet-" + lt.id, handle: lt.handle, snippet: lt.text.slice(0, 80), tweetId: lt.id, score: lrule === "blue-slop" ? scoreSlop(lt, cfg).score / 100 : undefined, surface: surface }, lmF)); return; }
              var dec2 = slopDecision(lt, cfg);
              if (dec2) {
                if (cfg.slopAction === "hide") { removedIds.add(lt.id); emitBlocked(Object.assign({ reason: dec2.reasons[0] || "slop", category: "slop", entryId: "tweet-" + lt.id, handle: lt.handle, snippet: lt.text.slice(0, 80), tweetId: lt.id, score: dec2.score / 100, reasons: dec2.reasons, surface: surface }, lmF)); return; }
                verdictMap.set(lt.id, { id: lt.id, handle: lt.handle, isSlop: true, score: dec2.score / 100, reason: dec2.reasons[0] || "slop", reasons: dec2.reasons, source: "heuristic", action: "collapse" }); capMap(verdictMap);
                emitBlocked(Object.assign({ reason: dec2.reasons[0] || "slop", category: "slop", entryId: "tweet-" + lt.id, handle: lt.handle, snippet: lt.text.slice(0, 80), tweetId: lt.id, score: dec2.score / 100, reasons: dec2.reasons, surface: surface }, lmF));
              }
              var lm = organicMeta(lt, surface); organicMetadataMap.set(lt.id, lm); capMap(organicMetadataMap);
              if (isOrganicWorthy(lt) && !organicSeen.has(lt.id)) { organicSeen.add(lt.id); capSet(organicSeen); batch.push(lm); }
            }
            kept[tid] = prune(raw, ctx);
          });
          var gres = {}; Object.keys(node).forEach(function (k) { gres[k] = k === "tweets" ? kept : prune(node[k], ctx); }); return gres;
        }
        if (node.rest_id && isObj(node.legacy) && isObj(node.legacy.extended_entities)) { try { processTweetVideoMedia(node, tweetResultId(node), cfg); } catch (_) {} }
        var res = {};
        var childCtx2 = { inThread: ctx.inThread || (entryIdOf(node).toLowerCase().indexOf("conversationthread-") === 0) };
        // inItems is local to the direct items/moduleItems array only: never propagate it
        // through other keys, so the non-entryId ad check never fires on instructions[]/entries[].
        Object.keys(node).forEach(function (k) { res[k] = prune(node[k], { inThread: childCtx2.inThread, inItems: k === "items" || k === "moduleItems" }, k === "entries"); });
        return res;
      }
      return node;
    }
    var filtered = prune(data, { inThread: false });
    if (removedIds.size) { (function dropRemoved(n) { if (Array.isArray(n)) { for (var i = n.length - 1; i >= 0; i--) { var idv = entryIdOf(n[i]); if (idv && removedIds.has(idv.replace(/^.*-/, ""))) n.splice(i, 1); else dropRemoved(n[i]); } } else if (isObj(n)) { Object.keys(n).forEach(function (k) { if (k === "tweets" && isObj(n[k])) { removedIds.forEach(function (rid) { delete n[k][rid]; }); } dropRemoved(n[k]); }); } })(filtered); }
    if (cfg.cleanLinks) cleanLinksIn(filtered, new Set());
    if (batch.length) postMessage({ type: "organicBatch", tweets: batch });
    return { filtered: filtered, data: filtered, removedCount: events.length, events: events, organicBatch: batch, mutated: videoVariantMutated };
  }
  function findUserResult(node, depth) {
    if (!isObj(node) || depth > 8) return null;
    if (isObj(node.user_results) && isObj(node.user_results.result)) return node.user_results.result;
    var keys = Object.keys(node);
    for (var i = 0; i < keys.length; i++) { var r = findUserResult(node[keys[i]], depth + 1); if (r) return r; }
    return null;
  }
  var PUBLIC_WEB_BEARER = "AAAAAAAAAAAAAAAAAAAAANRILgAAAAAAnNwIzUejRCOuH5E6I8xnZz4puTs%3D1Zv7ttfk8LF81IUq16cHjhLTvJu4FA33AGWWjCpTnA";
  function parseSearchTimeline(data) {
    var users = [], tweets = [], seenUsers = {}, seenTweets = {}, seenEntries = new Set();
    function addUser(rawUser, source) {
      if (!isObj(rawUser)) return null;
      var pu = parseUser(rawUser);
      if (!pu.handle) return null;
      var key = pu.handle.toLowerCase();
      if (seenUsers[key]) { if (source === "people" && seenUsers[key].source !== "people") seenUsers[key].source = "people"; return seenUsers[key]; }
      var u = { handle: pu.handle, name: pu.name, bio: pu.bio, followers: pu.followers, verified: pu.verified, avatar: pu.avatar, sampleTweets: [], source: source || "top" };
      seenUsers[key] = u; users.push(u); return u;
    }
    function addTweet(t) {
      if (!t || !t.id || seenTweets[t.id]) return;
      seenTweets[t.id] = true;
      try { if (t.result) processTweetVideoMedia(t.result, t.id, getConfig()); } catch (_) {}
      var info = videoMediaMap.get(t.id);
      var tw = { id: t.id, handle: t.handle, name: t.displayName, bio: t.bio, followers: t.followers || 0, text: t.text, likes: t.likes || 0, retweets: t.retweets || 0, views: t.views || 0, createdAt: t.createdAt || "", videoUrl: info ? info.url : "", videoResolution: info ? info.label : "", url: "https://x.com/" + t.handle + "/status/" + t.id };
      if (!info) { tw.videoUrl = ""; tw.videoResolution = ""; }
      tweets.push(tw);
    }
    function processEntry(e) {
      if (!isObj(e) || seenEntries.has(e)) return;
      seenEntries.add(e);
      if (isPromotedEntry(e, getConfig())) return;
      var ic = isObj(e.content) && isObj(e.content.itemContent) ? e.content.itemContent : null;
      if (ic && (ic.__typename === "TimelineUser" || ic.__typename === "TimelineUserCell")) { addUser(findUserResult(ic, 0) || findUserResult(e, 0), "people"); return; }
      var t = extractTweet(e);
      if (t) { addUser(isObj(t.result) && findUserResult(t.result, 0) ? findUserResult(t.result, 0) : null, "top"); addTweet(t); return; }
      var u = findUserResult(e, 0);
      if (u) addUser(u, "top");
    }
    (function traverse(node) {
      if (Array.isArray(node)) { node.forEach(function (el) { if (isObj(el) && entryIdOf(el)) processEntry(el); traverse(el); }); return; }
      if (!isObj(node)) return;
      Object.keys(node).forEach(function (k) { traverse(node[k]); });
    })(data);
    tweets.forEach(function (tw) { var u = seenUsers[String(tw.handle || "").toLowerCase()]; if (u) u.sampleTweets.push(tw); });
    return { users: users, tweets: tweets };
  }
  function resetSessionState() { verdictMap.clear(); reportedBlockedIds.clear(); revealedIds.clear(); organicSeen.clear(); organicMetadataMap.clear(); videoMediaMap.clear(); hiddenIdSet = new Set(asList(getConfig().hiddenTweetIds)); }
  function applyCosmeticCSS() {
    try {
      var w = typeof window !== "undefined" ? window : undefined; if (!w || typeof document === "undefined") return;
      var cfg = getConfig(); var css = "";
      if (cfg.hideGrokAndPremium) css += 'a[href*="/i/premium"],[data-testid="super-upsell-dismiss"],a[href="/i/grok"],a[aria-label="Grok"],[aria-label="Grok"],a[href*="apps.apple.com"]{display:none!important}';
      if (cfg.hideVanityMetrics) css += 'a[href*="/analytics"]{display:none!important}[role="group"] [data-testid="app-text-transition-container"]{display:none!important}';
      css += "@media (orientation: landscape) and (max-height: 500px){[data-xgate-pinned-tab]{height:44px!important;min-width:76px!important;padding:0 12px!important;font-size:14px!important;}[data-xgate-pinned-tab] [data-xgate-tab-bar='1']{left:12px!important;right:12px!important;height:3px!important;}}";
      css += ".xgate-collapsed-bar{box-sizing:border-box;max-width:100%;line-height:1.35;white-space:normal;}";
      asList(cfg.extraCosmeticCSS).forEach(function (sel) {
        var s = String(sel).trim();
        if (s && s.indexOf("{") < 0 && s.indexOf("}") < 0 && s.indexOf(";") < 0) css += s + "{display:none!important}";
      });
      var el = document.getElementById && document.getElementById("xgate-cosmetic");
      if (!el) { el = document.createElement("style"); el.id = "xgate-cosmetic"; (document.head || document.documentElement).appendChild(el); }
      el.textContent = css;
    } catch (_) {}
  }
  function uncollapseAll() {
    try {
      if (typeof document === "undefined" || !document.querySelectorAll) return;
      tweetArticles().forEach(function (art) {
        var bar = art.querySelector && art.querySelector(".xgate-collapsed-bar"); if (bar) bar.remove();
        Array.prototype.forEach.call(art.children, function (c) { if (!c.classList || !c.classList.contains("xgate-collapsed-bar")) c.style.display = ""; });
        art.removeAttribute("data-xgate-collapsed"); art.removeAttribute("data-xgate-hidden");
      });
      revealedIds.clear();
    } catch (_) {}
  }
  function pctOf(v) { var n = typeof v === "number" ? v : parseFloat(v); if (isNaN(n)) return 0; return Math.round(n > 1 ? n : n * 100); }
  function applyDomVerdicts() {
    try {
      if (typeof document === "undefined" || !document.querySelectorAll || getConfig().enabled === false) { if (typeof document !== "undefined" && getConfig().enabled === false) uncollapseAll(); return; }
      tweetArticles().forEach(function (art) {
        var link = art.querySelector && art.querySelector('a[href*="/status/"]');
        var m = link && /\/status\/(\d+)/.exec(link.getAttribute("href") || ""); if (!m) return;
        var v = verdictMap.get(m[1]); if (!v || !v.isSlop) return;
        if (revealedIds.has(m[1])) {
          var old = art.querySelector(".xgate-collapsed-bar"); if (old) old.remove();
          Array.prototype.forEach.call(art.children, function (c) { c.style.display = ""; });
          art.removeAttribute("data-xgate-collapsed"); art.removeAttribute("data-xgate-hidden"); return;
        }
        if (v.action === "hide") {
          if (art.getAttribute("data-xgate-hidden")) return;
          art.setAttribute("data-xgate-hidden", "true");
          Array.prototype.forEach.call(art.children, function (c) { c.style.display = "none"; });
          return;
        }
        if (art.getAttribute("data-xgate-collapsed")) return;
        var bar = document.createElement("div"); bar.className = "xgate-collapsed-bar";
        bar.textContent = "🛡️ Hidden slop (" + v.source + " " + pctOf(v.score) + "% · " + (v.reason || "slop") + ") — Tap to show";
        bar.style.cssText = "padding:8px 12px;font-size:13px;cursor:pointer";
        bar.addEventListener("click", function () { var id = m[1]; var v2 = verdictMap.get(id) || v; revealedIds.add(id); postMessage({ type: "userFeedback", action: "revealed_fp", tweetId: id, handle: v2.handle || "", reason: v2.reason || "", source: v2.source || "", surface: detectSurface("", currentPathname()) }); applyDomVerdicts(); });
        art.setAttribute("data-xgate-collapsed", "true");
        Array.prototype.forEach.call(art.children, function (c) { c.style.display = "none"; });
        art.appendChild(bar);
      });
    } catch (_) {}
  }
  function safeDecodeComponent(value) { try { return decodeURIComponent(value); } catch (_) { return value; } }
  function postContextFromArticle(art) {
    if (!art || !art.querySelectorAll) return null;
    function ctxFromLink(link) {
      if (!link) return null;
      var href = "";
      try { href = link.getAttribute("href") || link.href || ""; } catch (_) { href = link.href || ""; }
      var match = /\/([^\/]+)\/status\/(\d+)/.exec(href);
      if (!match) return null;
      var id = match[2], handle = safeDecodeComponent(match[1]);
      var meta = organicMetadataMap.get(id);
      var textEl = art.querySelector && art.querySelector('[data-testid="tweetText"]');
      var text = String((textEl && textEl.textContent) || (meta && meta.text) || "").trim();
      var url = link.href || href;
      if (typeof url === "string" && url.charAt(0) === "/" && typeof window !== "undefined" && window.location) url = (window.location.origin || "https://x.com") + url;
      var ctx = { id: id, handle: handle, text: text, url: url };
      var vinfo = videoMediaMap.get(id) || findArticleVideoFallback(art);
      if (vinfo) { ctx.videoUrl = vinfo.url; ctx.videoLabel = vinfo.label; }
      return ctx;
    }
    try {
      var userNameEl = art.querySelector && art.querySelector('[data-testid="User-Name"]');
      if (userNameEl && userNameEl.querySelector) { var primary = ctxFromLink(userNameEl.querySelector('a[href*="/status/"]')); if (primary) return primary; }
      var timeEl = art.querySelector && art.querySelector("time");
      var timeParent = timeEl && timeEl.parentNode;
      if (timeParent && timeParent.getAttribute) { var fromTime = ctxFromLink(timeParent); if (fromTime) return fromTime; }
    } catch (_) {}
    var links = art.querySelectorAll('a[href*="/status/"]');
    for (var i = 0; i < links.length; i++) { var c = ctxFromLink(links[i]); if (c) return c; }
    return null;
  }
  function applyHiddenPosts() {
    try {
      if (typeof document === "undefined" || !document.querySelectorAll) return;
      if (getConfig().enabled === false) {
        document.querySelectorAll('article[data-xgate-hidden-post]').forEach(function (art) { art.style.display = ""; art.removeAttribute("data-xgate-hidden-post"); });
        return;
      }
      tweetArticles().forEach(function (art) {
        var links = art.querySelectorAll('a[href*="/status/"]'), hidden = false;
        for (var i = 0; i < links.length; i++) {
          var href = links[i].getAttribute("href") || links[i].href || "";
          var match = /\/status\/(\d+)/.exec(href);
          if (match && hiddenIdSet.has(match[1])) { hidden = true; break; }
        }
        if (hidden) {
          art.style.display = "none";
          art.setAttribute("data-xgate-hidden-post", "true");
        } else if (art.getAttribute("data-xgate-hidden-post")) {
          art.style.display = "";
          art.removeAttribute("data-xgate-hidden-post");
        }
      });
    } catch (_) {}
  }
  function removeQuickBlockButtons() {
    try {
      if (typeof document === "undefined" || !document.querySelectorAll) return;
      document.querySelectorAll(".xgate-qb-btn").forEach(function (button) { button.remove(); });
      document.querySelectorAll('article[data-xgate-qb="1"]').forEach(function (art) { art.removeAttribute("data-xgate-qb"); });
    } catch (_) {}
  }
  function findEngagementGroup(art) {
    if (!art) return null;
    var groups = [];
    try {
      if (art.querySelectorAll) {
        var found = art.querySelectorAll("[role='group']");
        if (found) for (var i = 0; i < found.length; i++) if (found[i] && found[i].appendChild) groups.push(found[i]);
      }
    } catch (_) {}
    if (!groups.length && art.querySelector) {
      try { var single = art.querySelector("[role='group']"); if (single && single.appendChild) groups = [single]; } catch (_) {}
    }
    if (!groups.length) return null;
    function hasDesc(g, sel) {
      try { if (g.querySelectorAll) { var r = g.querySelectorAll(sel); if (r && r.length) return true; } } catch (_) {}
      try { if (g.querySelector) return !!g.querySelector(sel); } catch (_) {}
      return false;
    }
    function isEngagement(g) {
      if (hasDesc(g, '[data-testid="reply"],[data-testid="retweet"],[data-testid="like"],[data-testid="share"]')) return true;
      var label = ""; try { label = g.getAttribute ? String(g.getAttribute("aria-label") || "") : String(g.getAttribute || ""); } catch (_) {}
      if (/repl|repost|like|bookmark/i.test(label)) return true;
      if (hasDesc(g, '[aria-label*="Reply" i],[aria-label*="Like" i],[aria-label*="Repost" i],[aria-label*="Bookmark" i],[aria-label*="Share" i]')) return true;
      return false;
    }
    var candidates = [];
    for (var j = 0; j < groups.length; j++) {
      var g = groups[j];
      if (g.closest && g.closest("article") !== art) continue;
      candidates.push(g);
    }
    for (var k = 0; k < candidates.length; k++) if (isEngagement(candidates[k])) return candidates[k];
    if (candidates.length === 1 && groups.length === 1 && !hasDesc(candidates[0], 'img,video,[data-testid="tweetPhoto"],[data-testid="videoPlayer"]')) return candidates[0];
    return null;
  }
  function applyVideoDownloadButtons() {
    try {
      var cfg = getConfig();
      if (typeof document === "undefined" || !document.querySelectorAll) return;
      if (cfg.enabled === false || cfg.showVideoDownloadButton === false) { document.querySelectorAll('[data-xgate-dl-btn]').forEach(function (b) { b.remove(); }); return; }
      tweetArticles().forEach(function (art) {
        var post = postContextFromArticle(art);
        if (!post && art.querySelectorAll) {
          try { var allLinks = art.querySelectorAll('a[href*="/status/"]'); for (var li = 0; li < allLinks.length; li++) { var lh = allLinks[li].getAttribute ? allLinks[li].getAttribute("href") || "" : (allLinks[li].href || ""); var lm = /\/([^\/]+)\/status\/(\d+)/.exec(lh); if (lm) { post = { id: lm[2], handle: safeDecodeComponent(lm[1]), text: "" }; break; } } } catch (_) {}
        }
        if (!post) return;
        var info = videoMediaMap.get(post.id) || findArticleVideoFallback(art);
        if (!info) return;
        var group = findEngagementGroup(art);
        var parent = group && group.appendChild ? group : null;
        if (!parent) { var caret = art.querySelector('[data-testid="caret"]'); parent = caret && caret.parentNode; if (!caret || !parent || !parent.appendChild) return; }
        var existingDl = art.querySelector && art.querySelector('[data-xgate-dl-btn]');
        if (existingDl && existingDl.parentNode === parent) return;
        if (existingDl && existingDl.parentNode !== parent) { if (existingDl.remove) existingDl.remove(); else if (existingDl.parentNode && existingDl.parentNode.removeChild) existingDl.parentNode.removeChild(existingDl); }
        if (parent.querySelector && parent.querySelector('[data-xgate-dl-btn]')) return;
        var button = document.createElement("button");
        button.type = "button";
        button.setAttribute("data-xgate-dl-btn", "1");
        button.setAttribute("aria-label", "Download video");
        button.setAttribute("title", "Download video" + (info.label ? " (" + info.label + ")" : ""));
        button.textContent = "↓";
        if (parent === group) {
          button.style.cssText = "position:relative;margin-left:6px;flex:0 0 auto;width:28px;height:28px;min-width:28px;min-height:28px;padding:0;border:1px solid rgba(88, 166, 255, 0.45);border-radius:999px;background:rgba(29, 155, 240, 0.14);color:rgba(88, 166, 255, 0.96);display:flex;align-items:center;justify-content:center;cursor:pointer;z-index:10;opacity:0.95;vertical-align:middle;font-size:14px;line-height:1;";
        } else {
          button.style.cssText = "position:absolute;right:calc(60px + env(safe-area-inset-right, 0px));top:50%;transform:translateY(-50%);width:28px;height:28px;min-width:28px;min-height:28px;padding:0;margin:0;border:1px solid rgba(88, 166, 255, 0.45);border-radius:999px;background:rgba(29, 155, 240, 0.14);color:rgba(88, 166, 255, 0.96);display:flex;align-items:center;justify-content:center;cursor:pointer;z-index:10;opacity:0.95;vertical-align:middle;font-size:14px;line-height:1;";
          var position = window.getComputedStyle ? window.getComputedStyle(parent).position : parent.style.position;
          if (!position || position === "static") parent.style.position = "relative";
        }
        ["touchstart", "pointerdown", "pointerup", "mousedown", "mouseup"].forEach(function (type) {
          button.addEventListener(type, function (e) { e.stopPropagation(); e.stopImmediatePropagation(); });
        });
        var lastDownloadAt = 0;
        function doDownload(e) {
          if (e) { e.preventDefault(); e.stopPropagation(); if (e.stopImmediatePropagation) e.stopImmediatePropagation(); }
          var now = Date.now(); if (now - lastDownloadAt < 400) return; lastDownloadAt = now;
          var fresh = videoMediaMap.get(post.id) || findArticleVideoFallback(art);
          if (!fresh) return;
          postMessage({ type: "downloadVideo", tweetId: post.id, url: fresh.url, label: fresh.label, handle: post.handle, isGif: !!fresh.isGif });
        }
        button.addEventListener("touchend", doDownload);
        button.addEventListener("click", doDownload);
        parent.appendChild(button);
      });
    } catch (_) {}
  }
  function annotateArticles() { applyQuickBlockButtons(); applyVideoDownloadButtons(); }
  function applyQuickBlockButtons() {
    try {
      var cfg = getConfig();
      if (cfg.enabled === false || cfg.showInFeedQuickBlock === false || typeof document === "undefined" || !document.querySelectorAll) { removeQuickBlockButtons(); return; }
      tweetArticles().forEach(function (art) {
        var post = postContextFromArticle(art);
        if (!post) return;
        var group = findEngagementGroup(art);
        var caret = art.querySelector('[data-testid="caret"]');
        var parent = (group && group.appendChild) ? group : (caret && caret.parentNode);
        if (!parent || !parent.appendChild) return;
        var existingQb = art.querySelector && art.querySelector(".xgate-qb-btn");
        if (existingQb && existingQb.parentNode === parent) { art.setAttribute("data-xgate-qb", "1"); return; }
        if (existingQb && existingQb.parentNode !== parent) { if (existingQb.remove) existingQb.remove(); else if (existingQb.parentNode && existingQb.parentNode.removeChild) existingQb.parentNode.removeChild(existingQb); }
        if (art.getAttribute("data-xgate-qb") === "1" && existingQb && existingQb.parentNode === parent) return;
        if (parent.querySelector && parent.querySelector(".xgate-qb-btn")) { art.setAttribute("data-xgate-qb", "1"); return; }
        var button = document.createElement("button");
        button.type = "button";
        button.className = "xgate-qb-btn";
        button.setAttribute("aria-label", "Quick block post");
        button.setAttribute("title", "Quick block post");
        button.innerHTML = '<svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" aria-hidden="true"><circle cx="12" cy="12" r="8"></circle><path d="M5 19L19 5"></path></svg>';
        var qbIsInlineGroup = (parent === group);
        button.style.cssText = (qbIsInlineGroup ? "position:relative;margin-left:6px;flex:0 0 auto;" : "position:absolute;right:calc(30px + env(safe-area-inset-right, 0px));top:50%;transform:translateY(-50%);") + "width:28px;height:28px;min-width:28px;min-height:28px;padding:0;margin-top:0;margin-bottom:0;margin-right:0;border:1px solid rgba(255,255,255,0.35);border-radius:999px;background:rgba(255,255,255,0.08);color:rgba(255,255,255,0.65);display:flex;align-items:center;justify-content:center;cursor:pointer;z-index:20;opacity:0.9;vertical-align:middle;";
        if (!qbIsInlineGroup) {
          var position = window.getComputedStyle ? window.getComputedStyle(parent).position : parent.style.position;
          if (!position || position === "static") parent.style.position = "relative";
        }
        ["touchstart", "pointerdown", "pointerup", "mousedown", "mouseup"].forEach(function (type) {
          button.addEventListener(type, function (e) { e.stopPropagation(); e.stopImmediatePropagation(); });
        });
        var lastQbAt = 0;
        function doQuickBlock(e) {
          if (e) { e.preventDefault(); e.stopPropagation(); if (e.stopImmediatePropagation) e.stopImmediatePropagation(); }
          var now = Date.now(); if (now - lastQbAt < 400) return; lastQbAt = now;
          var freshPost = postContextFromArticle(art) || post;
          postMessage({ type: "quickBlockPost", post: freshPost });
        }
        button.addEventListener("touchend", doQuickBlock);
        button.addEventListener("click", doQuickBlock);
        parent.appendChild(button);
        art.setAttribute("data-xgate-qb", "1");
      });
    } catch (_) {}
  }
  var activePostTrackingStarted = false, lastActivePostID = "", lastActivePostText = "", lastActivePostMissing = true, lastActivePostVideo = "";
  function findDocumentVideoFallback(tweetId) {
    if (typeof document === "undefined" || !document.querySelectorAll) return null;
    try {
      var els = document.querySelectorAll("video");
      if (!els || !els.length) return null;
      function srcOf(el) {
        var src = el.currentSrc || "";
        if (!src && el.getAttribute) { try { src = el.getAttribute("src") || ""; } catch (_) {} }
        if (!src && typeof el.src === "string") src = el.src;
        if (!src && el.querySelectorAll) { try { var sources = el.querySelectorAll("source"); for (var s = 0; s < sources.length; s++) { var ss = sources[s].getAttribute ? sources[s].getAttribute("src") || "" : ""; if (ss) { src = ss; break; } } } catch (_) {} }
        return src;
      }
      function make(src) { return /^https:\/\/video\.twimg\.com\//.test(src) && /\.mp4(\?|$)/.test(src) ? { url: src, label: parseVideoResolution(src).label, isGif: false } : null; }
      if (els.length === 1) { var sole = make(srcOf(els[0])); if (sole) return sole; }
      for (var i = 0; i < els.length; i++) {
        var el = els[i]; if (!el || !el.closest) continue;
        var art = el.closest('article[data-testid="tweet"]') || el.closest("article"); if (!art || !art.querySelectorAll) continue;
        var links = art.querySelectorAll('a[href*="/status/"]'); var linked = false;
        for (var j = 0; j < links.length; j++) { var href = links[j].getAttribute ? links[j].getAttribute("href") || "" : ""; if (!tweetId || href.indexOf("/status/" + tweetId) >= 0) { linked = true; break; } }
        if (!linked) continue;
        var found = make(srcOf(el)); if (found) return found;
      }
    } catch (_) {}
    return null;
  }
  function videoSrcOfElement(v) {
    var src = v.currentSrc || "";
    if (!src && v.getAttribute) { try { src = v.getAttribute("src") || ""; } catch (_) {} }
    if (!src && typeof v.src === "string") src = v.src;
    if (!src && v.querySelectorAll) { try { var ss = v.querySelectorAll("source"); for (var i = 0; i < ss.length; i++) { var s = ss[i].getAttribute ? ss[i].getAttribute("src") || "" : ""; if (s) { src = s; break; } } } catch (_) {} }
    return src;
  }
  function videoInfoFromSrc(src) { return /^https:\/\/video\.twimg\.com\//.test(src || "") && /\.mp4(\?|$)/.test(src || "") ? { url: src, label: parseVideoResolution(src).label, isGif: false } : null; }
  function collectVideoElements() {
    var seen = [], out = [];
    function addList(list) { if (!list) return; for (var i = 0; i < list.length; i++) { if (list[i] && seen.indexOf(list[i]) < 0) { seen.push(list[i]); out.push(list[i]); } } }
    try { if (typeof document !== "undefined" && document.querySelectorAll) { addList(document.querySelectorAll("video")); addList(document.querySelectorAll('[role="dialog"] video')); addList(document.querySelectorAll('[data-testid="videoPlayer"] video')); } } catch (_) {}
    return out;
  }
  function findPlayingOrModalVideo() {
    var vids = collectVideoElements(); if (!vids.length) return null;
    for (var fi = 0; fi < vids.length; fi++) { var fv = vids[fi]; if (fv && fv.webkitDisplayingFullscreen === true) return fv; }
    for (var i = 0; i < vids.length; i++) { var v = vids[i]; if (v && !v.paused && !v.ended && v.readyState >= 2) return v; }
    for (var j = 0; j < vids.length; j++) { var mv = vids[j]; if (!mv) continue; var inModal = false; try { inModal = !!(mv.closest && (mv.closest('[role="dialog"]') || mv.closest('[data-testid="videoPlayer"]'))); } catch (_) {} if (inModal && mv.readyState >= 2) return mv; }
    return null;
  }
  function findVisibleVideoArticle() {
    try {
      var arts = tweetArticles();
      if (!arts.length) return null;
      var vh = (typeof window !== "undefined" && window.innerHeight) ? window.innerHeight : 844;
      var best = null, bestDist = 1e9;
      for (var i = 0; i < arts.length; i++) {
        var art = arts[i];
        var pc = postContextFromArticle(art);
        if (!pc || !pc.id) continue;
        var info = videoMediaMap.get(pc.id) || findArticleVideoFallback(art);
        if (!info) continue;
        if (typeof art.getBoundingClientRect === "function") {
          var rect = art.getBoundingClientRect();
          if (rect.height <= 0 || rect.bottom < 0 || rect.top > vh) continue;
          var mid = (rect.top + rect.bottom) / 2;
          var dist = Math.abs(mid - vh / 2);
          if (dist < bestDist) { bestDist = dist; best = { id: pc.id, handle: pc.handle || "", text: pc.text || "", info: info }; }
        } else if (!best) {
          best = { id: pc.id, handle: pc.handle || "", text: pc.text || "", info: info };
        }
      }
      return best;
    } catch (_) { return null; }
  }
  function resolvePlayingVideo(v) {
    if (!v) return null;
    try {
      if (v.closest) { var art = v.closest('article[data-testid="tweet"]') || v.closest("article"); if (art) { var pc = postContextFromArticle(art); if (pc && pc.id) { var info = videoMediaMap.get(pc.id) || (pc.videoUrl ? { url: pc.videoUrl, label: pc.videoLabel || "" } : null) || findArticleVideoFallback(art); if (info) return { id: pc.id, handle: pc.handle || "", text: pc.text || "", info: info }; } } }
      var container = null; try { container = v.closest && (v.closest('[role="dialog"]') || v.closest('[data-testid="videoPlayer"]')); } catch (_) {}
      var scope = container || (v.parentNode || null);
      if (scope && scope.querySelectorAll) { var links = scope.querySelectorAll('a[href*="/status/"]'); for (var i = 0; i < links.length; i++) { var href = links[i].getAttribute ? links[i].getAttribute("href") || "" : (links[i].href || ""); var m = /\/([^\/]+)\/status\/(\d+)/.exec(href); if (m) { var info2 = videoMediaMap.get(m[2]); if (info2) return { id: m[2], handle: safeDecodeComponent(m[1]), text: "", info: info2 }; } } }
    } catch (_) {}
    var direct = videoInfoFromSrc(videoSrcOfElement(v)); if (direct) { try { if (v.closest) { var a2 = v.closest('article[data-testid="tweet"]') || v.closest("article"); if (a2) { var pc2 = postContextFromArticle(a2); if (pc2 && pc2.id) return { id: pc2.id, handle: pc2.handle || "", text: pc2.text || "", info: direct }; } } } catch (_) {} }
    return direct ? { id: "", handle: "", text: "", info: direct } : null;
  }
  function emitActivePost(id, handle, text, avinfo) {
    var videoUrl = avinfo ? avinfo.url : "";
    if (!lastActivePostMissing && id === lastActivePostID && text === lastActivePostText && videoUrl === lastActivePostVideo) return;
    var activePost = { id: id, tweetId: id, handle: handle, text: text, snippet: text.slice(0, 80), url: typeof window !== "undefined" && window.location ? window.location.href : "" };
    if (avinfo) { activePost.videoUrl = avinfo.url; activePost.videoLabel = avinfo.label; activePost.videoResolution = avinfo.label; }
    postMessage({ type: "activePost", post: activePost });
    lastActivePostID = id; lastActivePostText = text; lastActivePostVideo = videoUrl; lastActivePostMissing = false;
  }
  var activePinnedListId = null;
  var lastTabBarBottom = null;
  function setActivePinnedList(id) { activePinnedListId = id || null; try { if (typeof window !== "undefined") window.__XGATE_CONFIG__ = Object.assign({}, window.__XGATE_CONFIG__ || {}, { activePinnedListId: activePinnedListId }); } catch (_) {} }
  function updatePinnedTabHighlights(tablist) {
    try {
      if (!tablist || !tablist.querySelectorAll) return;
      Array.prototype.forEach.call(tablist.querySelectorAll('[role="tab"]'), function (btn) {
        if (!btn || !btn.getAttribute) return;
        var pinnedId = btn.getAttribute("data-xgate-pinned-tab");
        if (pinnedId) {
          var active = activePinnedListId === pinnedId;
          btn.style.cssText = "position:relative;flex:0 0 auto;min-width:88px;height:56px;padding:0 16px;background:transparent;border:none;display:inline-flex;align-items:center;justify-content:center;white-space:nowrap;cursor:pointer;font-size:15px;font-family:inherit;color:" + (active ? "#e7e9ea" : "rgb(113,118,123)") + ";font-weight:" + (active ? "700" : "500") + ";";
          try { btn.setAttribute("aria-selected", active ? "true" : "false"); } catch (_) {}
          var bars = btn.querySelectorAll ? btn.querySelectorAll('[data-xgate-tab-bar="1"]') : [];
          Array.prototype.forEach.call(bars || [], function (bar) { bar.style.cssText = "position:absolute;bottom:0;left:16px;right:16px;height:4px;border-radius:999px;background:#1d9bf0;display:" + (active ? "block" : "none") + ";"; });
        } else if (activePinnedListId) {
          try { btn.setAttribute("aria-selected", "false"); if (btn.style) btn.style.opacity = "0.55"; } catch (_) {}
        } else {
          try { if (btn.style) btn.style.opacity = ""; } catch (_) {}
        }
      });
    } catch (_) {}
  }
  function syncPinnedTimelineTabs() {
    try {
      if (typeof document === "undefined" || !document.querySelectorAll || typeof window === "undefined" || !window.location) return;
      var pathname = window.location.pathname || "";
      if (pathname !== "/home" && pathname !== "/") {
        Array.prototype.forEach.call(document.querySelectorAll('[data-xgate-pinned-tab]') || [], function (b) { if (b && b.remove) b.remove(); });
        lastTabBarBottom = null;
        return;
      }
      var tablists = document.querySelectorAll('[role="tablist"]');
      if (!tablists || !tablists.length) return;
      var tablist = null;
      for (var ti = 0; ti < tablists.length; ti++) {
        var tabs = tablists[ti] && tablists[ti].querySelectorAll ? tablists[ti].querySelectorAll('[role="tab"]') : [];
        var hasNative = false;
        Array.prototype.forEach.call(tabs || [], function (t) { if (t && t.getAttribute && !t.getAttribute("data-xgate-pinned-tab")) hasNative = true; });
        if (hasNative) { tablist = tablists[ti]; break; }
      }
      if (!tablist) return;
      var tabBarBottom = 0;
      try { tabBarBottom = Math.round((tablist.getBoundingClientRect ? tablist.getBoundingClientRect().bottom : 0) || 0); } catch (_) { tabBarBottom = 0; }
      if (tabBarBottom > 0 && tabBarBottom !== lastTabBarBottom) {
        lastTabBarBottom = tabBarBottom;
        postMessage({ type: "pinnedTabGeometry", tabBarBottom: tabBarBottom });
      }
      Array.prototype.forEach.call(tablist.querySelectorAll('[role="tab"]') || [], function (btn) {
        if (!btn || !btn.getAttribute || btn.getAttribute("data-xgate-pinned-tab")) return;
        if (btn.getAttribute("data-xgate-native-tab-bound") === "1") return;
        btn.setAttribute("data-xgate-native-tab-bound", "1");
        btn.addEventListener("click", function () { setActivePinnedList(null); updatePinnedTabHighlights(tablist); postMessage({ type: "selectPinnedList", listId: null, tabBarBottom: 0 }); }, { passive: true });
      });
      var cfg = getConfig();
      var pinnedLists = Array.isArray(cfg.pinnedLists) ? cfg.pinnedLists : [];
      if (pinnedLists.length > 0 && tablist.style) {
        try { tablist.style.overflowX = "auto"; tablist.style.flexWrap = "nowrap"; } catch (_) {}
      }
      var wanted = {};
      pinnedLists.forEach(function (item) { if (item && item.id != null) wanted[String(item.id)] = item; });
      Array.prototype.forEach.call(tablist.querySelectorAll('[data-xgate-pinned-tab]') || [], function (btn) {
        if (btn && btn.getAttribute && !wanted[btn.getAttribute("data-xgate-pinned-tab")]) btn.remove();
      });
      var nativeTabNames = {};
      Array.prototype.forEach.call(tablist.querySelectorAll('[role="tab"]') || [], function (t) {
        if (!t || !t.getAttribute || t.getAttribute("data-xgate-pinned-tab")) return;
        var label = String(t.textContent || "").trim().toLowerCase();
        if (!label && t.getAttribute) label = String(t.getAttribute("aria-label") || "").trim().toLowerCase();
        if (label) nativeTabNames[label] = true;
      });
      var seenTabNames = {};
      pinnedLists.forEach(function (item) {
        if (!item || item.id == null) return;
        var id = String(item.id), name = String(item.name || "");
        var normName = String(name || "").trim().toLowerCase();
        var existing = null;
        Array.prototype.forEach.call(tablist.querySelectorAll('[data-xgate-pinned-tab]') || [], function (b) { if (b && b.getAttribute && b.getAttribute("data-xgate-pinned-tab") === id) existing = b; });
        if (nativeTabNames[normName] || (normName && seenTabNames[normName])) { if (existing && existing.remove) existing.remove(); return; }
        if (normName) seenTabNames[normName] = true;
        var btn = existing;
        if (!btn) {
          btn = document.createElement("button");
          btn.type = "button";
          try { btn.setAttribute("role", "tab"); btn.setAttribute("data-xgate-pinned-tab", id); } catch (_) {}
          var lastAt = 0;
          var touchStartX = 0, touchStartY = 0;
          function doSelect(e) {
            if (e) { if (e.preventDefault) e.preventDefault(); if (e.stopPropagation) e.stopPropagation(); }
            var now = Date.now(); if (now - lastAt < 350) return; lastAt = now;
            setActivePinnedList(id); updatePinnedTabHighlights(tablist);
            var bottom = 56;
            try { bottom = Math.round((tablist.getBoundingClientRect ? tablist.getBoundingClientRect().bottom : 56) || 56); } catch (_) { bottom = 56; }
            postMessage({ type: "selectPinnedList", listId: id, tabBarBottom: bottom });
          }
          btn.addEventListener("touchstart", function (e) {
            var t = e && e.touches && e.touches[0];
            if (t) { touchStartX = t.clientX; touchStartY = t.clientY; }
          }, { passive: true });
          btn.addEventListener("touchend", function (e) {
            var t = e && e.changedTouches && e.changedTouches[0];
            if (t && (Math.abs(t.clientX - touchStartX) > 10 || Math.abs(t.clientY - touchStartY) > 10)) return;
            doSelect(e);
          });
          btn.addEventListener("click", doSelect);
          tablist.appendChild(btn);
        }
        if (btn.getAttribute("data-xgate-tab-name") !== name) {
          btn.textContent = name;
          try { btn.setAttribute("data-xgate-tab-name", name); } catch (_) {}
        }
        try { btn.setAttribute("aria-label", name); btn.setAttribute("role", "tab"); btn.setAttribute("data-xgate-pinned-tab", id); } catch (_) {}
        var bar = null;
        if (btn.querySelectorAll) { var bars2 = btn.querySelectorAll('[data-xgate-tab-bar="1"]'); if (bars2 && bars2.length) bar = bars2[0]; }
        if (!bar) { bar = document.createElement("span"); try { bar.setAttribute("data-xgate-tab-bar", "1"); } catch (_) {} btn.appendChild(bar); }
      });
      updatePinnedTabHighlights(tablist);
    } catch (_) {}
  }
  function syncActivePost() {
    if (isPageHidden()) return;
    try { syncPinnedTimelineTabs(); } catch (_) {}
    try {
      if (typeof window === "undefined" || !window.location) return;
      var pathname = window.location.pathname || "";
      var match = /\/([^\/]+)\/status\/(\d+)/.exec(pathname);
      var bare = match ? null : /\/status\/(\d+)/.exec(pathname);
      if (bare) match = [bare[0], "", bare[1]];
      if (!match) {
        var playing = findPlayingOrModalVideo();
        var resolved = (playing ? resolvePlayingVideo(playing) : null) || findVisibleVideoArticle();
        if (resolved && resolved.info) {
          var fallbackId = resolved.id || "video";
          var meta2 = organicMetadataMap.get(fallbackId);
          var text2 = String(resolved.text || (meta2 && meta2.text) || "").trim();
          emitActivePost(fallbackId, resolved.handle || (meta2 && meta2.handle) || "", text2, resolved.info);
          return;
        }
        if (!lastActivePostMissing) postMessage({ type: "activePost", post: null });
        lastActivePostID = ""; lastActivePostText = ""; lastActivePostVideo = ""; lastActivePostMissing = true;
        return;
      }
      var id = match[2], handle = match[1] ? safeDecodeComponent(match[1]) : "";
      var meta = organicMetadataMap.get(id);
      var text = String((meta && meta.text) || "").trim();
      if (!text && typeof document !== "undefined" && document.querySelectorAll) {
        var articles = tweetArticles();
        for (var i = 0; i < articles.length; i++) {
          var candidate = postContextFromArticle(articles[i]);
          if (candidate && candidate.id === id) { text = candidate.text; break; }
        }
      }
      var avinfo = videoMediaMap.get(id) || findDocumentVideoFallback(id);
      emitActivePost(id, handle, text, avinfo);
    } catch (_) {}
  }
  function startActivePostTracking() {
    if (activePostTrackingStarted || typeof window === "undefined") return;
    activePostTrackingStarted = true;
    syncActivePost();
    function hookHistory(method) {
      try {
        var original = window.history && window.history[method];
        if (typeof original !== "function" || original.__xgatePatched) return;
        var wrapped = function () { var result = original.apply(this, arguments); syncActivePost(); return result; };
        wrapped.__xgatePatched = true;
        window.history[method] = wrapped;
      } catch (_) {}
    }
    hookHistory("pushState"); hookHistory("replaceState");
    if (window.addEventListener) window.addEventListener("popstate", syncActivePost);
    try { if (typeof document !== "undefined" && document.addEventListener) { document.addEventListener("play", syncActivePost, true); document.addEventListener("playing", syncActivePost, true); document.addEventListener("loadedmetadata", syncActivePost, true); } } catch (_) {}
    try {
      if (typeof document !== "undefined" && document.addEventListener) {
        document.addEventListener("webkitbeginfullscreen", function () { postMessage({ type: "videoFullscreen", active: true }); syncActivePost(); }, true);
        document.addEventListener("webkitendfullscreen", function () { postMessage({ type: "videoFullscreen", active: false }); syncActivePost(); }, true);
        document.addEventListener("fullscreenchange", function () {
          var active = false;
          try { active = Boolean(document.fullscreenElement || document.webkitFullscreenElement); } catch (_) { active = false; }
          postMessage({ type: "videoFullscreen", active: active });
          syncActivePost();
        }, true);
      }
    } catch (_) {}
    if (typeof window.setInterval === "function") window.setInterval(syncActivePost, 2500);
  }
  var api = { isPageHidden: isPageHidden, sniffGraphQLParams: typeof sniffGraphQLParams !== "undefined" ? sniffGraphQLParams : null, getPendingNativeSearch: function () { return pendingNativeSearch; }, findEngagementGroup: typeof findEngagementGroup !== "undefined" ? findEngagementGroup : null, parseVideoResolution: parseVideoResolution, selectVideoVariant: selectVideoVariant, processTweetVideoMedia: processTweetVideoMedia, findArticleVideoFallback: findArticleVideoFallback, parseUser: parseUser, unwrapTweetResult: unwrapTweetResult, parseSearchTimeline: parseSearchTimeline, PUBLIC_WEB_BEARER: PUBLIC_WEB_BEARER, findDocumentVideoFallback: findDocumentVideoFallback, syncActivePost: syncActivePost, syncPinnedTimelineTabs: syncPinnedTimelineTabs, extractTweetText: extractTweetText, meaningfulTextLength: meaningfulTextLength, isOrganicWorthy: isOrganicWorthy, videoMediaMap: videoMediaMap, annotateArticles: typeof annotateArticles !== "undefined" ? annotateArticles : null, extractPostContext: typeof postContextFromArticle !== "undefined" ? postContextFromArticle : null, applyVideoDownloadButtons: typeof applyVideoDownloadButtons !== "undefined" ? applyVideoDownloadButtons : null, applyQuickBlockButtons: typeof applyQuickBlockButtons !== "undefined" ? applyQuickBlockButtons : null, isTelemetryURL: isTelemetryURL, isExtraBlockedURL: isExtraBlockedURL, filterGraphQLPayload: filterGraphQLPayload, detectSurface: detectSurface, isGraphQLOrTimeline: isGraphQLOrTimeline, isPromotedEntry: isPromotedEntry, isClutterEntry: isClutterEntry, matchesSlop: matchesSlop, getConfig: getConfig, DEFAULT_CONFIG: DEFAULT_CONFIG, scoreSlop: scoreSlop, isMuted: isMuted, containsWholeWord: containsWholeWord, isValidRegex: isValidRegex, foldText: foldText, MuteEngine: MuteEngine, cleanExpandedUrl: cleanExpandedUrl, cleanLinksIn: cleanLinksIn, extractTweet: extractTweet, applyCosmeticCSS: applyCosmeticCSS, applyDomVerdicts: applyDomVerdicts, verdictMap: verdictMap, revealedIds: revealedIds, getVerdicts: function () { return Array.from(verdictMap.values()); }, resetSessionState: resetSessionState, isParody: isParody, matchFilterRule: matchFilterRule, reportedBlockedIds: reportedBlockedIds, hasCommunityNoteIn: hasCommunityNoteIn };
  try { globalThis.__XGATE_TEST_EXPORT__ = api; } catch (_) {}
  if (typeof module !== "undefined" && module.exports) module.exports = api;
  try { window.__xgate = api; } catch (_) {}
  if (typeof window === "undefined") return;
  hiddenIdSet = new Set(asList(getConfig().hiddenTweetIds));
  var domObserverStarted = false, followingClicked = false, domTimer = null;
  window.__xgateUpdateConfig = function (cfg) {
    window.__XGATE_CONFIG__ = Object.assign({}, getConfig(), cfg || {});
    if (cfg && Object.prototype.hasOwnProperty.call(cfg, "activePinnedListId")) activePinnedListId = cfg.activePinnedListId || null;
    else if (getConfig().activePinnedListId !== undefined && activePinnedListId === null) activePinnedListId = getConfig().activePinnedListId || null;
    hiddenIdSet = new Set(asList(getConfig().hiddenTweetIds));
    applyCosmeticCSS(); applyHiddenPosts();
    if (getConfig().enabled === false) { uncollapseAll(); removeQuickBlockButtons(); applyVideoDownloadButtons(); }
    else { applyDomVerdicts(); applyQuickBlockButtons(); applyVideoDownloadButtons(); }
    syncPinnedTimelineTabs(); syncActivePost(); maybeClickFollowing();
    return window.__XGATE_CONFIG__;
  };
  window.__xgateSetActivePinnedList = function (id) { setActivePinnedList(id || null); syncPinnedTimelineTabs(); };
  window.__xgateHidePost = function (id) {
    id = String(id == null ? "" : id);
    if (!id) return;
    hiddenIdSet.add(id);
    applyHiddenPosts();
  };
  window.__xgateApplyVerdicts = function (list) { (list || []).forEach(function (v) { if (v && v.id) verdictMap.set(String(v.id), v); }); applyDomVerdicts(); };
  var layoutSyncTimer = null;
  function scheduleLayoutSync() {
    try {
      if (layoutSyncTimer) clearTimeout(layoutSyncTimer);
      layoutSyncTimer = setTimeout(function () { layoutSyncTimer = null; try { window.__xgateSyncLayout(); } catch (_) {} }, 150);
    } catch (_) {}
  }
  window.__xgateSyncLayout = function () {
    if (isPageHidden()) return;
    try { syncActivePost(); } catch (_) {}
    try { syncPinnedTimelineTabs(); } catch (_) {}
    try { applyVideoDownloadButtons(); } catch (_) {}
    try { applyQuickBlockButtons(); } catch (_) {}
    try { applyHiddenPosts(); } catch (_) {}
    try { applyDomVerdicts(); } catch (_) {}
  };
  try {
    if (window.addEventListener) {
      window.addEventListener("resize", scheduleLayoutSync, { passive: true });
      window.addEventListener("orientationchange", scheduleLayoutSync, { passive: true });
    }
    if (typeof document !== "undefined" && document.addEventListener) document.addEventListener("visibilitychange", function () { if (!document.hidden) scheduleLayoutSync(); }, { passive: true });
  } catch (_) {}
  window.__xgateNavigate = function (url) { try { var u = new URL(String(url)); var h = u.host; if (h === "x.com" || h.endsWith(".x.com") || h === "twitter.com" || h.endsWith(".twitter.com")) { window.location.href = u.href; return true; } } catch (_) {} return false; };
  function maybeClickFollowing() {
    try {
      if (followingClicked || !getConfig().defaultFollowing || typeof document === "undefined") return;
      if (window.location.pathname !== "/home") return;
      var tabs = document.querySelectorAll('[role="tab"]');
      for (var i = 0; i < tabs.length; i++) {
        if ((tabs[i].textContent || "").trim() === "Following" && tabs[i].getAttribute("aria-selected") !== "true") { tabs[i].click(); followingClicked = true; return; }
      }
    } catch (_) {}
  }
  function startDomObserver() {
    try {
      if (domObserverStarted || typeof document === "undefined" || typeof MutationObserver === "undefined" || !document.body) return;
      domObserverStarted = true;
      var obs = new MutationObserver(function (mutations) { if (isPageHidden()) return; var relevant = false; (mutations || []).forEach(function (m) { [m.addedNodes, m.removedNodes].forEach(function (list) { Array.prototype.forEach.call(list || [], function (n) { if (!n || n.nodeType !== 1) return; var dt = n.getAttribute ? n.getAttribute("data-testid") : ""; if (n.tagName === "ARTICLE" || n.tagName === "VIDEO" || dt === "caret" || dt === "videoPlayer" || dt === "videoComponent" || (n.getAttribute && n.getAttribute("role") === "tablist") || (n.querySelector && (n.querySelector('article, [data-testid="caret"], video, [data-testid="videoPlayer"], [data-testid="videoComponent"]') || n.querySelector('[role="tablist"]')))) relevant = true; }); }); }); if (!relevant) return; if (domTimer) return; domTimer = setTimeout(function () { domTimer = null; applyHiddenPosts(); applyDomVerdicts(); applyQuickBlockButtons(); applyVideoDownloadButtons(); syncPinnedTimelineTabs(); syncActivePost(); }, 300); });
      obs.observe(document.body, { childList: true, subtree: true });
    } catch (_) {}
  }
  try { if (window.navigator && window.navigator.serviceWorker && typeof window.navigator.serviceWorker.register === "function") window.navigator.serviceWorker.register = function () { return Promise.resolve({ scope: "/", unregister: function () { return Promise.resolve(true); } }); }; } catch (_) {}
  function urlOf(input) { try { if (typeof input === "string") return input; if (input instanceof URL) return input.href; if (input && input.url) return String(input.url); } catch (_) {} return ""; }
  function isPromotedContent(u) { return u.indexOf("/1.1/promoted_content/") >= 0 || u.indexOf("/i/api/1.1/promoted_content/") >= 0; }
  function isExtraBlockedURL(u) {
    if (!u || u.indexOf("/graphql/") >= 0) return false;
    return asList(getConfig().extraBlockedURLs).some(function (sub) { return sub && u.indexOf(String(sub)) >= 0; });
  }
  function isTelemetryURL(u) { return u.indexOf("/1.1/jot/client_event") >= 0 || u.indexOf("/1.1/traffic/beacon-list.json") >= 0 || isExtraBlockedURL(u); }
  function isTimelineURL(u) { return isGraphQLOrTimeline(u); }
  if (typeof window.fetch === "function" && !window.fetch.__xgatePatched) {
    var origFetch = window.fetch.bind(window);
    var patchedFetch = function (input, init) {
      var u = urlOf(input);
      sniffGraphQLParams(u);
      if (searchBypassDepth > 0) return origFetch(input, init);
      if (isPromotedContent(u) && getConfig().enabled !== false && getConfig().stripAds) { reportEvent({ reason: "ad", category: "ad", entryId: "", handle: "", snippet: "promoted_content stubbed", tweetId: "", score: undefined, surface: surfaceForUrl(u) }); return Promise.resolve(new Response("{}", { status: 200, headers: { "content-type": "application/json" } })); }
      if (getConfig().enabled !== false && isExtraBlockedURL(u)) { postMessage({ type: "blocked", category: "tracker", url: u, reason: "filter-list", handle: "", snippet: "filter-list", tweetId: "", score: undefined, surface: surfaceForUrl(u) }); return Promise.resolve(new Response("{}", { status: 200, headers: { "content-type": "application/json" } })); }
      if (getConfig().enabled !== false && isTelemetryURL(u) && getConfig().stripTelemetry) { postMessage({ type: "blocked", category: "tracker", url: u, reason: "telemetry", handle: "", snippet: "telemetry", tweetId: "", score: undefined, surface: surfaceForUrl(u) }); return Promise.resolve(new Response("{}", { status: 200, headers: { "content-type": "application/json" } })); }
      return origFetch(input, init).then(function (res) {
        if (!isTimelineURL(u) || !res.ok || getConfig().enabled === false) return res;
        var ct = ""; try { ct = (res.headers.get("content-type") || "").toLowerCase(); } catch (_) {}
        if (ct.indexOf("json") < 0) return res;
        var clone; try { clone = res.clone(); } catch (_) { return res; }
        return clone.text().then(function (text) {
          var parsed, result; try { parsed = JSON.parse(text); result = filterGraphQLPayload(parsed, null, { url: u }); } catch (_) { return res; }
          if (result.removedCount > 0) reportStats(result);
          if (result.removedCount === 0 && !result.mutated) return res;
          var headers = new Headers(res.headers); headers.delete("content-length"); headers.delete("content-encoding"); headers.delete("transfer-encoding");
          return new Response(JSON.stringify(result.filtered), { status: res.status, statusText: res.statusText, headers: headers });
        }).catch(function () { return res; });
      });
    };
    patchedFetch.__xgatePatched = true; window.fetch = patchedFetch;
  }
  var searchBypassDepth = 0;
  function sniffGraphQLParams(u) { try { var s = String(u || ""); var m = /(?:\/i\/api)?\/graphql\/([^/]+)\/SearchTimeline/.exec(s); if (m) { window.__xgateSearchQid = m[1]; try { if (window.sessionStorage) window.sessionStorage.setItem("__xgate_search_qid", m[1]); } catch (_) {} } if (/(?:\/i\/api)?\/graphql\/[^/]+\/(?:SearchTimeline|HomeTimeline|HomeLatestTimeline|TweetDetail)/.test(s)) { var feat = null; try { feat = new URL(s).searchParams.get("features"); } catch (_) { var fm = /[?&]features=([^&]*)/.exec(s); if (fm) { try { feat = decodeURIComponent(fm[1]); } catch (_) { feat = fm[1]; } } } if (feat) { window.__xgateGraphQLFeatures = feat; try { if (window.sessionStorage) window.sessionStorage.setItem("__xgate_gql_features", feat); } catch (_) {} } } } catch (_) {} }
  function sniffSearchQid(u) { sniffGraphQLParams(u); }
  window.__xgateSearchTopic = async function (requestId, rawQuery, productsArrayOrCsv, count) {
    var products = Array.isArray(productsArrayOrCsv) ? productsArrayOrCsv.map(String) : String(productsArrayOrCsv == null ? "Top" : productsArrayOrCsv).split(/[\s,]+/).filter(Boolean);
    if (!products.length) products = ["Top"];
    try { if (!window.__xgateSearchQid && window.sessionStorage) window.__xgateSearchQid = window.sessionStorage.getItem("__xgate_search_qid") || ""; } catch (_) {}
    try { if (!window.__xgateGraphQLFeatures && window.sessionStorage) window.__xgateGraphQLFeatures = window.sessionStorage.getItem("__xgate_gql_features") || ""; } catch (_) {}
    var qid = window.__xgateSearchQid || "3fEctOs2-FvTB7_mvm1hrQ";
    function postResult(payload) {
      // Canonical handler is "xGate" (registered by XWebView); postMessage() uses it.
      // Keep the lowercase fallback only for harnesses registering "xgate".
      try { postMessage(payload); } catch (_) {}
      try { if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.xgate && window.webkit.messageHandlers.xgate !== window.webkit.messageHandlers.xGate) window.webkit.messageHandlers.xgate.postMessage(payload); } catch (_) {}
    }
    try {
      var ct0 = ""; try { var m = /(?:^|;\s*)ct0=([^;]*)/.exec(document.cookie || ""); if (m) ct0 = decodeURIComponent(m[1]); } catch (_) {}
      var doFetch = (typeof origFetch === "function") ? origFetch : window.fetch.bind(window);
      var mergedUsers = [], mergedTweets = [], seenU = {}, seenT = {}, lastStatus = 0, lastError = "", anyOK = false;
      for (var pi = 0; pi < products.length; pi++) {
        var vars = {
          rawQuery: String(rawQuery || ""),
          count: count,
          querySource: "typed_query",
          product: products[pi],
          withGrokTranslatedBio: true,
          withQuickPromoteEligibilityTweetFields: false
        };
        var url = "https://x.com/i/api/graphql/" + qid + "/SearchTimeline?variables=" + encodeURIComponent(JSON.stringify(vars));
        if (window.__xgateGraphQLFeatures) url += "&features=" + encodeURIComponent(window.__xgateGraphQLFeatures);
        searchBypassDepth++;
        var res = await doFetch(url, { method: "GET", credentials: "include", headers: { "authorization": "Bearer " + PUBLIC_WEB_BEARER, "x-csrf-token": ct0, "x-twitter-active-user": "yes", "x-twitter-auth-type": "OAuth2Session" } });
        searchBypassDepth--;
        lastStatus = res.status; anyOK = anyOK || !!res.ok;
        var parsed = null, rawText = "";
        try { rawText = await res.text(); parsed = JSON.parse(rawText); } catch (_) { parsed = null; }
        if (!res.ok) {
          var errText = rawText;
          try { if (isObj(parsed) && parsed.errors) errText = JSON.stringify(parsed.errors); } catch (_) {}
          lastError = "HTTP " + res.status + (errText ? ": " + String(errText).slice(0, 200) : "");
        }
        var part = parsed ? parseSearchTimeline(parsed) : { users: [], tweets: [] };
        part.users.forEach(function (u) { var k = String(u.handle || "").toLowerCase(); if (!k) return; if (seenU[k]) { var existing = mergedUsers.filter(function (x) { return String(x.handle || "").toLowerCase() === k; })[0]; if (existing && u.source === "people" && existing.source !== "people") existing.source = "people"; return; } seenU[k] = true; mergedUsers.push(u); });
        part.tweets.forEach(function (t) { if (t.id && !seenT[t.id]) { seenT[t.id] = true; mergedTweets.push(t); } });
      }
      if (ct0 && (!anyOK || (mergedUsers.length === 0 && mergedTweets.length === 0)) && typeof window !== "undefined" && window.location && window.location.hostname && /x\.com|twitter\.com/.test(window.location.hostname)) {
        writePendingSearch({ requestId: requestId, query: rawQuery, startedAt: Date.now() });
        var targetUrl = "https://x.com/search?q=" + encodeURIComponent(rawQuery) + "&f=" + (products.indexOf("Latest") >= 0 ? "live" : "top");
        try { if (typeof window.__xgateNavigate === "function") window.__xgateNavigate(targetUrl); else window.location.href = targetUrl; } catch (_) { try { window.location.href = targetUrl; } catch (_) {} }
        try { startPendingSearchWatcher(); } catch (_) {}
        return { users: mergedUsers, tweets: mergedTweets };
      }
      var allFailed = !anyOK;
      var emptyWithError = anyOK && mergedUsers.length === 0 && mergedTweets.length === 0 && !!lastError;
      var failed = allFailed || emptyWithError;
      var bestStatus = failed ? lastStatus : (anyOK ? 200 : lastStatus);
      var payload = { type: "topicSearchResult", requestId: requestId, query: rawQuery, ok: !failed, status: bestStatus, users: mergedUsers, tweets: mergedTweets };
      if (failed) payload.error = lastError;
      postResult(payload);
      return { users: mergedUsers, tweets: mergedTweets };
    } catch (err) {
      if (searchBypassDepth > 0) searchBypassDepth--;
      postResult({ type: "topicSearchResult", requestId: requestId, query: rawQuery, ok: false, error: String(err && err.message ? err.message : err), status: 0, users: [], tweets: [] });
      return { users: [], tweets: [] };
    }
  };
  api.__xgateSearchTopic = window.__xgateSearchTopic;
  /* ---------- X Lists (2026 native GraphQL client) ---------- */
  var XLIST_RELAY_PV = {
    __relay_internal__pv__xclientsfeaturesappviewerisloggedinrelayprovider: true,
    __relay_internal__pv__xclientsfeaturesappviewercansendmoneyrelayprovider: false,
    __relay_internal__pv__xclientsfeaturestweetcomponentssupplementaryframeenabledrelayprovider: true,
    __relay_internal__pv__xclientsfeaturestweetliveeventpostcontextliveeventpostcontextenabledrelayprovider: true,
    __relay_internal__pv__xclientsfeaturestweetcomponentspostctapostctafetchenabledrelayprovider: true,
    __relay_internal__pv__xclientsfeaturestweetsportspostcontextenabledrelayprovider: true,
    __relay_internal__pv__replydownvoteenabledrelayprovider: true,
    __relay_internal__pv__xclientsfeaturestweetcomponentsgrokanalyzepostrelayprovider: false,
    __relay_internal__pv__xclientsfeaturestranslationnoteautotranslationenabledrelayprovider: true,
    __relay_internal__pv__brandpartnerlabelenabledrelayprovider: true,
    __relay_internal__pv__xclientsfeaturestranslationgroktranslatedpostenabledrelayprovider: false,
    __relay_internal__pv__xclientsfeaturestweetcomponentsmediavideochaptersfetchenabledrelayprovider: true,
    __relay_internal__pv__brandpartnertaggingenabledrelayprovider: true,
    __relay_internal__pv__timelineuserbioautotranslationrelayprovider: false
  };
  function decodeRestId(node) {
    if (!isObj(node)) return "";
    var direct = String(node.rest_id || node.id_str || "");
    if (direct) return direct;
    if (typeof node.id === "string" && node.id) {
      try { var decoded = atob(node.id); var m = /:(\d+)$/.exec(decoded); if (m) return m[1]; } catch (_) {}
    }
    return "";
  }
  function readCt0() { try { var m = /(?:^|;\s*)ct0=([^;]*)/.exec(document.cookie || ""); if (m) return decodeURIComponent(m[1]); } catch (_) {} return ""; }
  async function xListGraphQL(qid, op, baseVars, isPost, includeRelayPv) {
    var ct0 = readCt0();
    var vars = {};
    if (includeRelayPv) Object.keys(XLIST_RELAY_PV).forEach(function (k) { vars[k] = XLIST_RELAY_PV[k]; });
    Object.keys(baseVars || {}).forEach(function (k) { vars[k] = baseVars[k]; });
    var doFetch = (typeof origFetch === "function") ? origFetch : window.fetch.bind(window);
    var headers = { "authorization": "Bearer " + PUBLIC_WEB_BEARER, "x-csrf-token": ct0, "x-twitter-active-user": "yes", "x-twitter-auth-type": "OAuth2Session" };
    for (var attempt = 0; attempt <= 8; attempt++) {
      var url = "https://api.x.com/graphql/" + qid + "/" + op;
      var init = { method: isPost ? "POST" : "GET", credentials: "include", headers: Object.assign({}, headers) };
      if (isPost) { init.headers["content-type"] = "application/json"; init.body = JSON.stringify({ queryId: qid, variables: vars }); }
      else url += "?variables=" + encodeURIComponent(JSON.stringify(vars));
      searchBypassDepth++;
      var res;
      try { res = await doFetch(url, init); } finally { searchBypassDepth--; }
      var json = null;
      try { json = await res.json(); } catch (_) { try { json = JSON.parse(await res.text()); } catch (_) { json = null; } }
      if (res.status === 422 && isObj(json) && Array.isArray(json.errors)) {
        var filled = false;
        json.errors.forEach(function (e) {
          if (isObj(e) && Array.isArray(e.path) && e.path[0] === "variable" && e.path[1] && vars[e.path[1]] === undefined) {
            vars[e.path[1]] = /loggedin|enabled|identity/i.test(String(e.path[1])) ? true : false; filled = true;
          }
        });
        if (filled && attempt < 8) continue;
      }
      if (!res.ok) throw new Error("HTTP " + res.status + (isObj(json) && json.errors ? ": " + JSON.stringify(json.errors).slice(0, 200) : ""));
      if (isObj(json) && Array.isArray(json.errors) && json.errors.length > 0 && (!isObj(json.data) || Object.keys(json.data).length === 0)) throw new Error(String(json.errors[0].message || "GraphQL error"));
      return json;
    }
    throw new Error("HTTP 422: variable retry exhausted");
  }
  function extractGraphQLError(json, dataField, expectedTypename) {
    if (dataField && expectedTypename) {
      if (!isObj(json) || !isObj(json.data) || !isObj(json.data[dataField])) {
        if (isObj(json) && Array.isArray(json.errors) && json.errors.length > 0 && json.errors[0]) return String(json.errors[0].message || json.errors[0].reason || "GraphQL error");
        return "X rejected " + dataField + " (empty response)";
      }
      var node = json.data[dataField];
      if (node.__typename && node.__typename !== expectedTypename) return String(node.reason || node.message || node.__typename + " (expected " + expectedTypename + ")");
      return "";
    }
    if (!isObj(json)) return "";
    if (Array.isArray(json.errors) && json.errors.length > 0 && json.errors[0]) return String(json.errors[0].message || json.errors[0].reason || "GraphQL error");
    return "";
  }
  function normalizeXList(l, pinnedSet) {
    if (!isObj(l)) return null;
    var id = decodeRestId(l); if (!id) return null;
    var owner = null;
    if (isObj(l.owner_results) && isObj(l.owner_results.result)) {
      var r = l.owner_results.result;
      owner = String((isObj(r.core) && r.core.screen_name) || (isObj(r.legacy) && r.legacy.screen_name) || "");
    }
    return {
      xListId: id, name: String(l.name || ""), description: String(l.description || ""),
      memberCount: Number(l.member_count || 0),
      isPrivate: String(l.accessibility || l.mode || "").toLowerCase() === "private",
      isPinned: !!(pinnedSet && pinnedSet.has(id)) || !!l.is_pinned,
      isOwnedByMe: l.is_owned !== undefined ? !!l.is_owned : (l.accessibility === "Private" || !!l.following),
      ownerHandle: owner || ""
    };
  }
  function collectXListFromPaths(node, byId, pinnedSet) {
    if (!isObj(node)) return;
    var candidates = [];
    if (isObj(node.itemContent) && isObj(node.itemContent.list)) candidates.push(node.itemContent.list);
    if (isObj(node.item) && isObj(node.item.itemContent) && isObj(node.item.itemContent.list)) candidates.push(node.item.itemContent.list);
    if (isObj(node.item) && isObj(node.item.itemContent) && isObj(node.item.itemContent.list)) candidates.push(node.item.itemContent.list);
    if (isObj(node.content) && isObj(node.content.list)) candidates.push(node.content.list);
    if (isObj(node.content) && isObj(node.content.content) && isObj(node.content.content.list)) candidates.push(node.content.content.list);
    if (isObj(node.content) && isObj(node.content.itemContent) && isObj(node.content.itemContent.list)) candidates.push(node.content.itemContent.list);
    if (isObj(node.list) && (node.list.rest_id || node.list.id_str || node.list.id)) candidates.push(node.list);
    candidates.forEach(function (l) { var n = normalizeXList(l, pinnedSet); if (n && !byId.has(n.xListId)) byId.set(n.xListId, n); });
  }
  function timelineEntries(data, pathFn) {
    try { var node = pathFn(data); if (isObj(node) && Array.isArray(node.instructions)) {
      var out = [];
      node.instructions.forEach(function (ins) { if (isObj(ins) && Array.isArray(ins.entries)) out = out.concat(ins.entries); });
      return out;
    } } catch (_) {}
    return [];
  }
  async function xListFetchLists(payload) {
    var results = await Promise.all([
      xListGraphQL("ziS1C8w4_vaO9EJ9rbOaqQ", "listsManagementQuery", { count: 100, cursor: null }, false, true),
      xListGraphQL("YCiPgPDyolyRAdJwt5roIA", "pinnedTimelinesQuery", {}, false, false)
    ]);
    var mgmt = results[0], pinnedJson = results[1];
    var pinnedSet = new Set(), pinnedRaw = [];
    try {
      var pts = pinnedJson && pinnedJson.data && pinnedJson.data.pinned_timelines && pinnedJson.data.pinned_timelines.pinned_timelines;
      (Array.isArray(pts) ? pts : []).forEach(function (item) {
        var list = isObj(item) && isObj(item.list) ? item.list : (isObj(item) && (item.rest_id || item.id_str || item.id) ? item : null);
        if (list) { var pid = decodeRestId(list); if (pid) pinnedSet.add(pid); pinnedRaw.push(list); }
      });
    } catch (_) {}
    var byId = new Map();
    timelineEntries(mgmt && mgmt.data, function (d) { return d.viewer_v2 && d.viewer_v2.list_management_timeline && d.viewer_v2.list_management_timeline.timeline; }).forEach(function (entry) {
      if (!isObj(entry)) return;
      var eid = String(entry.entry_id || entry.entryId || "");
      if (eid.indexOf("list-to-follow") >= 0) return;
      if (isObj(entry.client_event_info) && entry.client_event_info.component === "suggest_list_to_follow") return;
      if (isObj(entry.content) && isObj(entry.content.client_event_info) && entry.content.client_event_info.component === "suggest_list_to_follow") return;
      collectXListFromPaths(entry, byId, pinnedSet);
      if (isObj(entry.content) && Array.isArray(entry.content.items)) entry.content.items.forEach(function (it) { collectXListFromPaths(it, byId, pinnedSet); });
      if (isObj(entry.content) && Array.isArray(entry.content.moduleItems)) entry.content.moduleItems.forEach(function (it) { collectXListFromPaths(it, byId, pinnedSet); });
    });
    pinnedRaw.forEach(function (l) { var n = normalizeXList(l, pinnedSet); if (n && !byId.has(n.xListId)) byId.set(n.xListId, n); });
    return { lists: Array.from(byId.values()) };
  }
  async function xListFetchMembers(payload) {
    var listId = String((payload && (payload.listId || payload.id)) || "");
    var json = await xListGraphQL("_UCHq470VdjJIqYFf5IlSA", "listMembersQuery", { listId: listId, count: 100, cursor: null }, false, true);
    var members = [], seen = {};
    function addUserResult(ur) {
      if (!isObj(ur)) return;
      var pu = parseUser(ur); var uid = decodeRestId(ur);
      if (!uid || seen[uid]) return; seen[uid] = true;
      members.push({ userId: uid, handle: pu.handle, displayName: pu.name, bio: pu.bio, followers: pu.followers });
    }
    timelineEntries(json && json.data, function (d) { return d.list_by_rest_id_v2 && d.list_by_rest_id_v2.members_timeline && d.list_by_rest_id_v2.members_timeline.timeline; }).forEach(function (entry) {
      if (!isObj(entry) || !isObj(entry.content)) return;
      if (isObj(entry.content.itemContent) && isObj(entry.content.itemContent.user_results)) addUserResult(entry.content.itemContent.user_results.result);
      if (Array.isArray(entry.content.items)) entry.content.items.forEach(function (it) {
        var ur = null;
        if (isObj(it) && isObj(it.itemContent) && isObj(it.itemContent.user_results)) ur = it.itemContent.user_results.result;
        else if (isObj(it) && isObj(it.item) && isObj(it.item.itemContent) && isObj(it.item.itemContent.user_results)) ur = it.item.itemContent.user_results.result;
        else if (isObj(it) && isObj(it.content) && isObj(it.content.user_results)) ur = it.content.user_results.result;
        if (ur) addUserResult(ur);
      });
    });
    return { listId: listId, members: members };
  }
  async function xListFetchTimeline(payload) {
    var listId = String((payload && (payload.listId || payload.id)) || "");
    var json = await xListGraphQL("wC7L2s42l-PkfMkztYhJNQ", "ListTimeline", { listId: listId, count: (payload && payload.count) || 30, cursor: null }, false, true);
    var parsed = parseSearchTimeline(json);
    return { listId: listId, tweets: parsed.tweets };
  }
  async function xListResolveUser(handle) {
    var clean = String(handle || "").replace(/^@+/, "");
    var json = await xListGraphQL("gFItwaarqCVk6mXBeVywRA", "UserByScreenName", { screenName: clean, withIdentity: true, __relay_internal__pv__xclientsfeaturesappviewercansendmoneyrelayprovider: false, __relay_internal__pv__xclientsfeaturesappviewerisloggedinrelayprovider: true }, false, false);
    var wrapper = null, user = null;
    try {
      var d = json && json.data;
      if (isObj(d) && isObj(d.user_result_by_screen_name)) { wrapper = d.user_result_by_screen_name; user = wrapper.result || wrapper; }
      else if (isObj(d) && isObj(d.user_by_screen_name)) { wrapper = d.user_by_screen_name; user = wrapper.result || wrapper; }
      else if (isObj(d) && isObj(d.user)) { wrapper = d.user; user = wrapper.result || wrapper; }
    } catch (_) {}
    var uid = decodeRestId(user) || decodeRestId(wrapper);
    if (!user || !uid) throw new Error("User not found: " + clean);
    return { userId: uid, handle: parseUser(user).handle || clean };
  }
  async function xListCreate(payload) {
    payload = payload || {};
    var isPrivate = payload.isPrivate !== false;
    var json = await xListGraphQL("OWxuU7zs8eJKJ-UGhHRL3Q", "ListCreate", { name: String(payload.name || ""), description: payload.description || "", isPrivate: isPrivate, __relay_internal__pv__xclientsfeaturesappviewerisloggedinrelayprovider: true }, true, false);
    var xListId = decodeRestId(json && json.data && json.data.list_create_v2);
    if (!xListId) throw new Error("ListCreate did not return a list id");
    var addedHandles = [], memberUserIds = {}, failedHandles = [];
    for (var i = 0; i < Math.min(25, (Array.isArray(payload.handles) ? payload.handles : []).length); i++) {
      var h = String(payload.handles[i]).replace(/^@+/, "");
      try { var u = await xListResolveUser(h); var addRes = await xListGraphQL("1ImNJfOJfeJO38c5zFAHAw", "ListMemberAdd", { listId: xListId, userId: u.userId }, true, false); var addErr = extractGraphQLError(addRes, "list_member_add_v4", "AddListMemberSuccessResult"); if (addErr) throw new Error(addErr); addedHandles.push(u.handle || h); memberUserIds[u.handle || h] = u.userId; }
      catch (_) { failedHandles.push(h); }
    }
    var pinOk = false, pinError = "";
    if (payload.pin !== false) {
      try {
        var pinJson = await xListGraphQL("C8H6oUXz3bjA2u_zDgD6xw", "pinListButtonPinMutation", { listId: xListId }, true, false);
        var pinErr = extractGraphQLError(pinJson, "pin_timeline", "PinTimelineSuccessResult");
        if (!pinErr) { pinOk = true; pinError = ""; } else { pinOk = false; pinError = pinErr; }
      } catch (e) { pinOk = false; pinError = String(e && e.message ? e.message : e) || "X allows up to 5 pinned lists \u2014 unpin one to pin this list."; }
      if (!pinOk && !pinError) pinError = "X allows up to 5 pinned lists \u2014 unpin one to pin this list.";
    }
    return { list: { xListId: xListId, name: String(payload.name || ""), description: payload.description || "", memberCount: addedHandles.length, isPrivate: isPrivate, isPinned: pinOk, isOwnedByMe: true, ownerHandle: "" }, addedHandles: addedHandles, memberUserIds: memberUserIds, failedHandles: failedHandles, pinError: pinError };
  }
  window.__xgateXListAction = async function (requestId, action, payload) {
    payload = payload || {};
    function postResult(msg) {
      try { postMessage(msg); } catch (_) {}
      try { if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.xgate && window.webkit.messageHandlers.xgate !== window.webkit.messageHandlers.xGate) window.webkit.messageHandlers.xgate.postMessage(msg); } catch (_) {}
      return msg;
    }
    if (!readCt0()) return postResult({ type: "xListsResult", requestId: requestId, action: action, ok: false, error: "Sign in to x.com to sync your X Lists." });
    try {
      var result;
      switch (action) {
        case "fetchLists": result = await xListFetchLists(payload); break;
        case "fetchMembers": result = await xListFetchMembers(payload); break;
        case "fetchTimeline": result = await xListFetchTimeline(payload); break;
        case "createList": result = await xListCreate(payload); break;
        case "addMember": { var u1 = await xListResolveUser(payload.handle); var addJson = await xListGraphQL("1ImNJfOJfeJO38c5zFAHAw", "ListMemberAdd", { listId: String(payload.listId || payload.id || ""), userId: u1.userId }, true, false); var addErr = extractGraphQLError(addJson, "list_member_add_v4", "AddListMemberSuccessResult"); if (addErr) throw new Error(addErr); result = { listId: String(payload.listId || payload.id || ""), handle: u1.handle, userId: u1.userId }; break; }
        case "addMembersBulk": { var bulkListId = String(payload.listId || payload.id || ""); var bulkAdded = [], bulkIds = {}, bulkFailed = []; for (var bi = 0; bi < Math.min(25, (Array.isArray(payload.handles) ? payload.handles : []).length); bi++) { var bh = String(payload.handles[bi]).replace(/^@+/, ""); try { var bu = await xListResolveUser(bh); var bJson = await xListGraphQL("1ImNJfOJfeJO38c5zFAHAw", "ListMemberAdd", { listId: bulkListId, userId: bu.userId }, true, false); var bErr = extractGraphQLError(bJson, "list_member_add_v4", "AddListMemberSuccessResult"); if (bErr) throw new Error(bErr); bulkAdded.push(bu.handle || bh); bulkIds[bu.handle || bh] = bu.userId; } catch (_) { bulkFailed.push(bh); } } result = { listId: bulkListId, addedHandles: bulkAdded, memberUserIds: bulkIds, failedHandles: bulkFailed }; break; }
        case "removeMember": { var uid2 = payload.userId ? String(payload.userId) : (await xListResolveUser(payload.handle)).userId; var h2 = payload.handle ? String(payload.handle).replace(/^@+/, "") : ""; await xListGraphQL("yI4F-0PJwTaQ6tTZp4_Ihg", "setListMembershipRemoveMutation", { listId: String(payload.listId || payload.id || ""), userId: uid2 }, true, false); result = { listId: String(payload.listId || payload.id || ""), handle: h2, userId: uid2 }; break; }
        case "setPinned": { var pinResJson = await xListGraphQL(payload.pinned ? "C8H6oUXz3bjA2u_zDgD6xw" : "s8Q_YDEJdR4D7sMY1aOerQ", payload.pinned ? "pinListButtonPinMutation" : "pinListButtonUnpinMutation", { listId: String(payload.listId || payload.id || "") }, true, false); var pinErr2 = extractGraphQLError(pinResJson, payload.pinned ? "pin_timeline" : "unpin_timeline", payload.pinned ? "PinTimelineSuccessResult" : "UnpinTimelineSuccessResult"); if (pinErr2) throw new Error(pinErr2); result = { listId: String(payload.listId || payload.id || ""), pinned: !!payload.pinned }; break; }
        case "deleteList": await xListGraphQL("CdfhyBdG2b-1JPKML79ziw", "listEditSlotDeleteMutation", { listId: String(payload.listId || payload.id || "") }, true, false); result = { listId: String(payload.listId || payload.id || "") }; break;
        default: throw new Error("Unknown X Lists action: " + action);
      }
      return postResult(Object.assign({ type: "xListsResult", requestId: requestId, action: action, ok: true }, result));
    } catch (err) {
      if (searchBypassDepth > 0) searchBypassDepth--;
      return postResult({ type: "xListsResult", requestId: requestId, action: action, ok: false, listId: String((payload && (payload.listId || payload.id)) || ""), error: String(err && err.message ? err.message : err) });
    }
  };
  api.__xgateXListAction = window.__xgateXListAction;
  try { window.__xgateTestHooks = { parseSearchTimeline: parseSearchTimeline, parseUser: parseUser, unwrapTweetResult: unwrapTweetResult, processTweetVideoMedia: processTweetVideoMedia, videoMediaMap: videoMediaMap, PUBLIC_WEB_BEARER: PUBLIC_WEB_BEARER, syncActivePost: syncActivePost, __xgateXListAction: window.__xgateXListAction }; } catch (_) {}
  if (typeof window.XMLHttpRequest === "function" && window.XMLHttpRequest.prototype && !window.XMLHttpRequest.prototype.__xgatePatched) {
    var XHR = window.XMLHttpRequest;
    var cache = typeof WeakMap !== "undefined" ? new WeakMap() : null;
    var origOpen = XHR.prototype.open, origSend = XHR.prototype.send;
    var protoTextDesc = Object.getOwnPropertyDescriptor(XHR.prototype, "responseText");
    var protoRespDesc = Object.getOwnPropertyDescriptor(XHR.prototype, "response");
    function rawText(self) { try { return protoTextDesc && protoTextDesc.get ? protoTextDesc.get.call(self) : self._raw || ""; } catch (_) { return ""; } }
    function rawResponse(self) { try { return protoRespDesc && protoRespDesc.get ? protoRespDesc.get.call(self) : undefined; } catch (_) { return undefined; } }
    function nativeText(self) { return protoTextDesc && protoTextDesc.get ? protoTextDesc.get.call(self) : self._raw || ""; }
    function nativeResponse(self) { return protoRespDesc && protoRespDesc.get ? protoRespDesc.get.call(self) : undefined; }
    function isBinaryType(self) { return self.responseType === "blob" || self.responseType === "arraybuffer" || self.responseType === "document"; }
    function filteredFor(self) {
      if (!(self.readyState === 4 && self.status >= 200 && self.status < 300 && getConfig().enabled !== false)) return null;
      if (cache && cache.has(self)) return cache.get(self);
      var out = null;
      try {
        var raw = rawText(self);
        if (!raw && self.responseType === "json") { var r = rawResponse(self); if (r) raw = JSON.stringify(r); }
        if (raw) { var parsed = JSON.parse(raw); var res = filterGraphQLPayload(parsed, null, { url: self.__xgateUrl || "" }); if (res.removedCount > 0) reportStats(res); out = res; }
      } catch (_) { out = null; }
      if (cache) cache.set(self, out); return out;
    }
    XHR.prototype.open = function () {
      try { delete this.responseText; delete this.response; delete this.readyState; delete this.status; delete this.statusText; delete this.responseURL; } catch (_) {}
      this.__xgateStubKind = ""; this.__xgateTimeline = false; this.__xgateStubbed = false; this.__xgateStubReason = "";
      if (cache) cache.delete(this);
      var u = arguments[1] !== undefined ? String(arguments[1]) : "";
      sniffGraphQLParams(u);
      this.__xgateUrl = u;
      this.__xgateTimeline = isTimelineURL(u);
      this.__xgateStubKind = getConfig().enabled !== false && isPromotedContent(u) && getConfig().stripAds ? "ad" : (getConfig().enabled !== false && (isExtraBlockedURL(u) || (isTelemetryURL(u) && getConfig().stripTelemetry)) ? "tracker" : "");
      this.__xgateStubReason = this.__xgateStubKind === "tracker" && isExtraBlockedURL(u) ? "filter-list" : (this.__xgateStubKind === "tracker" ? "telemetry" : "");
      this.__xgateStubbed = !!this.__xgateStubKind;
      if (this.__xgateStubbed) {
        try { Object.defineProperty(this, "responseText", { configurable: true, get: function () { return "{}"; } }); Object.defineProperty(this, "response", { configurable: true, get: function () { return this.responseType === "json" ? {} : "{}"; } }); } catch (_) {}
      } else if (isTimelineURL(u)) {
        var self = this;
        try {
          Object.defineProperty(this, "responseText", { configurable: true, get: function () { if (isBinaryType(self)) return nativeText(self); if (self.responseType === "json") return rawText(self); var f = filteredFor(self); return f ? JSON.stringify(f.filtered) : rawText(self); } });
          Object.defineProperty(this, "response", { configurable: true, get: function () { if (isBinaryType(self)) return nativeResponse(self); if (self.responseType === "json") { var f2 = filteredFor(self); return f2 ? f2.filtered : rawResponse(self); } var f3 = filteredFor(self); return f3 ? JSON.stringify(f3.filtered) : rawResponse(self); } });
        } catch (_) {}
      }
      return origOpen.apply(this, arguments);
    };
    XHR.prototype.send = function () {
      if (this.__xgateStubbed) {
        if (this.__xgateStubKind === "tracker") postMessage({ type: "blocked", category: "tracker", url: this.__xgateUrl || "", reason: this.__xgateStubReason || "telemetry", handle: "", snippet: this.__xgateStubReason || "telemetry", tweetId: "", score: undefined, surface: surfaceForUrl(this.__xgateUrl || "") });
        else reportEvent({ reason: "ad", category: "ad", entryId: "", handle: "", snippet: "promoted_content stubbed (XHR)", tweetId: "", score: undefined, surface: surfaceForUrl(this.__xgateUrl || "") });
        var self = this, url = self.__xgateUrl || "";
        setTimeout(function () {
          try {
            Object.defineProperty(self, "readyState", { configurable: true, get: function () { return 4; } });
            Object.defineProperty(self, "status", { configurable: true, get: function () { return 200; } });
            Object.defineProperty(self, "statusText", { configurable: true, get: function () { return "OK"; } });
            Object.defineProperty(self, "responseURL", { configurable: true, get: function () { return url; } });
            Object.defineProperty(self, "responseText", { configurable: true, get: function () { return "{}"; } });
            Object.defineProperty(self, "response", { configurable: true, get: function () { return self.responseType === "json" ? {} : "{}"; } });
          } catch (_) {}
          try {
            if (typeof self.dispatchEvent === "function" && typeof Event === "function") { self.dispatchEvent(new Event("readystatechange")); self.dispatchEvent(new Event("load")); self.dispatchEvent(new Event("loadend")); }
            else { if (typeof self.onreadystatechange === "function") self.onreadystatechange.call(self); if (typeof self.onload === "function") self.onload.call(self); if (typeof self.onloadend === "function") self.onloadend.call(self); }
          } catch (_) {}
        }, 0); return;
      }
      return origSend.apply(this, arguments);
    };
    XHR.prototype.__xgatePatched = true;
  }
  function harvestPendingSearchFromDOM(force) {
    try {
      var ps = readPendingSearch();
      if (!ps) return false;
      if (typeof window === "undefined" || !window.location || String(window.location.pathname || "").indexOf("/search") !== 0) return false;
      var arts = tweetArticles();
      if (!arts.length || (!force && arts.length < 3)) return false;
      var users = [], tweets = [], seenU = {}, seenT = {};
      arts.forEach(function (art) {
        var pc = postContextFromArticle(art);
        if (!pc || !pc.id || !pc.handle) return;
        var text = String(pc.text || "").trim();
        if (!text && art.innerText) text = String(art.innerText).replace(/\s+/g, " ").trim().slice(0, 280);
        var meta = organicMetadataMap.get(pc.id);
        var vinfo = videoMediaMap.get(pc.id) || findArticleVideoFallback(art);
        var displayName = (meta && meta.displayName) || "";
        if (!displayName && art.querySelector) {
          try { var nameLink = art.querySelector('a[href="/' + pc.handle + '"]'); if (nameLink && nameLink.textContent) displayName = String(nameLink.textContent).trim(); } catch (_) {}
        }
        var bio = (meta && meta.bio) || "";
        var followers = (meta && meta.followers) || 0;
        var tw = { id: pc.id, handle: pc.handle, name: displayName || pc.handle, bio: bio, followers: followers, text: text, likes: (meta && meta.likes) || 0, retweets: (meta && meta.retweets) || 0, views: (meta && meta.views) || 0, createdAt: (meta && meta.createdAt) || "", videoUrl: vinfo ? vinfo.url : "", videoResolution: vinfo ? vinfo.label : "", url: "https://x.com/" + pc.handle + "/status/" + pc.id };
        if (!seenT[pc.id]) { seenT[pc.id] = true; tweets.push(tw); }
        var uk = pc.handle.toLowerCase();
        if (!seenU[uk]) {
          seenU[uk] = { handle: pc.handle, name: displayName || pc.handle, bio: bio, followers: followers, verified: !!(meta && meta.isBlue), avatar: "", sampleTweets: [tw], source: "people" };
          users.push(seenU[uk]);
        } else {
          seenU[uk].sampleTweets.push(tw);
        }
      });
      if (!users.length && !tweets.length) return false;
      var msg = { type: "topicSearchResult", requestId: ps.requestId, query: ps.query, ok: true, status: 200, users: users, tweets: tweets };
      postMessage(msg);
      try { if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.xgate && window.webkit.messageHandlers.xgate !== window.webkit.messageHandlers.xGate) window.webkit.messageHandlers.xgate.postMessage(msg); } catch (_) {}
      writePendingSearch(null);
      return true;
    } catch (_) { return false; }
  }
  function startPendingSearchWatcher() {
    try {
      if (typeof window === "undefined" || typeof window.setTimeout !== "function") return;
      if (!readPendingSearch()) return;
      [1800, 3500, 6000, 9500].forEach(function (ms, idx) {
        window.setTimeout(function () { harvestPendingSearchFromDOM(idx >= 1); }, ms);
      });
    } catch (_) {}
  }
  if (typeof document !== "undefined" && document.addEventListener) {
    var __xgateInitDom = function () { applyCosmeticCSS(); applyHiddenPosts(); syncPinnedTimelineTabs(); maybeClickFollowing(); startDomObserver(); applyDomVerdicts(); applyQuickBlockButtons(); applyVideoDownloadButtons(); startActivePostTracking(); startPendingSearchWatcher(); };
    if (document.readyState !== "loading") { try { __xgateInitDom(); } catch (_) {} }
    document.addEventListener("DOMContentLoaded", __xgateInitDom);
  }
})();