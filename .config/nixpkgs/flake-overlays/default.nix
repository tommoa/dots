inputs: _self: super: let
  unstable = import inputs.nixpkgs-unstable {
    system = super.stdenv.hostPlatform.system;
    config.allowUnfree = true;
  };

  llmAgents = inputs.llm-agents.packages.${super.stdenv.hostPlatform.system};

  t3code = llmAgents.t3code.override {
    t3code-unwrapped = llmAgents.t3code.unwrapped.overrideAttrs (old: {
      postPatch =
        old.postPatch
        + ''
          highlightingExtensions=packages/client-runtime/src/highlightingExtensions.ts
          if [[ ! -f "$highlightingExtensions" ]]; then
            highlightingExtensions=apps/web/src/lib/syntaxHighlighting.ts
          fi
          substituteInPlace "$highlightingExtensions" \
            --replace-fail 'setCustomExtension("xslt", "xml");' 'setCustomExtension("xslt", "xml");
          setCustomExtension("tin", "cpp");
          setCustomExtension("itin", "cpp");'
        '';
    });
  };

  neovim-unwrapped-wasm =
    (unstable.neovim-unwrapped.override {
      wasmSupport = true;
    }).overrideAttrs (old: {
      postPatch =
        builtins.replaceStrings
        ["find_package(Wasmtime 36.0.6 EXACT REQUIRED)"]
        ["find_package(Wasmtime 36.0 EXACT REQUIRED)"]
        old.postPatch;
    });
in {
  # Zen Browser currently requires ffmpeg_9, while the 26.05 release
  # nixpkgs followed by this flake still exposes ffmpeg_7. Reuse the
  # already-pinned unstable package so Zen's package and wrapper can resolve
  # the dependency without moving the whole system to unstable.
  ffmpeg_9 = unstable.ffmpeg_9;

  neovim-unwrapped = neovim-unwrapped-wasm;
  neovim = unstable.wrapNeovim neovim-unwrapped-wasm {};

  inherit (llmAgents) codex cursor-agent opencode2;
  inherit t3code;
  t3code-desktop = llmAgents.t3code-desktop.override {inherit t3code;};
  pi-coding-agent = llmAgents.pi;
}
