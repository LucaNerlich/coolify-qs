// Pure parsing/formatting shared by BarWidget.qml and Panel.qml.
// Kept in plain JS so node can exercise it without a QML engine.

function parseLine(line) {
  var text = String(line || "").trim();
  if (text === "") return null;
  var parsed;
  try {
    parsed = JSON.parse(text);
  } catch (e) {
    return null;
  }
  if (parsed === null || typeof parsed !== "object") return null;

  var state = String(parsed.state || "");
  if (state !== "ok" && state !== "error") return null;

  return {
    state: state,
    error: typeof parsed.error === "string" ? parsed.error : "",
    servers: Array.isArray(parsed.servers) ? parsed.servers : []
  };
}

// Aggregate counts across all servers.
function totals(status) {
  var running = 0, queued = 0, failed = 0, online = 0, offline = 0;
  var servers = status && Array.isArray(status.servers) ? status.servers : [];
  for (var i = 0; i < servers.length; i++) {
    var s = servers[i];
    if (s.online === true) online++; else offline++;
    running += Number(s.running) || 0;
    queued += Number(s.queued) || 0;
    failed += Number(s.failed) || 0;
  }
  return {
    running: running,
    queued: queued,
    failed: failed,
    online: online,
    offline: offline,
    count: servers.length
  };
}

// Distinct names of applications with a deployment in progress, in
// first-seen order.
function runningAppNames(status) {
  var names = [];
  if (!status || status.state !== "ok") return names;
  var servers = Array.isArray(status.servers) ? status.servers : [];
  for (var i = 0; i < servers.length; i++) {
    var apps = servers[i] && servers[i].apps;
    if (!Array.isArray(apps)) continue;
    for (var j = 0; j < apps.length; j++) {
      var deps = apps[j] && apps[j].deployments;
      if (!Array.isArray(deps)) continue;
      for (var k = 0; k < deps.length; k++) {
        if (deps[k] && deps[k].status === "in_progress") {
          var name = String(apps[j].name || apps[j].uuid || "").trim();
          if (name !== "" && names.indexOf(name) < 0) names.push(name);
        }
      }
    }
  }
  return names;
}

function shortName(name, max) {
  var s = String(name || "");
  if (s.length <= max) return s;
  return s.slice(0, max - 1) + "\u2026";
}

// Icon glyphs from Nerd Font (Font Awesome / Material Design codepoints),
// matching Quattro's monochrome bar and panel iconography.
var GLYPH_ROCKET = String.fromCodePoint(0xF04C5);  // nf-md-rocket_launch
var GLYPH_REFRESH = "\uF021";                     // nf-fa-refresh
var GLYPH_HOURGLASS = "\uF252";                   // nf-fa-hourglass_half
var GLYPH_ALERT = "\uF071";                       // nf-fa-exclamation_triangle
var GLYPH_CHECK = "\uF00C";                       // nf-fa-check
var GLYPH_TIMES = "\uF00D";                       // nf-fa-times
var GLYPH_BAN = "\uF05E";                         // nf-fa-ban

// Bar icon: a state glyph for the icon slot beside the label text.
function barIcon(status) {
  if (!status) return GLYPH_ROCKET;
  if (status.state === "error") return GLYPH_ALERT;
  var t = totals(status);
  if (t.running > 0) return GLYPH_REFRESH;
  if (t.queued > 0) return GLYPH_HOURGLASS;
  return GLYPH_ROCKET;
}

// Bar label: the running app name(s) plus the queued count, or nothing when
// idle / loading / error (the icon carries those states).
function labelText(status) {
  if (!status || status.state === "error") return "";
  var t = totals(status);
  var parts = [];
  if (t.running > 0) {
    var names = runningAppNames(status);
    if (names.length === 0) {
      parts.push(t.running + " running");
    } else {
      var shown = names.slice(0, 2).map(function(n) {
        return shortName(n, 14);
      });
      if (names.length > 2) shown.push("+" + (names.length - 2));
      parts.push(shown.join(" \u00B7 "));
    }
  }
  if (t.queued > 0) parts.push(t.queued + " queued");
  return parts.join(" \u00B7 ");
}

function tooltipText(status) {
  if (!status) return "Coolify \u2014 loading\u2026";
  if (status.state === "error")
    return "Coolify \u2014 " + (status.error || "config error");
  var t = totals(status);
  if (t.running === 0 && t.queued === 0 && t.offline === 0)
    return "Coolify \u2014 idle\nClick to open the panel";
  var lines = ["Coolify"];
  var servers = status.servers || [];
  for (var i = 0; i < servers.length; i++) {
    var s = servers[i];
    if (!s.online) {
      lines.push(s.name + ": offline");
      continue;
    }
    var activity = serverActivity(s);
    lines.push(s.name + ": " + (activity !== "" ? activity : "idle"));
  }
  return lines.join("\n");
}

// Panel hero meta line, e.g. "2 servers · 1 running · 2 queued". Failed
// deployments stay on their rows: a failure from days ago must not read as
// live activity in the hero.
function metaLine(status) {
  if (!status || status.state !== "ok") return "";
  var t = totals(status);
  var parts = [];
  if (t.count > 0) parts.push(t.count === 1 ? "1 server" : t.count + " servers");
  if (t.running > 0) parts.push(t.running + " running");
  if (t.queued > 0) parts.push(t.queued + " queued");
  if (t.offline > 0) parts.push(t.offline + " offline");
  return parts.join(" \u00B7 ");
}

// Short status for PanelHero's detail pill ("Idle", "Active", "Error").
function heroDetail(status) {
  if (!status) return "";
  if (status.state === "error") return "Error";
  var t = totals(status);
  if (t.count === 0) return "";
  if (t.running > 0 || t.queued > 0) return "Active";
  if (t.offline > 0 && t.online === 0) return "Offline";
  return "Idle";
}

function isIdle(status) {
  if (!status || status.state !== "ok") return false;
  var t = totals(status);
  return t.running === 0 && t.queued === 0;
}

// Actionable hint under a top-level panel error. Match the ConfigError
// prefixes emitted by the backend instead of looking for "config" in the
// message, so custom config paths (COOLIFY_QS_CONFIG) classify correctly.
function errorHelp(status) {
  if (!status || status.state !== "error") return "";
  var msg = String(status.error || "").toLowerCase();
  var isConfig = msg.indexOf("config file ") === 0
    || msg.indexOf("invalid config:") === 0
    || msg.indexOf("failed to read ") === 0
    || msg.indexOf("failed to parse ") === 0;
  if (!isConfig)
    return "Check the server URL and API token, then wait for the next poll.";
  return msg.indexOf("not found") >= 0
    ? "Create the config file shown above with your servers and tokens."
    : "Fix the config file; changes apply on the next poll.";
}

// Compact relative time for an ISO timestamp ("5m ago", "2d ago", …).
function relativeTime(iso) {
  if (!iso) return "";
  var t = Date.parse(String(iso));
  if (!isFinite(t)) return "";
  var diff = Date.now() - t;
  if (diff < 0) diff = 0;
  var s = Math.floor(diff / 1000);
  if (s < 60) return "just now";
  var m = Math.floor(s / 60);
  if (m < 60) return m + "m ago";
  var h = Math.floor(m / 60);
  if (h < 24) return h + "h ago";
  var d = Math.floor(h / 24);
  if (d < 7) return d + "d ago";
  var date = new Date(t);
  var mm = String(date.getMonth() + 1).padStart(2, "0");
  var dd = String(date.getDate()).padStart(2, "0");
  return date.getFullYear() + "-" + mm + "-" + dd;
}

function statusGlyph(status) {
  switch (String(status || "")) {
    case "in_progress": return GLYPH_REFRESH;
    case "queued": return GLYPH_HOURGLASS;
    case "finished": return GLYPH_CHECK;
    case "failed": return GLYPH_TIMES;
    case "cancelled": return GLYPH_BAN;
    default: return "\u00B7";
  }
}

function isActive(status) {
  var s = String(status || "");
  return s === "in_progress" || s === "queued";
}

function shortSha(commit) {
  var c = String(commit || "").trim();
  return c.length > 7 ? c.slice(0, 7) : c;
}

// "https://coolify.example.com/anything" -> "coolify.example.com".
function hostLabel(url) {
  var u = String(url || "").replace(/^https?:\/\//, "");
  var slash = u.indexOf("/");
  return slash >= 0 ? u.slice(0, slash) : u;
}

// Per-server activity caption without the host, e.g. refresh 1, hourglass 2
// using the bar's Nerd Font glyphs. Empty when the server is idle or offline.
function serverActivity(server) {
  if (!server || !server.online) return "";
  var r = Number(server.running) || 0;
  var q = Number(server.queued) || 0;
  var parts = [];
  if (r > 0) parts.push(GLYPH_REFRESH + " " + r);
  if (q > 0) parts.push(GLYPH_HOURGLASS + " " + q);
  return parts.join(" ");
}

// Server subline: host plus per-server activity, e.g.
// "coolify.example.com · <refresh> 1 · <hourglass> 2".
function serverLine(server) {
  if (!server) return "";
  var host = hostLabel(server.url);
  var activity = serverActivity(server);
  return activity === "" ? host : host + " \u00B7 " + activity;
}

// Collapse runs of whitespace (including newlines in multi-line commit
// messages) into single spaces, so rows wrap cleanly in one line block.
function collapseWhitespace(value) {
  return String(value || "").replace(/\s+/g, " ").trim();
}

// Primary title for a deployment row: commit message, else sha / id /
// status — never mixes meta into the title (that belongs in deploymentMeta).
function deploymentTitle(deployment) {
  var d = deployment || {};
  var msg = collapseWhitespace(d.commitMessage);
  if (msg !== "") return msg;
  var sha = shortSha(d.commit);
  if (sha !== "") return sha;
  var id = Number(d.id);
  if (isFinite(id) && id > 0) return "#" + id;
  return statusWord(d.status);
}

// Secondary caption under a deployment title: "running · abcdef1 · 5m ago".
function deploymentMeta(deployment) {
  var d = deployment || {};
  var parts = [];
  var word = statusWord(d.status);
  if (word !== "" && word !== "deployment") parts.push(word);
  var sha = shortSha(d.commit);
  var msg = collapseWhitespace(d.commitMessage);
  // Only show the sha in the meta line when the title already took the
  // message (or when there is no message and the title is the sha itself —
  // then skip so we do not repeat it).
  if (sha !== "" && msg !== "") parts.push(sha);
  var when = relativeTime(d.createdAt);
  if (when !== "") parts.push(when);
  return parts.join(" \u00B7 ");
}

// One-line deployment summary: commit message + short sha, falling back to
// the deployment id and finally the status word so rows without git data
// still read as something ("#123", "finished") instead of an empty entry.
function deploymentText(deployment) {
  var d = deployment || {};
  var msg = collapseWhitespace(d.commitMessage);
  var sha = shortSha(d.commit);
  if (msg !== "" && sha !== "") return msg + " \u00B7 " + sha;
  if (msg !== "") return msg;
  if (sha !== "") return sha;
  var id = Number(d.id);
  if (isFinite(id) && id > 0) return "#" + id;
  return statusWord(d.status);
}

// Apps with deployment history or a per-app fetch error. Apps with
// neither would render as empty sections and are collapsed into a single
// muted caption instead.
function appsWithDeployments(apps) {
  var list = Array.isArray(apps) ? apps : [];
  var out = [];
  for (var i = 0; i < list.length; i++) {
    var deps = list[i] && list[i].deployments;
    var errored = !!(list[i] && list[i].error);
    if ((Array.isArray(deps) && deps.length > 0) || errored) out.push(list[i]);
  }
  return out;
}

// Clickable rows in one server column, in visual order: the server host row
// followed by deployment rows that have a Coolify URL. Ids are derived from
// those stable URLs, not list positions, so a prepended/removed deployment
// never retargets the cursor. Panel.qml builds the same ids for row chrome.
function navigableRows(server) {
  var out = [];
  if (!server) return out;
  var hostUrl = String(server.url || "");
  if (hostUrl !== "") out.push({ id: "server:" + hostUrl, url: hostUrl });
  var shown = appsWithDeployments(server.apps);
  for (var i = 0; i < shown.length; i++) {
    var deps = shown[i] && Array.isArray(shown[i].deployments) ? shown[i].deployments : [];
    for (var j = 0; j < deps.length; j++) {
      var dep = deps[j] || {};
      var depUrl = String(dep.deploymentUrl || "");
      if (depUrl !== "") out.push({ id: "dep:" + depUrl, url: depUrl });
    }
  }
  return out;
}

function statusWord(status) {
  switch (String(status || "")) {
    case "in_progress": return "running";
    case "queued": return "queued";
    case "finished": return "finished";
    case "failed": return "failed";
    case "cancelled": return "cancelled";
    default: return "deployment";
  }
}

// Replace markup-significant characters outright (not entity-escape) for
// sinks that always render plain text: AutoText only parses markup when the
// text contains a raw "<", and entity sequences without one draw verbatim —
// "foo & bar" would show as "foo &amp; bar". Notification bodies go through
// a real StyledText renderer, so those keep entity-escaping in the Rust
// backend.
function stripMarkup(value) {
  return String(value || "").replace(/[&<>"']/g, "");
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    parseLine, totals, barIcon, labelText, tooltipText, metaLine,
    heroDetail, errorHelp, isIdle, relativeTime, statusGlyph, isActive,
    shortSha, hostLabel, serverActivity, serverLine, deploymentTitle,
    deploymentMeta, deploymentText, statusWord, collapseWhitespace,
    appsWithDeployments, navigableRows, runningAppNames, shortName,
    stripMarkup
  };
}
