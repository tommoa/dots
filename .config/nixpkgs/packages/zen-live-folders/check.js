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
    for (const type of ["reviewboard", "bitbucket"]) {
      ensure(folders.registry.has(type) && previews.registry.has(type), "Missing " + type + " provider");
    }
    ensure(folders.registry.has("github") && previews.registry.has("github-pull"), "Missing GitHub");
    const restored = Services.env.get("ZEN_PROBE_FOLDER");

    const stamp = minute => new Date(Date.UTC(2026, 0, 1, 0, minute)).toISOString();
    const activity = { type: "diff", timestamp: stamp(1), user: { username: "author" } };
    let outgoingStamp = stamp(restored ? 3 : 1);
    let activityRequests = 0;
    let issues = 1;
    let approvals = 2;
    if (!live) {
      folders.registry.get("reviewboard").prototype.request = async url => {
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

    // Bitbucket names are case-insensitive, so the fixture mixes case.
    const reviewing = { comments: 0, commit: "a", status: "UNAPPROVED", latest: { action: "RESCOPED", user: { name: "demo" } } };
    const authored = { comments: 0, tasks: 1, statuses: ["APPROVED", "UNAPPROVED"] };
    let bitbucketActivityRequests = 0;
    if (!live) {
      const pull = (id, project, slug, fields) => ({
        id, version: 1, state: "OPEN", title: "Example pull request", updatedDate: 0,
        author: { user: { name: "demo", displayName: "Demo" } },
        toRef: { repository: { slug, project: { key: project } } }, ...fields,
      });
      folders.registry.get("bitbucket").prototype.request = async url => {
        const ok = body => ({ status: 200, finalUrl: url, text: typeof body === "string" ? body : JSON.stringify(body) });
        if (url.endsWith("/plugins/servlet/applinks/whoami")) return ok("toma\n");
        if (url.includes("/activities?")) {
          bitbucketActivityRequests++;
          if (reviewing.latest.action === "fail") throw new Error("Unavailable");
          // Read in the wrong order, the older comment would wrongly hide the pull request.
          const values = [{ createdDate: 2, ...reviewing.latest }, { action: "COMMENTED", createdDate: 1, user: { name: "toma" } }];
          if (reviewing.oldestFirst) values.reverse();
          return ok({ start: 0, isLastPage: false, nextPageStart: 2, values });
        }
        if (url.includes("role=REVIEWER")) {
          return ok({ start: 0, isLastPage: true, values: [pull(7, "PROJ", "repo", {
            fromRef: { latestCommit: reviewing.commit },
            reviewers: [{ user: { name: "Toma" }, status: reviewing.status }],
            properties: { commentCount: reviewing.comments, openTaskCount: 1 },
          })] });
        }
        // The second page also checks that the personal project's key matches its page URL.
        const secondPage = url.endsWith("&start=1");
        return ok({ start: secondPage ? 1 : 0, isLastPage: secondPage, nextPageStart: 1, values: [secondPage ?
          pull(8, "PROJ", "repo", { reviewers: [], properties: { openTaskCount: 0 } }) :
          pull(3, "~TOMA", "dotfiles", {
            author: { user: { name: "toma" } },
            reviewers: authored.statuses.map((status, i) => ({ user: { name: "reviewer" + i }, status })),
            properties: { commentCount: authored.comments, openTaskCount: authored.tasks },
          })] });
      };
    }
    const personal = Services.io.newURI("https://bitbucket.metamako.com/users/toma/repos/dotfiles/pull-requests/3/diff");
    ensure(previews.registry.get("bitbucket").scope(personal) === "~toma/dotfiles/3",
           "Personal pull request URL does not match its item");

    // Each scenario runs after the generic checks, with `refresh` and `dismiss` bound to its item.
    const scenarios = {
      "reviewboard:incoming": {
        item: "42", counts: "2 Ship Its · 1 open issue",
        async run({ refresh, dismiss }) {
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
        },
      },
      "reviewboard:outgoing": {
        item: "43", counts: "2 Ship Its · 1 open issue",
        loaded(folder, tabs) {
          const draft = folder.items.find(item => item.id === "44");
          ensure(tabs.length === 2 && draft?.title === "Draft review #44" &&
                 draft.details.author === "toma", "Missing draft or published review");
        },
        async run({ refresh, dismiss, tabs }) {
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
        },
      },
      "bitbucket:incoming": {
        item: "proj/repo/7", counts: "0 approvals · 1 open task",
        async run({ refresh, dismiss }) {
          await dismiss();
          ensure(bitbucketActivityRequests === 1, "Repeated lookup for unchanged pull request");
          Object.assign(reviewing, { comments: 1, latest: { action: "COMMENTED", user: { name: "other" } } });
          await refresh(true, "Another comment did not undo a manual dismissal");
          await dismiss();
          Object.assign(reviewing, { status: "APPROVED", latest: { action: "APPROVED", user: { name: "Toma" } } });
          await refresh(false, "My approval did not close the tab");
          Object.assign(reviewing, { commit: "b", status: "UNAPPROVED", latest: { action: "RESCOPED", user: { name: "demo" } } });
          await refresh(true, "New commits did not reopen the tab");
          Object.assign(reviewing, { comments: 2, latest: { action: "COMMENTED", user: { name: "toma" } } });
          await refresh(false, "My comment did not close the tab");
          Object.assign(reviewing, { comments: 3, latest: { action: "COMMENTED", user: { name: "demo" } } });
          await refresh(true, "Author reply did not reopen the tab");
          Object.assign(reviewing, { comments: 4, oldestFirst: true, latest: { action: "COMMENTED", user: { name: "demo" } } });
          await refresh(true, "Activity in an unexpected order closed the tab");
          Object.assign(reviewing, { status: "NEEDS_WORK", oldestFirst: false, latest: { action: "fail" } });
          await refresh(true, "Missing activity closed the tab");
          Object.assign(reviewing, { latest: { action: "COMMENTED", user: { name: "toma" } } });
          await refresh(false, "Activity failure was cached");
        },
      },
      "bitbucket:outgoing": {
        item: "~toma/dotfiles/3", counts: "1 approval · 1 open task",
        loaded(folder, tabs) {
          const mine = folder.items.find(item => item.id === "~toma/dotfiles/3");
          ensure(tabs.length === 2 && mine?.details.author === "toma", "Missing second page or author");
        },
        async run({ refresh, dismiss, tabs }) {
          authored.tasks = 0;
          await refresh(false, "Approved pull request stayed open");
          ensure(tabs().length === 1, "Unapproved pull request closed with approved one");
          authored.statuses = ["APPROVED", "NEEDS_WORK"];
          await refresh(true, "Needs Work did not reopen the tab");
          authored.statuses = ["UNAPPROVED", "UNAPPROVED"];
          await refresh(true, "Revoked approval closed the tab");
          authored.statuses = ["APPROVED", "UNAPPROVED"];
          await refresh(false, "One approval was insufficient");
          authored.tasks = 1;
          await refresh(true, "Open task did not reopen the tab");

          await dismiss();
          authored.comments = 1;
          await refresh(true, "New outgoing activity did not undo a manual dismissal");
          await dismiss();
        },
      },
    };

    // The first launch gives these folders an earlier default name (null)
    // or one picked by hand. Only the defaults change after restart.
    const renames = { "reviewboard:incoming": null, "bitbucket:incoming": null, "bitbucket:outgoing": "Picked by hand" };
    const pendingRenames = [];

    // Test the menu and actual scheduled fetches, including automatic restoration.
    const ids = [];
    let shownCount = 0;
    for (const [name, scenario] of Object.entries(scenarios)) {
      const [type, queue] = name.split(":");
      const Provider = folders.registry.get(type);
      const names = { reviewboard: reviewBoard, bitbucket }[type].queues.get(queue);
      const menu = w.document.getElementById("zen-" + type + "-" + queue);
      ensure(menu, "Missing " + name + " menu item");
      if (!restored) menu.doCommand();
      const find = () => [...folders.liveFolders.values()].find(
        f => f instanceof Provider && f.state.type === queue
      );
      // A clean live profile has no Bitbucket session.
      const signedOut = live && type === "bitbucket";
      for (let i = 0; i < 400 && !find()?.items && !(signedOut && find()?.state.lastFailure); i++) await wait(100);
      const folder = find();
      ensure(folder, "Missing " + name + " folder");
      const group = folders.getFolderForLiveFolder(folder);
      const tabs = () => group.tabs.filter(t => t.hasAttribute("zen-live-folder-item-id"));
      ids.push(folder.id);
      const expected = restored && renames[name] || names.name;
      for (let i = 0; i < 50 && group.label !== expected; i++) await wait(100);
      ensure(group.label === expected, "Folder " + name + " is named " + group.label);
      if (!restored && name in renames) pendingRenames.push([group, renames[name] ?? names.formerly]);
      if (signedOut) {
        ensure(folder.state.lastFailure === "Not signed in" && !tabs().length, "Unexpected signed-out " + name);
        log(name + " reported Not signed in");
        continue;
      }
      ensure(folder.items && !folder.state.lastErrorId, "Failed to load " + name);
      for (let i = 0; i < 100 && tabs().length !== folder.items.length; i++) await wait(100);
      ensure(tabs().length === folder.items.length, "Incorrect tab count");
      ensure(new Set(tabs().map(t => t.getAttribute("zen-live-folder-item-id"))).size === tabs().length,
             "Duplicate managed tabs");
      log(name + " tab count " + tabs().length);
      if (!live) scenario.loaded?.(folder, tabs());
      if (!tabs().length && live) continue;
      const key = folder.id + ":" + scenario.item;
      const tab = tabs().find(t => t.getAttribute("zen-live-folder-item-id") === key) || tabs()[0];
      ensure(tab?.pinned && previews.isAnchorTab(tab), "No pinned preview anchor");
      const preview = previews.integrationFor(tab);
      ensure(preview?.type === type, "Wrong provider");
      await previews.refresh(preview, { force: true });
      const [item] = previews.status(preview.contextKey).items;
      ensure(item && item.number === Number(preview.scope.split("/").pop()), "Missing " + name + " item");
      if (!live) ensure(item.title.includes(scenario.counts), "Missing counts");
      const shown = new Promise(resolve => {
        ui.panel.addEventListener("popupshown", () => {
          const card = ui.panel.querySelector(".zen-integrations-pull");
          resolve(ui.panel.state === "open" && card?.textContent);
        }, { once: true });
      });
      tab.dispatchEvent(new w.CustomEvent("TabHoverStart", { bubbles: true }));
      const text = await Promise.race([shown, wait(5000)]);
      ensure(text && [item.title, item.author, "#" + item.number].every(s => text.includes(s)),
             "Native popup did not show " + name + " item");
      shownCount++;
      ui.hide();
      await wait(400);
      if (live) continue;

      // Sign-in pages, signed-out sessions and partial queues must leave the managed tab intact.
      const failures = type === "reviewboard" ?
        ["<html>Sign in</html>", '{"stat":"ok","total_results":1,"review_requests":[]}'] :
        ["", "<html>Log in</html>", '{"start":0,"values":[],"isLastPage":false,"nextPageStart":0}'];
      const real = folder.request.bind(folder);
      for (const text of failures) {
        // An empty body also signs Bitbucket out. The others replace only the queue.
        folder.request = async (url, container) => !text || !url.endsWith("/whoami") ?
          { status: 200, finalUrl: url, text } : real(url, container);
        await folder.refresh();
        ensure(folder.state.lastErrorId && folder.state.lastFailure && tabs().includes(tab), "Failed refresh dropped a tab");
      }
      delete folder.request;
      await folder.refresh();
      ensure(!folder.state.lastErrorId && !folder.state.lastFailure && tabs().includes(tab), "Refresh failed to recover");

      const hasTab = () => tabs().some(t => t.getAttribute("zen-live-folder-item-id") === key);
      const refresh = async (visible, reason) => {
        await folder.refresh();
        for (let i = 0; i < 50 && hasTab() !== visible; i++) await wait(50);
        ensure(!folder.state.lastErrorId && hasTab() === visible, reason);
        ensure(folder.state.autoClosed.includes(scenario.item) !== visible, "Incorrect automatic close state");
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
          !folder.state.autoClosed.includes(scenario.item), "Unchanged manual dismissal lost");
      };
      await scenario.run({ refresh, dismiss, tabs });
      log("verified automatic and manual closure and reopening for " + name);
    }
    ensure(shownCount || live, "Missing preview");
    log("verified previews " + shownCount);
    for (const [group, label] of pendingRenames) {
      group.name = label;
      group.dispatchEvent(new w.CustomEvent("ZenFolderRenamed", { bubbles: true }));
    }
    log(restored ? "verified folder renames" : "renamed " + pendingRenames.length + " folders");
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
