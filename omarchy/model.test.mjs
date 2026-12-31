import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import assert from "node:assert/strict";
import vm from "node:vm";

const __dirname = dirname(fileURLToPath(import.meta.url));
const source = readFileSync(join(__dirname, "Model.js"), "utf8");
const sandbox = { console };
vm.createContext(sandbox);
vm.runInContext(source, sandbox);
const Model = sandbox;

const GLYPH_ROCKET = String.fromCodePoint(0xF04C5);
const GLYPH_REFRESH = "\uF021";
const GLYPH_HOURGLASS = "\uF252";
const GLYPH_ALERT = "\uF071";
const GLYPH_CHECK = "\uF00C";
const GLYPH_TIMES = "\uF00D";
const GLYPH_BAN = "\uF05E";

function test(name, fn) {
  try {
    fn();
    console.log(`ok - ${name}`);
  } catch (err) {
    console.error(`not ok - ${name}`);
    throw err;
  }
}

function sampleStatus(overrides) {
  return Object.assign({
    state: "ok",
    servers: [
      {
        name: "home",
        url: "https://coolify.example.com",
        online: true,
        running: 1,
        queued: 2,
        failed: 0,
        apps: [
          {
            uuid: "u1",
            name: "website",
            fqdn: "example.com",
            deployments: [
              {
                status: "in_progress",
                commit: "abcdef1234567890",
                commitMessage: "ship it",
                createdAt: new Date(Date.now() - 5 * 60 * 1000).toISOString(),
                deploymentUrl: "https://coolify.example.com/deployment/1"
              },
              {
                status: "failed",
                commit: "deadbeef",
                commitMessage: null,
                createdAt: new Date(Date.now() - 3 * 3600 * 1000).toISOString()
              }
            ]
          }
        ]
      },
      { name: "prod", url: "https://prod.example.com", online: false, error: "HTTP 401", running: 0, queued: 0, failed: 0, apps: [] }
    ]
  }, overrides || {});
}

test("parseLine rejects garbage", () => {
  assert.equal(Model.parseLine(""), null);
  assert.equal(Model.parseLine("not-json"), null);
  assert.equal(Model.parseLine('{"state":"nope"}'), null);
});

test("parseLine ok snapshot", () => {
  const status = Model.parseLine(JSON.stringify(sampleStatus()));
  assert.equal(status.state, "ok");
  assert.equal(status.servers.length, 2);
  assert.equal(status.servers[0].name, "home");
  assert.equal(status.servers[0].apps[0].deployments[0].status, "in_progress");
});

test("parseLine error snapshot", () => {
  const status = Model.parseLine(
    JSON.stringify({ state: "error", error: "config file not found" }),
  );
  assert.equal(status.state, "error");
  assert.equal(status.error, "config file not found");
});

test("totals sums servers and counts offline", () => {
  const t = Model.totals(Model.parseLine(JSON.stringify(sampleStatus())));
  assert.equal(t.running, 1);
  assert.equal(t.queued, 2);
  assert.equal(t.online, 1);
  assert.equal(t.offline, 1);
  assert.equal(t.count, 2);
});

test("barIcon names the state glyph", () => {
  assert.equal(Model.barIcon(null), GLYPH_ROCKET);
  assert.equal(Model.barIcon(Model.parseLine(JSON.stringify(sampleStatus()))), GLYPH_REFRESH);
  assert.equal(Model.barIcon(Model.parseLine(JSON.stringify({ state: "error", error: "x" }))), GLYPH_ALERT);
  const queued = Model.parseLine(JSON.stringify(sampleStatus({
    servers: [{ name: "home", url: "u", online: true, running: 0, queued: 2, failed: 0, apps: [] }],
  })));
  assert.equal(Model.barIcon(queued), GLYPH_HOURGLASS);
  const idle = Model.parseLine(JSON.stringify(sampleStatus({
    servers: [{ name: "home", url: "u", online: true, running: 0, queued: 0, failed: 0, apps: [] }],
  })));
  assert.equal(Model.barIcon(idle), GLYPH_ROCKET);
});

test("labelText names the running app", () => {
  const status = Model.parseLine(JSON.stringify(sampleStatus()));
  assert.equal(Model.labelText(status), "website \u00B7 2 queued");
});

test("labelText shows only running count without names", () => {
  const status = Model.parseLine(JSON.stringify(sampleStatus({
    servers: [{ name: "home", url: "u", online: true, running: 3, queued: 0, failed: 0, apps: [] }],
  })));
  assert.equal(Model.labelText(status), "3 running");
});

test("labelText caps app names and joins", () => {
  const mk = (name) => ({
    name: "home", url: "u", online: true, running: 1, queued: 0, failed: 0,
    apps: [{ uuid: "u", name, deployments: [{ status: "in_progress" }] }],
  });
  const two = Model.parseLine(JSON.stringify(sampleStatus({
    servers: [mk("alpha"), mk("beta")],
  })));
  assert.equal(Model.labelText(two), "alpha \u00B7 beta");
  const many = Model.parseLine(JSON.stringify(sampleStatus({
    servers: [mk("alpha"), mk("beta"), mk("gamma")],
  })));
  assert.equal(Model.labelText(many), "alpha \u00B7 beta \u00B7 +1");
  const long = Model.parseLine(JSON.stringify(sampleStatus({
    servers: [mk("a-very-long-application-name-indeed")],
  })));
  assert.equal(Model.labelText(long), "a-very-long-a\u2026");
});

test("labelText idle, loading, and error states stay icon-only", () => {
  const idle = Model.parseLine(JSON.stringify(sampleStatus({
    servers: [{ name: "home", url: "u", online: true, running: 0, queued: 0, failed: 0, apps: [] }],
  })));
  assert.equal(Model.labelText(idle), "");
  assert.equal(Model.labelText(null), "");
  const err = Model.parseLine(JSON.stringify({ state: "error", error: "x" }));
  assert.equal(Model.labelText(err), "");
});

test("isIdle only when ok and no activity", () => {
  const idle = Model.parseLine(JSON.stringify(sampleStatus({
    servers: [{ name: "home", url: "u", online: true, running: 0, queued: 0, failed: 0, apps: [] }],
  })));
  assert.equal(Model.isIdle(idle), true);
  assert.equal(Model.isIdle(Model.parseLine(JSON.stringify(sampleStatus()))), false);
  assert.equal(Model.isIdle(null), false);
  assert.equal(Model.isIdle(Model.parseLine(JSON.stringify({ state: "error", error: "x" }))), false);
});

test("metaLine combines live counts and omits old failures", () => {
  const status = sampleStatus();
  status.servers[0].failed = 4;
  assert.equal(
    Model.metaLine(Model.parseLine(JSON.stringify(status))),
    "2 servers \u00B7 1 running \u00B7 2 queued \u00B7 1 offline",
  );
  const idle = Model.parseLine(JSON.stringify(sampleStatus({
    servers: [{ name: "home", url: "u", online: true, running: 0, queued: 0, failed: 0, apps: [] }],
  })));
  assert.equal(Model.metaLine(idle), "1 server");
  assert.equal(Model.metaLine(null), "");
  assert.equal(Model.metaLine(Model.parseLine(JSON.stringify({ state: "error", error: "x" }))), "");
});

test("heroDetail short status pill", () => {
  assert.equal(Model.heroDetail(null), "");
  assert.equal(Model.heroDetail(Model.parseLine(JSON.stringify({ state: "error", error: "x" }))), "Error");
  assert.equal(Model.heroDetail(Model.parseLine(JSON.stringify(sampleStatus()))), "Active");
  const idle = Model.parseLine(JSON.stringify(sampleStatus({
    servers: [{ name: "home", url: "u", online: true, running: 0, queued: 0, failed: 0, apps: [] }],
  })));
  assert.equal(Model.heroDetail(idle), "Idle");
  const offline = Model.parseLine(JSON.stringify(sampleStatus({
    servers: [{ name: "home", url: "u", online: false, running: 0, queued: 0, failed: 0, apps: [] }],
  })));
  assert.equal(Model.heroDetail(offline), "Offline");
  assert.equal(Model.heroDetail(Model.parseLine(JSON.stringify({ state: "ok", servers: [] }))), "");
});

test("errorHelp points at config or credentials", () => {
  assert.equal(Model.errorHelp(null), "");
  assert.match(
    Model.errorHelp({ state: "error", error: "config file not found: /x/config.json" }),
    /^Create the config file shown above/,
  );
  assert.match(
    Model.errorHelp({ state: "error", error: "invalid config: server: token is required" }),
    /^Fix the config file/,
  );
  assert.match(
    Model.errorHelp({ state: "error", error: "failed to parse /tmp/coolify.json: expected value" }),
    /^Fix the config file/,
  );
  assert.match(
    Model.errorHelp({ state: "error", error: "failed to read /tmp/coolify.json: permission denied" }),
    /^Fix the config file/,
  );
  assert.match(
    Model.errorHelp({ state: "error", error: "config file /tmp/coolify.json is larger than 1048576 bytes" }),
    /^Fix the config file/,
  );
  assert.match(
    Model.errorHelp({ state: "error", error: "HTTP 401 Unauthorized" }),
    /^Check the server URL and API token/,
  );
  assert.match(
    Model.errorHelp({ state: "error", error: "network error: connection refused" }),
    /^Check the server URL and API token/,
  );
});

test("relativeTime buckets", () => {
  const now = new Date().toISOString();
  assert.equal(Model.relativeTime(now), "just now");
  const minutes = new Date(Date.now() - 5 * 60 * 1000).toISOString();
  assert.equal(Model.relativeTime(minutes), "5m ago");
  const hours = new Date(Date.now() - 3 * 3600 * 1000).toISOString();
  assert.equal(Model.relativeTime(hours), "3h ago");
  const days = new Date(Date.now() - 2 * 86400 * 1000).toISOString();
  assert.equal(Model.relativeTime(days), "2d ago");
  const old = new Date(Date.now() - 30 * 86400 * 1000).toISOString();
  assert.match(Model.relativeTime(old), /^\d{4}-\d{2}-\d{2}$/);
  assert.equal(Model.relativeTime(""), "");
  assert.equal(Model.relativeTime("not a date"), "");
});

test("statusGlyph covers all states", () => {
  assert.equal(Model.statusGlyph("in_progress"), GLYPH_REFRESH);
  assert.equal(Model.statusGlyph("queued"), GLYPH_HOURGLASS);
  assert.equal(Model.statusGlyph("finished"), GLYPH_CHECK);
  assert.equal(Model.statusGlyph("failed"), GLYPH_TIMES);
  assert.equal(Model.statusGlyph("cancelled"), GLYPH_BAN);
  assert.equal(Model.statusGlyph("mystery"), "\u00B7");
});

test("isActive flags running states", () => {
  assert.equal(Model.isActive("in_progress"), true);
  assert.equal(Model.isActive("queued"), true);
  assert.equal(Model.isActive("finished"), false);
  assert.equal(Model.isActive(""), false);
});

test("shortSha truncates", () => {
  assert.equal(Model.shortSha("abcdef1234567890"), "abcdef1");
  assert.equal(Model.shortSha("abc"), "abc");
  assert.equal(Model.shortSha(""), "");
  assert.equal(Model.shortSha(null), "");
});

test("hostLabel strips scheme and path", () => {
  assert.equal(Model.hostLabel("https://coolify.example.com/deployment/1"), "coolify.example.com");
  assert.equal(Model.hostLabel("http://10.0.0.5:8000"), "10.0.0.5:8000");
  assert.equal(Model.hostLabel(""), "");
});

test("tooltipText lists per-server activity", () => {
  const status = Model.parseLine(JSON.stringify(sampleStatus()));
  const tip = Model.tooltipText(status);
  assert.equal(tip, "Coolify\nhome: " + GLYPH_REFRESH + " 1 " + GLYPH_HOURGLASS + " 2\nprod: offline");
  assert.equal(Model.tooltipText(null), "Coolify \u2014 loading\u2026");
});

test("serverLine shows activity or bare host", () => {
  const status = Model.parseLine(JSON.stringify(sampleStatus()));
  assert.equal(
    Model.serverLine(status.servers[0]),
    "coolify.example.com \u00B7 " + GLYPH_REFRESH + " 1 " + GLYPH_HOURGLASS + " 2",
  );
  assert.equal(Model.serverLine(status.servers[1]), "prod.example.com");
  assert.equal(Model.serverLine(null), "");
});

test("serverActivity omits the host", () => {
  const status = Model.parseLine(JSON.stringify(sampleStatus()));
  assert.equal(
    Model.serverActivity(status.servers[0]),
    GLYPH_REFRESH + " 1 " + GLYPH_HOURGLASS + " 2",
  );
  assert.equal(Model.serverActivity(status.servers[1]), "");
  assert.equal(Model.serverActivity(null), "");
});

test("deploymentTitle and deploymentMeta split the row", () => {
  assert.equal(
    Model.deploymentTitle({ commitMessage: "ship it", commit: "abcdef1234567890", status: "finished", createdAt: new Date(Date.now() - 5 * 60 * 1000).toISOString() }),
    "ship it",
  );
  assert.match(
    Model.deploymentMeta({ commitMessage: "ship it", commit: "abcdef1234567890", status: "finished", createdAt: new Date(Date.now() - 5 * 60 * 1000).toISOString() }),
    /^finished \u00B7 abcdef1 \u00B7 5m ago$/,
  );
  assert.equal(Model.deploymentTitle({ commit: "deadbeef", status: "failed" }), "deadbee");
  assert.equal(Model.deploymentMeta({ commit: "deadbeef", status: "failed" }), "failed");
  assert.equal(Model.deploymentTitle({ id: 123 }), "#123");
  assert.equal(Model.deploymentTitle({ status: "queued" }), "queued");
});

test("deploymentText combines message and sha", () => {
  assert.equal(
    Model.deploymentText({ commitMessage: "ship it", commit: "abcdef1234567890" }),
    "ship it \u00B7 abcdef1",
  );
  assert.equal(Model.deploymentText({ commitMessage: "only message" }), "only message");
  assert.equal(Model.deploymentText({ commit: "deadbeef" }), "deadbee");
  assert.equal(Model.deploymentText({}), "deployment");
  assert.equal(Model.deploymentText(null), "deployment");
});

test("deploymentText falls back to id and status", () => {
  assert.equal(Model.deploymentText({ id: 123 }), "#123");
  assert.equal(Model.deploymentText({ id: 0, status: "failed" }), "failed");
  assert.equal(Model.deploymentText({ commitMessage: "  ", commit: "", status: "queued" }), "queued");
});

test("deploymentText collapses multi-line messages", () => {
  assert.equal(
    Model.deploymentText({
      commitMessage: "fix: use system font stack\n\nnext/font fails\n\n  two spaces",
      commit: "ae32b688",
    }),
    "fix: use system font stack next/font fails two spaces \u00B7 ae32b68",
  );
});

test("appsWithDeployments filters empty apps but keeps errored ones", () => {
  const apps = [
    { name: "a", deployments: [{ status: "finished" }] },
    { name: "b", deployments: [] },
    { name: "c", deployments: null },
    { name: "d", deployments: [], error: "HTTP 500" },
  ];
  const shown = Model.appsWithDeployments(apps);
  assert.equal(shown.length, 2);
  assert.equal(shown[0].name, "a");
  assert.equal(shown[1].name, "d");
  assert.equal(Model.appsWithDeployments(null).length, 0);
  assert.equal(Model.appsWithDeployments("nope").length, 0);
});

test("runningAppNames collects and dedupes", () => {
  const status = Model.parseLine(JSON.stringify(sampleStatus({
    servers: [
      {
        name: "home", url: "u", online: true, running: 2, queued: 0, failed: 0,
        apps: [
          { name: "website", deployments: [{ status: "in_progress" }, { status: "in_progress" }] },
          { name: "api", deployments: [{ status: "queued" }] },
        ],
      },
    ],
  })));
  const names = Model.runningAppNames(status);
  assert.equal(names.length, 1);
  assert.equal(names[0], "website");
  assert.equal(Model.runningAppNames(null).length, 0);
});

test("shortName truncates with ellipsis", () => {
  assert.equal(Model.shortName("short", 14), "short");
  assert.equal(Model.shortName("a-very-long-name", 14), "a-very-long-n\u2026");
});

test("navigableRows lists the host then clickable deployments", () => {
  const server = sampleStatus().servers[0];
  server.apps.push({
    uuid: "u2",
    name: "api",
    deployments: [
      { status: "queued", commit: "abc" },
      { status: "finished", commit: "def", deploymentUrl: "https://coolify.example.com/deployment/2" },
    ],
  });
  server.apps.push({ uuid: "u3", name: "empty", deployments: [] });
  const rows = JSON.parse(JSON.stringify(Model.navigableRows(server)));
  assert.deepEqual(rows, [
    { id: "server:https://coolify.example.com", url: "https://coolify.example.com" },
    { id: "dep:https://coolify.example.com/deployment/1", url: "https://coolify.example.com/deployment/1" },
    { id: "dep:https://coolify.example.com/deployment/2", url: "https://coolify.example.com/deployment/2" },
  ]);
  assert.equal(Model.navigableRows(null).length, 0);
  assert.equal(Model.navigableRows({ url: "", apps: [] }).length, 0);
});

test("navigableRows keeps ids stable when a deployment is prepended", () => {
  const server = sampleStatus().servers[0];
  const before = JSON.parse(JSON.stringify(Model.navigableRows(server)));
  const original = before.find(row => row.url === "https://coolify.example.com/deployment/1");
  assert.ok(original);
  const host = before.find(row => row.url === "https://coolify.example.com");
  assert.ok(host);

  server.apps[0].deployments.unshift({
    status: "queued",
    commit: "new",
    commitMessage: "newest",
    deploymentUrl: "https://coolify.example.com/deployment/9",
  });
  const after = JSON.parse(JSON.stringify(Model.navigableRows(server)));
  const same = after.find(row => row.id === original.id);
  assert.ok(same);
  assert.equal(same.url, original.url);
  assert.equal(after.find(row => row.id === host.id).url, host.url);
  assert.equal(after[1].url, "https://coolify.example.com/deployment/9");
  assert.notEqual(after[1].id, original.id);
});

test("stripMarkup removes markup-significant characters", () => {
  assert.equal(Model.stripMarkup("plain"), "plain");
  assert.equal(Model.stripMarkup("<b>x</b>"), "bx/b");
  assert.equal(Model.stripMarkup("a & b \"c\" 'd'"), "a  b c d");
  assert.equal(Model.stripMarkup(""), "");
  assert.equal(Model.stripMarkup(null), "");
  // Glyphs used by the widget must pass through untouched.
  assert.equal(
    Model.stripMarkup(GLYPH_ROCKET + " " + GLYPH_REFRESH + " " + GLYPH_ALERT),
    GLYPH_ROCKET + " " + GLYPH_REFRESH + " " + GLYPH_ALERT,
  );
});

test("statusWord humanizes states", () => {
  assert.equal(Model.statusWord("in_progress"), "running");
  assert.equal(Model.statusWord("queued"), "queued");
  assert.equal(Model.statusWord("finished"), "finished");
  assert.equal(Model.statusWord("failed"), "failed");
  assert.equal(Model.statusWord("cancelled"), "cancelled");
  assert.equal(Model.statusWord("mystery"), "deployment");
});
