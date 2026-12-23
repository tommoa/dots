inputs: _self: super: let
  inherit (super.stdenv.hostPlatform) system;
  unstable = inputs.nixpkgs-unstable.legacyPackages.${system};
  llmAgents = inputs.llm-agents.packages.${system};

  t3codeBaseUnwrapped = llmAgents.t3code.unwrapped.overrideAttrs (old: {
    patches = (old.patches or []) ++ [./t3code-opencode-service.patch];
  });

  t3code = llmAgents.t3code.override {
    # A desktop without a local service needs no bundled provider CLIs.
    providerPackages = [];
    t3code-unwrapped = t3codeBaseUnwrapped;
  };

  neovim-unwrapped-wasm =
    (unstable.neovim-unwrapped.override {
      wasmSupport = true;
    }).overrideAttrs {
      # Skip nixpkgs' stale WASM-only substitution; Neovim accepts the packaged Wasmtime.
      inherit (unstable.neovim-unwrapped) postPatch;

      # Skip upstream treesitter tests to avoid instantiating pkgsCross.wasm32-wasip1
      # solely for the lua.wasm test fixture.
      doCheck = false;
    };
in {
  neovim = unstable.wrapNeovim neovim-unwrapped-wasm {};

  zen-reviewboard = super.callPackage ../packages/zen-provider-probe {
    zen = inputs.zen-browser.packages.${system}.beta;
  };

  inherit (llmAgents) codex opencode2;
  inherit t3code;
}
