(() => {
  const type = "reviewboard";
  const load = name => ChromeUtils.importESModule(
    "resource:///modules/zen/" + name + ".sys.mjs", { global: "shared" }
  );
  const { ZenLiveFoldersManager: folders } = load("ZenLiveFoldersManager");
  const { ZenIntegrationsManager: previews } = load("integrations/ZenIntegrationsManager");
  const { nsZenLiveFolderProvider } = load("ZenLiveFolder");
  const { nsZenIntegration } = load("integrations/ZenIntegration");
  const { fetchWithContainer } = ChromeUtils.importESModule("resource:///modules/ZenContainerFetch.sys.mjs");

  class ReviewFolder extends nsZenLiveFolderProvider {
    static type = type;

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
        const username = Services.prefs.getStringPref("zen.reviewboard.username", "toma");
        if (container === null || !username.trim()) throw new ReviewBoardError("Missing workspace or username");
        const items = await getReviews(this.state.type, username, url => this.request(url, container));
        if (this.container !== container) throw new ReviewBoardError("Workspace changed");
        delete this.state.lastFailure;
        this.fetchedContainer = container;
        return items;
      } catch (error) {
        // Never store response text, review details or redirect URLs.
        this.state.lastFailure = error instanceof ReviewBoardError ? error.message :
          error instanceof SyntaxError ? "Invalid JSON" : "Request failed";
        // An empty array means a successful refresh with no pending reviews.
        return "zen-live-folder-failed-fetch";
      }
    }

    serialize() { return { state: { ...this.state } }; }
  }

  class ReviewPreview extends nsZenIntegration {
    static type = type;
    static kind = "pull";
    static alwaysOn = true;
    static matches(uri) {
      return uri.host === reviewBoardHost && /^\/r\/\d+\//.test(uri.filePath);
    }
    static anchorsTab(tab) {
      const item = tab.getAttribute("zen-live-folder-item-id");
      return !!item && folders.getFolder(item.split(":")[0]) instanceof ReviewFolder;
    }
    static scope(uri) { return uri.filePath.split("/")[2]; }
    async fetchItems() {
      for (const folder of folders.liveFolders.values()) {
        if (!(folder instanceof ReviewFolder) || folder.fetchedContainer !== this.userContextId ||
            folder.container !== this.userContextId) continue;
        const item = folder.items?.find(item => item.id === this.scope);
        if (item) return [item.details];
      }
      return [];
    }
  }

  folders.registry.set(type, ReviewFolder);
  previews.registry.set(type, ReviewPreview);

  // Zen's built-in creation command only knows about RSS and GitHub.
  Services.obs.addObserver(win => {
    const menu = win.document.querySelector("#zen-panel-ui-live-folder-create > menupopup");
    if (!menu || menu.querySelector("#zen-reviewboard-incoming")) return;
    for (const [queue, { label }] of reviewQueues) {
      const entry = win.document.createXULElement("menuitem");
      entry.id = "zen-reviewboard-" + queue;
      entry.setAttribute("label", label);
      entry.addEventListener("command", async () => {
        await folders.stateRestored.promise;
        const workspaceId = win.gZenWorkspaces.activeWorkspace;
        for (const live of folders.liveFolders.values()) {
          if (!(live instanceof ReviewFolder) || live.state.type !== queue) continue;
          const folder = folders.getFolderForLiveFolder(live);
          if (folder?.getAttribute("zen-workspace-id") === workspaceId) {
            folder.collapsed = false;
            await live.refresh();
            return;
          }
        }
        const folder = win.gZenFolders.createFolder([], {
          label, workspaceId, isLiveFolder: true, collapsed: false,
        });
        await folders.adoptSyncedFolder(folder.id, {
          type, state: { type: queue, interval: 5 * 60 * 1000 },
        });
      });
      menu.appendChild(entry);
    }
  }, "browser-delayed-startup-finished");
})();
