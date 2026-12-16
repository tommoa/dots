inputs: _self: super: let
  unstable = import inputs.nixpkgs-unstable {
    system = super.stdenv.hostPlatform.system;
    config.allowUnfree = true;
  };

  llmAgents = inputs.llm-agents.packages.${super.stdenv.hostPlatform.system};

  t3code = llmAgents.t3code.override {
    # A desktop without a local service needs no bundled provider CLIs.
    providerPackages = [];
    t3code-unwrapped = llmAgents.t3code.unwrapped.overrideAttrs (old: {
      postPatch =
        old.postPatch
        + ''
          substituteInPlace packages/client-runtime/src/highlightingExtensions.ts \
            --replace-fail 'setCustomExtension("xslt", "xml");' 'setCustomExtension("xslt", "xml");
          setCustomExtension("tin", "cpp");
          setCustomExtension("itin", "cpp");'
        '';
    });
  };

  # Build the WASM test fixture from the same grammar as Neovim's native Lua parser.
  luaWasmParser = unstable.pkgsCross.wasm32-wasip1.neovim-unwrapped.treesitter-parsers.lua;

  neovim-unwrapped-wasm =
    (unstable.neovim-unwrapped.override {
      wasmSupport = true;
    }).overrideAttrs {
      # Skip nixpkgs' stale WASM-only substitution; Neovim accepts the packaged Wasmtime.
      inherit (unstable.neovim-unwrapped) postPatch;

      # Nixpkgs installs only native parsers. Expose lua.wasm just for the test suite.
      preCheck = ''
        ln -s ${luaWasmParser}/parser.wasm "$out/lib/nvim/parser/lua.wasm"
      '';
      postCheck = ''
        rm "$out/lib/nvim/parser/lua.wasm"
      '';
    };
in {
  # Zen Browser currently requires ffmpeg_9, while the 26.05 release
  # nixpkgs followed by this flake still exposes ffmpeg_7. Reuse the
  # already-pinned unstable package so Zen's package and wrapper can resolve
  # the dependency without moving the whole system to unstable.
  ffmpeg_9 = unstable.ffmpeg_9;

  neovim = unstable.wrapNeovim neovim-unwrapped-wasm {};

  inherit (llmAgents) codex opencode2;
  inherit t3code;
}
