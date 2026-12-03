import assert from "node:assert/strict";
import fs from "node:fs";
import vm from "node:vm";

const probe = fs.readFileSync(new URL("../profiles/work/transientTabs.js", import.meta.url), "utf8");
const worker = fs.readFileSync(new URL("../profiles/work/transientTabsWorker.js", import.meta.url), "utf8");
const cleanupRule = {
  id: "cleanup", host: "auth.example.com", path: "/complete",
  query: ["state", "proof"], contains: ["Signed in", "Close this tab"], close: true,
};
const prefixRule = {
  id: "cli", host: "localhost", pathPrefix: "/", contains: ["Signed in", "Close this tab"],
};
const complete = "Signed in.\nClose this tab.";
const callbackURL = "https://auth.example.com/complete?state=PRIVATE&proof=other";

function run(rules, fixtures, running = true) {
  const closed = [];
  const inspected = [];
  const windows = new Map();
  for (const fixture of fixtures) {
    windows.set(fixture.window, [...(windows.get(fixture.window) ?? []), fixture]);
  }
  const browser = {
    running: () => running,
    windows: {
      id: () => [...windows.keys()],
      byId: window => {
        const tabs = windows.get(window);
        return { tabs: {
          id: () => tabs.map(tab => tab.id),
          byId: id => {
            const fixture = tabs.find(tab => tab.id === id);
            let reads = 0;
            return {
              url: () => reads++ === 0 ? fixture.url : fixture.currentURL ?? fixture.url,
              loading: () => fixture.loading ?? false,
              execute: ({ javascript }) => {
                inspected.push([window, id]);
                assert.equal(javascript, probe, "only the fixed probe belongs in the page");
                if (fixture.denied) throw new Error("PRIVATE");
                const document = { readyState: fixture.ready ?? "complete", body: { innerText: fixture.text ?? complete } };
                return vm.runInNewContext(javascript, { location: { href: fixture.pageURL ?? fixture.url }, document, JSON });
              },
              close: () => {
                closed.push([window, id]);
                tabs.splice(tabs.indexOf(fixture), 1);
              },
            };
          },
        } };
      },
    },
  };

  // Foundation's URL component API is provided by osascript on macOS.
  const $ = { NSURLComponents: { componentsWithString: input => {
    const url = new URL(input);
    return {
      scheme: url.protocol.slice(0, -1),
      host: url.hostname,
      percentEncodedPath: url.pathname,
      queryItems: [...url.searchParams.keys()].map(name => ({ name })),
    };
  } } };
  const result = vm.runInNewContext(worker + "\nJSON.stringify(scan(browser, configured, probe));", {
    browser, configured: rules, probe, $, ObjC: { unwrap: value => value },
  });
  return { result: JSON.parse(result), closed, inspected };
}

const tab = (id, options = {}) => ({ window: "10", id, url: callbackURL, ...options });
const response = run([cleanupRule], [
  tab("1"), tab("2", { ready: "loading" }), tab("3", { text: "Signed in" }),
  tab("4", { currentURL: "https://auth.example.com/other" }),
  tab("5", { pageURL: callbackURL + "#changed" }),
  tab("6", { pageURL: "chrome-error://chromewebdata/" }), tab("7", { denied: true }),
  tab("8", { url: "https://auth.example.com.evil.test/complete?state=x&proof=y" }),
  tab("9", { loading: true }), tab("10", { window: "20" }),
  tab("11", { url: "https://auth.example.com/complete?state=PRIVATE" }),
  tab("12", { url: "https://auth.example.com/complete/next?state=x&proof=y", pageURL: callbackURL }),
  tab("13", { url: "https://auth.example.com/complete?state=x&pro%6Ff=#finished" }),
  tab("14", { url: "chrome-error://chromewebdata/" }),
]);
assert.deepEqual(response.closed, [["10", "1"], ["10", "13"], ["20", "10"]],
  "close only live matches identified by window and tab ID");
assert.equal(response.result.unavailableTabs, 1);
assert.equal(response.result.observations.find(row => row.tab === "1").status, "closed");
assert.equal(response.result.observations.find(row => row.tab === "2").status, "candidate");
assert.equal(response.inspected.some(([, id]) => ["8", "11", "12", "14"].includes(id)), false,
  "do not inject into tabs whose native URL does not match");
assert.equal(JSON.stringify(response.result).includes("PRIVATE"), false);
assert.equal(JSON.stringify(response.result).includes("Signed in"), false);

const observations = run([prefixRule, { ...cleanupRule, close: undefined }], [
  tab("1"), tab("2", { url: "http://localhost:54321/next?state=PRIVATE#done" }),
  tab("3", { url: "http://localhost:54321/", text: "ERR_CONNECTION_REFUSED" }),
  tab("4", { url: "file:///tmp/sign-in.html" }),
  tab("5", { url: "https://auth.example.com/complete/?state=x&proof=y" }),
  tab("6", { url: "https://auth.example.com/complete-extra?state=x&proof=y" }),
]);
assert.deepEqual(observations.closed, [], "existing rules still observe");
assert.deepEqual(observations.result.observations.map(row => [row.tab, row.rule, row.status]), [
  ["1", "cleanup", "success"], ["2", "cli", "success"], ["3", "cli", "candidate"],
]);
assert.deepEqual(run([{ ...cleanupRule, contains: [], close: false }], [tab("1")]).result.observations, [
  { window: "10", tab: "1", rule: "cleanup", status: "candidate" },
]);
assert.deepEqual(run([cleanupRule], [tab("1")], false).inspected, [], "never start a closed browser");
console.log("Transient tab worker: matching, opt-in, stable IDs, and redaction passed");
