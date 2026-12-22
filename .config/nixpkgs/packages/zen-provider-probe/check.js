// This file is excluded from the interactive launcher.
Services.obs.addObserver(async function ready(win) {
  Services.obs.removeObserver(ready, "browser-delayed-startup-finished");
  if (Services.env.get("ZEN_PROBE_PROFILE") !== Services.dirsvc.get("ProfD", Ci.nsIFile).path) return;
  const log = text => dump("PROBE: " + text + "\n");
  const wait = ms => new Promise(resolve => win.setTimeout(resolve, ms));
  const ensure = (condition, message) => {
    if (!condition) throw new Error(message);
  };
  const live = Services.env.get("ZEN_PROBE_LIVE") === "1";
  try {
    const { ZenLiveFoldersManager: folders } = ChromeUtils.importESModule(
      "resource:///modules/zen/ZenLiveFoldersManager.sys.mjs", { global: "shared" }
    );
    await folders.stateRestored.promise;
    const w = folders.window;
    const ui = w.gZenIntegrationsUI;
    const previews = ui.manager;
    await previews.stateRestored.promise;
    const Provider = folders.registry.get("reviewboard");
    ensure(Provider && previews.registry.has("reviewboard"), "Missing provider");
    ensure(folders.registry.has("github") && previews.registry.has("github-pull"), "Missing GitHub");
    const restored = Services.env.get("ZEN_PROBE_FOLDER");
    const stamp = minute => new Date(Date.UTC(2026, 0, 1, 0, minute)).toISOString();
    const activity = { type: "diff", timestamp: stamp(1), user: { username: "author" } };
    let outgoingStamp = stamp(restored ? 3 : 1);
    let activityRequests = 0;
    let issues = 1;
    let approvals = 2;
    if (!live) {
      Provider.prototype.request = async url => {
        if (url.includes("/last-update/")) {
          activityRequests++;
          if (activity.type === "fail") throw new Error("Unavailable");
          return { status: 200, finalUrl: url, text: JSON.stringify({ stat: "ok", last_update: activity }) };
        }
        const outgoing = url.includes("from-user=");
        const id = outgoing ? 43 : 42;
        const review = {
          id, public: true, summary: "Example review", status: "pending", issue_open_count: issues,
          last_updated: outgoing ? outgoingStamp : activity.timestamp,
          ship_it_count: approvals, links: { submitter: { title: "Demo" } },
        };
        const draft = { id: 44, public: false, summary: "", status: "pending" };
        const secondPage = url.endsWith("&start=1");
        return { status: 200, finalUrl: url, text: JSON.stringify({
          stat: "ok", total_results: outgoing ? 2 : 1,
          review_requests: [secondPage ? draft : review],
          links: outgoing && !secondPage ? { next: { href: "https://example.invalid/" } } : {},
        }) };
      };
    }
    // Test the menu and actual scheduled fetches, including automatic restoration.
    const ids = [];
    let shownCount = 0;
    for (const queue of ["incoming", "outgoing"]) {
      const menu = w.document.getElementById("zen-reviewboard-" + queue);
      ensure(menu, "Missing " + queue + " menu item");
      if (!restored) menu.doCommand();
      const find = () => [...folders.liveFolders.values()].find(
        f => f instanceof Provider && f.state.type === queue
      );
      for (let i = 0; i < 400 && !find()?.items; i++) await wait(100);
      const folder = find();
      ensure(folder?.items && !folder.state.lastErrorId, "Failed to load " + queue);
      ids.push(folder.id);
      const group = folders.getFolderForLiveFolder(folder);
      const tabs = () => group.tabs.filter(t => t.hasAttribute("zen-live-folder-item-id"));
      for (let i = 0; i < 100 && tabs().length !== folder.items.length; i++) await wait(100);
      ensure(tabs().length === folder.items.length, "Incorrect tab count");
      ensure(new Set(tabs().map(t => t.getAttribute("zen-live-folder-item-id"))).size === tabs().length,
             "Duplicate managed tabs");
      log(queue + " tab count " + tabs().length);
      if (!live && queue === "outgoing") {
        const draft = folder.items.find(item => item.id === "44");
        ensure(tabs().length === 2 && draft?.title === "Draft review #44" &&
               draft.details.author === "toma", "Missing draft or published review");
      }
      if (!tabs().length && live) continue;
      const tab = tabs().find(t => !t.getAttribute("zen-live-folder-item-id").endsWith(":44")) || tabs()[0];
      ensure(tab?.pinned && previews.isAnchorTab(tab), "No pinned preview anchor");
      const preview = previews.integrationFor(tab);
      ensure(preview?.type === "reviewboard", "Wrong provider");
      await previews.refresh(preview, { force: true });
      const [item] = previews.status(preview.contextKey).items;
      ensure(item && item.number === Number(preview.scope), "Missing review");
      if (!live) ensure(item.title.includes("2 Ship Its · 1 open issue"), "Missing counts");
      const shown = new Promise(resolve => {
        ui.panel.addEventListener("popupshown", () => {
          const card = ui.panel.querySelector(".zen-integrations-pull");
          resolve(ui.panel.state === "open" && card?.textContent);
        }, { once: true });
      });
      tab.dispatchEvent(new w.CustomEvent("TabHoverStart", { bubbles: true }));
      const text = await Promise.race([shown, wait(5000)]);
      ensure(text && [item.title, item.author, "#" + item.number].every(s => text.includes(s)),
             "Native popup did not show " + queue + " review");
      shownCount++;
      ui.hide();
      await wait(400);
      if (!live) {
        // Login pages and partial queues must leave the managed tab intact.
        for (const text of ["<html>Sign in</html>", '{"stat":"ok","total_results":1,"review_requests":[]}']) {
          folder.request = async url => ({ status: 200, finalUrl: url, text });
          await folder.refresh();
          ensure(folder.state.lastErrorId && folder.state.lastFailure && tabs().includes(tab), "Failed refresh dropped a tab");
        }
        delete folder.request;
        await folder.refresh();
        ensure(!folder.state.lastErrorId && !folder.state.lastFailure && tabs().includes(tab), "Refresh failed to recover");

        const id = queue === "incoming" ? "42" : "43";
        const key = folder.id + ":" + id;
        const hasTab = () => tabs().some(t => t.getAttribute("zen-live-folder-item-id") === key);
        const refresh = async (visible, reason) => {
          await folder.refresh();
          for (let i = 0; i < 50 && hasTab() !== visible; i++) await wait(50);
          ensure(!folder.state.lastErrorId && hasTab() === visible, reason);
          ensure(folder.state.autoClosed.includes(id) !== visible, "Incorrect automatic close state");
          if (!visible) folders.dismissedItems.add(key); // Simulate a late TabClose from Zen.
        };
        const dismiss = async () => {
          const manual = tabs().find(t => t.getAttribute("zen-live-folder-item-id") === key);
          w.gBrowser.removeTab(manual, { animate: false });
          for (let i = 0; i < 50 && !folders.dismissedItems.has(key); i++) await wait(50);
          ensure(folders.dismissedItems.has(key), "Tab close was not registered");
          await folder.refresh();
          await wait(150);
          ensure(!folder.state.lastErrorId && !hasTab() && folders.dismissedItems.has(key) &&
            !folder.state.autoClosed.includes(id), "Unchanged manual dismissal lost");
        };
        if (queue === "incoming") {
          await dismiss();
          ensure(activityRequests === 1, "Repeated lookup for unchanged assignment");
          Object.assign(activity, { type: "review", timestamp: stamp(2), user: { username: "other" } });
          await refresh(true, "Another review did not undo a manual dismissal");
          await dismiss();
          Object.assign(activity, { type: "review", timestamp: stamp(3), user: { username: "toma" } });
          await refresh(false, "My review did not close the tab");
          Object.assign(activity, { type: "diff", timestamp: stamp(4), user: { username: "author" } });
          await refresh(true, "New diff did not reopen the tab");
          Object.assign(activity, { type: "reply", timestamp: stamp(5), user: { username: "toma" } });
          await refresh(false, "My reply did not close the tab");
          Object.assign(activity, { timestamp: stamp(6), user: { username: "author" } });
          await refresh(true, "Author reply did not reopen the tab");
          Object.assign(activity, { type: "fail", timestamp: stamp(7) });
          await refresh(true, "Missing activity closed the tab");
          Object.assign(activity, { type: "review", user: { username: "toma" } });
          await refresh(false, "Activity failure was cached");
          // Leave the only assignment hidden across restart.
        } else {
          issues = 0;
          await refresh(false, "Approved review stayed open");
          ensure(tabs().length === 1, "Draft closed with approved review");
          approvals = 0;
          await refresh(true, "Revoked approval did not reopen the tab");
          approvals = 1;
          await refresh(false, "One approval was insufficient");
          issues = 1;
          await refresh(true, "Open issue did not reopen the tab");

          await dismiss();
          outgoingStamp = stamp(restored ? 4 : 2);
          await refresh(true, "New outgoing activity did not undo a manual dismissal");
          // The second launch must notice activity since this dismissal
          // even though the new timestamp predates the local fetch time.
          await dismiss();
        }
        log("verified automatic and manual closure and reopening for " + queue);
      }
    }
    ensure(shownCount || live, "Missing preview");
    log("verified previews " + shownCount);
    log((restored ? "restored " : "created ") + ids.join(","));
    folders.saveState(false);
    await wait(1000);
    log("PASS");
  } catch (error) {
    log("FAIL " + error + " " + error.stack);
  } finally {
    Services.startup.quit(Ci.nsIAppStartup.eForceQuit);
  }
}, "browser-delayed-startup-finished");
