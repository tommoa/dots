{
  pkgs,
  config,
  lib,
  ...
}: let
  inherit (config.my.aiTools) provider;
  cursorEnabled = config.my.aiTools.profile == "work";
  providerPolicy = effect: resource: {
    action = "provider.use";
    inherit effect resource;
  };
  localRoot = config.my.aiTools.localStateRoot;
  localStateEnabled = localRoot != null;
  localPaths = {
    "${config.home.homeDirectory}/.opencode" = "${localRoot}/.opencode";
    "${config.xdg.dataHome}/opencode" = "${localRoot}/.local/share/opencode";
    "${config.xdg.stateHome}/opencode" = "${localRoot}/.local/state/opencode";
    "${config.xdg.cacheHome}/opencode" = "${localRoot}/.cache/opencode";
  };
  package = pkgs.opencode2;
  cliConfig = builtins.toJSON (import ../opencode/cli.nix);
  # App-specific links keep state local without changing child tools' XDG roots.
  initLocalState = "${pkgs.coreutils}/bin/mkdir -p -m 700 ${lib.escapeShellArgs (builtins.attrValues localPaths)}";
  wrappedPackage = pkgs.symlinkJoin {
    name = "opencode-configured";
    inherit (package) meta version;
    paths = [package];
    nativeBuildInputs = [pkgs.makeWrapper];
    postBuild = ''
      wrapProgram $out/bin/${package.meta.mainProgram or "opencode"} \
        --set OPENCODE_CLI_CONFIG_CONTENT ${lib.escapeShellArg cliConfig} \
        ${lib.optionalString localStateEnabled "--run ${lib.escapeShellArg initLocalState}"}
    '';
  };
  opencodeLiteLLMSource = pkgs.runCommandLocal "opencode-litellm" {} ''
    mkdir -p "$out/opencode/litellm" "$out/ai-providers"
    cp -R ${../opencode/litellm}/. "$out/opencode/litellm/"
    cp ${../ai-providers/routing.ts} "$out/ai-providers/routing.ts"
    cp ${../opencode/models.ts} "$out/opencode/models.ts"
  '';
  cursorPlugin = lib.importJSON ../../../../../packages/cursor-opencode-provider/metadata.json;
  codexPlugins = import ../opencode/codex-plugins.nix {
    inherit lib pkgs;
    plugins = config.my.opencode.codexPlugins;
  };
  codexHooks =
    pkgs.runCommand "opencode-codex-hooks" {
      nativeBuildInputs = [pkgs.bun pkgs.python3];
      CODEX_HOOKS_PLUGINS = builtins.toJSON codexPlugins.hooks;
    } ''
      mkdir -p "$out"
      cp ${../opencode/codex-hooks}/*.ts "$out/"
      export HOME="$TMPDIR"
      CODEX_HOOKS_SOURCE="$out" bun test ${../../../../../tests/opencode_codex_hooks.test.ts}
    '';
in {
  imports = [../ai-tools.nix];

  options.my.opencode.codexPlugins = lib.mkOption {
    type = lib.types.listOf lib.types.path;
    default = [];
    description = "Native Codex plugin directories supplying OpenCode skills, MCP servers and hooks";
  };

  config = {
    home.file = lib.mkIf localStateEnabled (lib.mapAttrs' (source: target:
      lib.nameValuePair (lib.removePrefix "${config.home.homeDirectory}/" source) {
        source = config.lib.file.mkOutOfStoreSymlink target;
      })
    localPaths);
    home.activation.aiToolsLocalState = lib.mkIf localStateEnabled (lib.hm.dag.entryBetween ["linkGeneration"] ["writeBoundary"] ''
      run ${initLocalState}
    '');
    programs.mcp.servers = codexPlugins.mcpServers;
    programs.opencode = {
      enable = true;
      enableMcpIntegration = true;
      skills = codexPlugins.skills;
      package = wrappedPackage;
      settings = {
        # Saved credentials and inherited API keys can activate other providers.
        # OpenCode applies the last matching rule.
        policies =
          [
            (providerPolicy "deny" "*")
            (providerPolicy "allow" provider)
          ]
          ++ lib.optional cursorEnabled (providerPolicy "allow" "cursor");
        # An unset default can select a built-in provider such as OpenCode Go.
        model = "${provider}/${config.my.models.coordinator}";
        plugins =
          lib.optional (provider == "litellm") {
            package = "${opencodeLiteLLMSource}/opencode/litellm";
            options = import ./ai-proxy.nix config.home.homeDirectory;
          }
          ++ lib.optional (codexPlugins.hooks != []) {
            package = "${codexHooks}";
            options = {
              plugins = codexPlugins.hooks;
              shell = pkgs.runtimeShell;
              path = lib.makeBinPath [pkgs.python3 pkgs.tmux];
            };
          }
          ++ lib.optional cursorEnabled "${cursorPlugin.name}@${cursorPlugin.version}";
        formatter.alejandra = {
          command = ["${pkgs.alejandra}/bin/alejandra" "$FILE"];
          extensions = ["nix"];
        };
      };
      commands.rethink = ''
        ---
        description: Make sure that the agent rethinks its architectural decisions
        ---
        Please carefully consider the following questions, then provide a thorough
        response for each of them to the user.

        - Is it the right way to solve this issue?
        - Will it be the most maintainable option?
        - Is this actually a bug in a different system that we should be fixing?
        - Is this the right interface to use?
        - What is the simplest interface that will cover all my current needs?
        - In how many situations will this method be used?
        - Is this API easy to use for my current needs?
        - Does any information get used in multiple places?
        - Will users be able to determine a better value than can be determined
          here? (for configuration)
        - Is there any code that needs to be written more than once?
        - Can you hide any special cases?
      '';
    };
  };
}
