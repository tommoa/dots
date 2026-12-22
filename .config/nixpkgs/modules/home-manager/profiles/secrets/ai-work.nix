{
  config,
  pkgs,
  lib,
  ...
}: let
  proxy = import ../development/ai-tools/ai-proxy.nix config.home.homeDirectory;
  cacheEnvironment = lib.optionalString (config.my.aiTools.localStateRoot != null) ''
    export AIKEYS_CACHE_DIR=${lib.escapeShellArg "${config.my.aiTools.localStateRoot}/.cache/aikeys-tmux-status"}
  '';

  aiKey = pkgs.writeShellApplication {
    name = "ai-key";
    runtimeInputs = with pkgs; [
      coreutils
      curl
      jq
    ];
    text = cacheEnvironment + builtins.readFile ./ai-key.sh;
  };

  aiKeyBoostStatus = pkgs.writeShellApplication {
    name = "ai-key-boost-tmux";
    runtimeInputs = with pkgs; [
      coreutils
      curl
      jq
    ];
    text = cacheEnvironment + builtins.readFile ./ai-key-boost-tmux.sh;
  };

  aiKeyTmuxSegment = pkgs.writeShellApplication {
    name = "ai-key-tmux";
    runtimeInputs = [
      aiKey
      aiKeyBoostStatus
    ];
    text = ''
      ai_spend="$(ai-key 2>/dev/null || true)"
      if [ -n "$ai_spend" ]; then
        boost="$(ai-key-boost-tmux 2>/dev/null || true)"
        printf '#[fg=yellow] %s%s #[fg=white,nobold,noitalics,nounderscore]|' "$ai_spend" "''${boost:+ $boost}"
      fi
    '';
  };
in {
  # Work-specific AI keys and provider configuration
  # Only imported by profiles that can reach corp infrastructure
  age.secrets = {
    litellm-key = {
      file = "${config.my.secretsPath}/ai/litellm.age";
      path = proxy.keyFile;
      symlink = false;
    };
    ai-proxy-api-key = {
      file = "${config.my.secretsPath}/ai/litellm.age";
      path = "${config.home.homeDirectory}/.ai-proxy-api-key";
      symlink = false;
    };
  };

  home.packages = [
    aiKey
  ];

  home.file = {
    ".codex/codex-api-key-helper" = lib.mkIf config.programs.codex.enable {
      source = config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/.local/bin/ai_tool_wrapper.py";
    };

    ".tmux-work.conf".text = ''
      set -g @work_ai_spend_segment "#(${aiKeyTmuxSegment}/bin/ai-key-tmux)"
    '';
  };

  # Share the corporate AI proxy key with CLI tools.
  programs.zsh.initContent = ''
    [ -f ${lib.escapeShellArg proxy.keyFile} ] && export ${proxy.apiKeyEnv}="$(cat ${lib.escapeShellArg proxy.keyFile})"
  '';

  my.aiTools = {
    profile = "work";
    provider = lib.mkDefault "litellm";
  };

  programs.codex.settings = lib.mkIf config.programs.codex.enable {
    # The work AI proxy is a LiteLLM deployment.
    model_provider = lib.mkIf (config.my.aiTools.provider == "litellm") "ai_proxy";
    model_providers.ai_proxy = {
      name = "Arista AI Proxy";
      base_url = "${proxy.baseUrl}/";
      auth = {
        command = "${config.home.homeDirectory}/.codex/codex-api-key-helper";
        timeout_ms = 5000;
        refresh_interval_ms = 300000;
      };
      wire_api = "responses";
      supports_websockets = false;
    };
  };
}
