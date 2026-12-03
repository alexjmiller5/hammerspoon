// JavaScript for Automation. Run outside Hammerspoon so browser replies cannot stall hotkeys.
function parseAddress(url) {
  const parts = $.NSURLComponents.componentsWithString(url);
  const scheme = ObjC.unwrap(parts.scheme);
  if (scheme !== "http" && scheme !== "https") return null;

  const host = ObjC.unwrap(parts.host);
  if (!host) return null;
  return {
    host: host.toLowerCase(),
    path: ObjC.unwrap(parts.percentEncodedPath) || "/",
    query: new Set((ObjC.unwrap(parts.queryItems) || []).map(item => ObjC.unwrap(item.name))),
  };
}

function scan(browser, rules, probe) {
  const result = { observations: [], unavailableTabs: 0 };
  if (!browser.running()) return result;

  for (const windowId of browser.windows.id()) {
    const window = browser.windows.byId(windowId);
    let tabIds;
    try {
      tabIds = window.tabs.id();
    } catch (_) {
      continue; // A window can disappear while enumerating tabs.
    }
    for (const tabId of tabIds) {
      const tab = window.tabs.byId(tabId);
      try {
        const url = tab.url();
        const address = parseAddress(url);
        if (!address) continue;

        const matching = rules.filter(rule => rule.host === address.host &&
          (rule.path !== undefined ? address.path === rule.path : address.path.startsWith(rule.pathPrefix)) &&
          (!rule.query?.length || rule.query.every(name => address.query.has(name)))
        );
        if (!matching.length) continue;

        const page = JSON.parse(tab.execute({ javascript: probe }));
        if (page.url !== url || typeof page.text !== "string") continue;

        const text = page.text.replace(/\s+/g, " ");
        const matches = matching.map(rule => ({
          rule: rule.id,
          status: page.ready === "complete" && rule.contains.length > 0 &&
            rule.contains.every(phrase => text.includes(phrase)) ? "success" : "candidate",
          close: rule.close === true,
        }));
        const canClose = match => match.status === "success" && match.close;
        const close = matches.some(canClose) && !tab.loading() && tab.url() === url;
        if (close) tab.close();

        for (const match of matches) {
          result.observations.push({
            window: windowId,
            tab: tabId,
            rule: match.rule,
            status: close && canClose(match) ? "closed" : match.status,
          });
        }
      } catch (_) {
        // Apple Event and JavaScript errors can contain callback URLs.
        result.unavailableTabs++;
      }
    }
  }
  return result;
}

function run() {
  ObjC.import("Foundation");
  const data = $.NSFileHandle.fileHandleWithStandardInput.readDataToEndOfFile;
  const json = $.NSString.alloc.initWithDataEncoding(data, $.NSUTF8StringEncoding);
  const { browser, rules, probe } = JSON.parse(ObjC.unwrap(json));
  return JSON.stringify(scan(Application(browser), rules, probe));
}
