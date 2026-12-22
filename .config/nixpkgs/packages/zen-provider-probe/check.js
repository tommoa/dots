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
    if (!live) {
      Provider.prototype.request = async url => {
        const outgoing = url.includes("from-user=");
        const id = outgoing ? 43 : 42;
        const review = {
          id, public: true, summary: "Example review", status: "pending", issue_open_count: 1,
          ship_it_count: 2, links: { submitter: { title: "Demo" } },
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
    const restored = Services.env.get("ZEN_PROBE_FOLDER");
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
