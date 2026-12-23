(() => {
  const load = name => ChromeUtils.importESModule(
    "resource:///modules/zen/" + name + ".sys.mjs", { global: "shared" }
  );
  const { ZenLiveFoldersManager: folders } = load("ZenLiveFoldersManager");
  const { ZenIntegrationsManager: previews } = load("integrations/ZenIntegrationsManager");
  const { nsZenLiveFolderProvider } = load("ZenLiveFolder");
  const { nsZenIntegration } = load("integrations/ZenIntegration");
  const { fetchWithContainer } = ChromeUtils.importESModule("resource:///modules/ZenContainerFetch.sys.mjs");
  const sources = [reviewBoard, bitbucket];

  function register(source) {
    class QueueFolder extends nsZenLiveFolderProvider {
      static type = source.type;
      static source = source;

      constructor(options) {
        super(options);
        // Zen persists the tab list but the preview details are kept in memory.
        this.state.lastFetched = 0;
      }

      get container() {
        const folder = this.manager.getFolderForLiveFolder(this);
        const space = folder?.documentGlobal.gZenWorkspaces.getWorkspaceFromId(
          folder.getAttribute("zen-workspace-id")
        );
        return space ? space.containerTabId || 0 : null;
      }

      request(url, userContextId) {
        return fetchWithContainer(url, {
          userContextId, timeout: 30000, headers: { Accept: "application/json" },
        });
      }

      async fetchItems() {
        try {
          const container = this.container;
          if (container === null) throw new source.Error("Missing workspace");
          const request = url => this.request(url, container);
          const username = await source.username(request);
          const items = await source.getItems(this.state.type, username, request);
          // Zen also records automatic TabClose events as dismissals. Recheck
          // those every time, and manual dismissals after any new activity.
          const reconsider = new Set(this.state.autoClosed);
          const seen = this.state.versions ?? {};
          for (const { id, version } of items) {
            if (id in seen && seen[id] !== version) reconsider.add(id);
          }
          const dismissed = id => !reconsider.has(id) && this.manager.dismissedItems.has(this.id + ":" + id);
          let responses;
          if (source.queues.get(this.state.type).closeOnResponse) {
            responses = await this.checkResponses(items.filter(item => !dismissed(item.id)),
              username, request, this.fetchedContainer === container ? this.responses : null);
          }
          if (this.container !== container) throw new source.Error("Workspace changed");
          delete this.state.lastFailure;
          this.fetchedContainer = container;
          this.responses = responses;

          // Commit the new baseline only after validating the complete queue.
          // Keeping unchanged dismissals in the result lets Zen remember them.
          this.state.versions = Object.fromEntries(items.map(({ id, version }) => [id, version]));
          for (const id of reconsider) this.manager.dismissedItems.delete(this.id + ":" + id);
          this.state.autoClosed = items.filter(item => item.caughtUp && !dismissed(item.id))
            .map(item => item.id);
          return items.filter(item => !item.caughtUp || dismissed(item.id));
        } catch (error) {
          // Never store response text, review details or redirect URLs.
          this.state.lastFailure = error instanceof source.Error ? error.message :
            error instanceof SyntaxError ? "Invalid JSON" : "Request failed";
          // An empty array means a successful refresh with no pending reviews.
          return "zen-live-folder-failed-fetch";
        }
      }

      // An item is caught up while your own response is its latest activity.
      // Look each one up once per version, a few at a time.
      async checkResponses(items, username, request, cache) {
        const next = new Map();
        const pending = items.values();
        const me = username.toLowerCase();
        const worker = async () => {
          for (const item of pending) {
            let response = cache?.get(item.id);
            if (response?.version !== item.version) {
              try {
                response = { version: item.version, by: await source.respondedBy(item, request) };
              } catch {
                // Missing activity must never close a tab. Retry on the next refresh.
                continue;
              }
            }
            next.set(item.id, response);
            item.caughtUp = response.by?.toLowerCase() === me;
          }
        };
        await Promise.all(Array.from({ length: Math.min(4, items.length) }, worker));
        return next;
      }

      serialize() { return { state: { ...this.state } }; }
    }

    class QueuePreview extends nsZenIntegration {
      static type = source.type;
      static kind = "pull";
      static alwaysOn = true;
      static matches(uri) { return source.matches(uri); }
      static anchorsTab(tab) {
        const item = tab.getAttribute("zen-live-folder-item-id");
        return !!item && folders.getFolder(item.split(":")[0]) instanceof QueueFolder;
      }
      static scope(uri) { return source.scope(uri); }
      async fetchItems() {
        for (const folder of folders.liveFolders.values()) {
          if (!(folder instanceof QueueFolder) || folder.fetchedContainer !== this.userContextId ||
              folder.container !== this.userContextId) continue;
          const item = folder.items?.find(item => item.id === this.scope);
          if (item) return [item.details];
        }
        return [];
      }
    }

    folders.registry.set(source.type, QueueFolder);
    previews.registry.set(source.type, QueuePreview);
    return QueueFolder;
  }

  const providers = new Map(sources.map(source => [source, register(source)]));

  // Folders keep their name once created. Rename those still carrying an
  // earlier default, leaving any name the user chose alone.
  async function renameDefaultFolders() {
    await folders.stateRestored.promise;
    for (const live of folders.liveFolders.values()) {
      const queue = live.constructor.source?.queues.get(live.state.type);
      const folder = queue && folders.getFolderForLiveFolder(live);
      if (!folder || folder.label !== queue.formerly) continue;
      folder.name = queue.name;
      folder.dispatchEvent(new folder.ownerGlobal.CustomEvent("ZenFolderRenamed", { bubbles: true }));
    }
  }

  // Zen's built-in creation command only knows about RSS and GitHub.
  Services.obs.addObserver(win => {
    renameDefaultFolders();
    const menu = win.document.querySelector("#zen-panel-ui-live-folder-create > menupopup");
    if (!menu) return;
    for (const [source, Provider] of providers) {
      for (const [queue, { label, name }] of source.queues) {
        const id = "zen-" + source.type + "-" + queue;
        if (menu.querySelector("#" + id)) continue;
        const entry = win.document.createXULElement("menuitem");
        entry.id = id;
        entry.setAttribute("label", label);
        entry.addEventListener("command", async () => {
          await folders.stateRestored.promise;
          const workspaceId = win.gZenWorkspaces.activeWorkspace;
          for (const live of folders.liveFolders.values()) {
            if (!(live instanceof Provider) || live.state.type !== queue) continue;
            const folder = folders.getFolderForLiveFolder(live);
            if (folder?.getAttribute("zen-workspace-id") === workspaceId) {
              folder.collapsed = false;
              await live.refresh();
              return;
            }
          }
          const folder = win.gZenFolders.createFolder([], {
            label: name, workspaceId, isLiveFolder: true, collapsed: false,
          });
          await folders.adoptSyncedFolder(folder.id, {
            type: source.type, state: { type: queue, interval: 5 * 60 * 1000 },
          });
        });
        menu.appendChild(entry);
      }
    }
  }, "browser-delayed-startup-finished");
})();
