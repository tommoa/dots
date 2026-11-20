{
  config,
  lib,
  pkgs,
  ...
}: let
  # Preserve configured limits and expose client metadata through an opt-in catalog.
  proxyPackage = pkgs.llm-agents.cli-proxy-api.overrideAttrs (old: {
    patches =
      (old.patches or [])
      ++ [
        ./cli-proxy-api/patches/codex-input-modalities.patch
        ./cli-proxy-api/patches/model-capabilities.patch
      ];
  });
  proxyBinary = "${proxyPackage}/bin/cli-proxy-api";
  opencodeProxySource = pkgs.runCommandLocal "opencode-cli-proxy-api" {} ''
    mkdir -p "$out/opencode/cli-proxy-api" "$out/ai-providers"
    cp ${./opencode/cli-proxy-api/index.ts} "$out/opencode/cli-proxy-api/index.ts"
    cp ${./opencode/models.ts} "$out/opencode/models.ts"
    cp ${./ai-providers/routing.ts} "$out/ai-providers/routing.ts"
  '';
  proxyHome = "${config.home.homeDirectory}/.cli-proxy-api";
  proxyRuntimeBase = "${proxyHome}/base.json";
  proxyRuntimeConfig = "${proxyHome}/config.json";
  aiProxyRefreshInterval = 180;
  proxyConfigBase = (pkgs.formats.json {}).generate "cli-proxy-api-config.json" {
    # Keep the proxy local: the OAuth tokens are subscription credentials and
    # the unauthenticated downstream API is intentionally not exposed to the
    # network. Client authentication would not isolate applications running as
    # the same user, but would duplicate a secret into their environments.
    host = "127.0.0.1";
    port = config.my.cliProxyApi.port;
    auth-dir = proxyHome;
    debug = false;
    logging-to-file = true;
    logs-max-total-size-mb = 100;
    remote-management = {
      allow-remote = false;
      # The service environment supplies the public management key "local".
      # Keeping it out of this field avoids CLIProxyAPI rewriting the read-only
      # Nix-store config with a bcrypt hash at startup.
      secret-key = "";
    };
    routing = {
      strategy = "fill-first";
      session-affinity = false;
    };
    request-retry = 0;
    max-retry-credentials = 0;
    ws-auth = true;
  };
  aiProxyOptions =
    (pkgs.formats.json {}).generate "cli-proxy-api-ai-proxy-options.json"
    {
      inherit
        (config.my.aiProxy)
        apiKeyEnv
        baseUrl
        headers
        keyFile
        ;
      routeOverrides = {
        inherit (config.my.aiProxy.routeOverrides) chat responses;
      };
    };
  proxyConfigGeneratorSource = pkgs.runCommandLocal "cli-proxy-api-config-generator" {} ''
    mkdir -p "$out/cli-proxy-api" "$out/ai-providers"
    cp ${./cli-proxy-api/config.ts} "$out/cli-proxy-api/config.ts"
    cp ${./ai-providers/routing.ts} "$out/ai-providers/routing.ts"
  '';
  proxyConfigRefresh = pkgs.writeShellApplication {
    name = "cli-proxy-api-refresh";
    runtimeInputs = [
      pkgs.bun
      pkgs.flock
    ];
    text = ''
      exec flock "${proxyRuntimeConfig}.lock" \
        bun run ${proxyConfigGeneratorSource}/cli-proxy-api/config.ts \
          "${proxyRuntimeBase}" ${aiProxyOptions} "${proxyRuntimeConfig}"
    '';
  };
  proxyConfig =
    if config.my.aiProxy.enable
    then proxyRuntimeConfig
    else proxyConfigBase;
  applyAccountPriorities = pkgs.writeShellApplication {
    name = "cli-proxy-api-apply-priorities";
    runtimeInputs = [pkgs.coreutils pkgs.curl pkgs.jq];
    text =
      ''
        default_auth_dir=${lib.escapeShellArg proxyHome}
        priorities=${lib.escapeShellArg (builtins.toJSON config.my.cliProxyApi.accountPriorities)}
        management_url=${lib.escapeShellArg "http://127.0.0.1:${toString config.my.cliProxyApi.port}/v0/management"}
      ''
      + builtins.readFile ./cli-proxy-api/apply-priorities.sh;
  };
  codexLogin = pkgs.writeShellApplication {
    name = "cli-proxy-api-codex-login";
    text = ''
      ${proxyBinary} -config "${proxyConfigBase}" -codex-login "$@"
      exec ${applyAccountPriorities}/bin/cli-proxy-api-apply-priorities
    '';
  };
in {
  options.my.cliProxyApi = {
    port = lib.mkOption {
      type = lib.types.port;
      default = 8317;
      description = "Local port for CLIProxyAPI";
    };
    accountPriorities = lib.mkOption {
      type = lib.types.attrsOf lib.types.int;
      default = {};
      description = "Codex OAuth account priorities by email. Higher values are preferred; unknown accounts are left unchanged.";
    };
  };

  config = {
    # The direct provider remains available on work hosts without CLIProxyAPI.
    my.opencode.provider = "cli-proxy-api";
    my.pi.provider = "cli-proxy-api";
    # Request routing and pooled usage reporting are separate T3 integrations.
    programs.t3code.userSettings.usageLimitSources.cli-proxy-api = {
      kind = "cliproxy";
      label = "Local CLIProxyAPI";
      url = "http://127.0.0.1:${toString config.my.cliProxyApi.port}";
      managementKey = "local";
      enabled = true;
    };
    # T3 surfaces a selected generator's API errors, but silently falls back
    # to the default agent if the generator is disabled or removed.
    programs.t3code.userSettings.textGenerators.cli-proxy-titles = {
      kind = "openaiCompatible";
      label = "Local CLIProxyAPI";
      baseUrl = "http://127.0.0.1:${toString config.my.cliProxyApi.port}/v1";
      enabled = true;
    };
    # The same local provider serves subscription and corporate models;
    # work defaults must select the corporate upstream explicitly.
    my.codex = lib.mkIf (config.my.modelSelection.profile == "work" && config.my.aiProxy.enable) {
      defaultModel = lib.mkDefault "ai-proxy/${config.my.modelSelection.defaults.work.coordinatorModel}";
      reviewModel = lib.mkDefault "ai-proxy/${config.my.modelSelection.defaults.work.coordinatorModel}";
      subagentModel = lib.mkDefault "ai-proxy/${config.my.modelSelection.defaults.work.subagentModel}";
    };
    home.packages =
      [
        proxyPackage
        applyAccountPriorities
        codexLogin
      ]
      ++ lib.optional config.my.aiProxy.enable proxyConfigRefresh;

    home.activation.cliProxyApiDirectories = lib.hm.dag.entryAfter ["writeBoundary"] ''
      run mkdir -p "${proxyHome}/logs"
      run chmod 700 "${proxyHome}" "${proxyHome}/logs"
    '';

    home.activation.cliProxyApiAccountPriorities = lib.hm.dag.entryAfter ["cliProxyApiDirectories"] ''
      run ${applyAccountPriorities}/bin/cli-proxy-api-apply-priorities
    '';

    # Preserve the last successful discovery across generations. The runtime
    # config is a cache of a network call, so clobbering it on every switch
    # would leave Codex with an empty ai-proxy provider for up to one refresh
    # interval. Only invalidate the cache when the declarative base itself
    # changed; the refresh service (RunAtLoad + StartInterval / OnBootSec)
    # then repopulates config.json from the new base.
    home.activation.cliProxyApiRuntimeConfig = lib.mkIf config.my.aiProxy.enable (
      lib.hm.dag.entryAfter ["cliProxyApiDirectories"] ''
        run ${pkgs.flock}/bin/flock "${proxyRuntimeConfig}.lock" sh -c '
          umask 077
          # Overwrite config.json only when the declarative base changed or
          # the cache is missing. Otherwise leave the previously-discovered
          # model list intact until the next successful refresh.
          if ! ${pkgs.diffutils}/bin/cmp -s ${proxyConfigBase} "${proxyRuntimeBase}" \
              || [ ! -s "${proxyRuntimeConfig}" ]; then
            ${pkgs.coreutils}/bin/cp ${proxyConfigBase} "${proxyRuntimeConfig}"
            ${pkgs.coreutils}/bin/chmod 600 "${proxyRuntimeConfig}"
          fi
          # base.json is the generator input; keep it in lock-step with the
          # active declarative config so the next refresh starts from truth.
          ${pkgs.coreutils}/bin/cp ${proxyConfigBase} "${proxyRuntimeBase}"
          ${pkgs.coreutils}/bin/chmod 600 "${proxyRuntimeBase}"
        '
      ''
    );

    # Agenix does not remove old direct-path secrets when their declarations
    # disappear, so clean up the credentials used by the previous configuration.
    home.activation.cliProxyApiRemoveLegacySecrets = lib.hm.dag.entryAfter ["writeBoundary"] ''
      run ${pkgs.coreutils}/bin/rm -f \
        "${config.home.homeDirectory}/.config/ai-keys/cli-proxy-api-key" \
        "${config.home.homeDirectory}/.config/ai-keys/cli-proxy-management-password"
    '';

    programs.codex.settings = {
      model_provider = "cli_proxy_api";
      model_providers.cli_proxy_api = {
        name = "CLIProxyAPI (subscriptions + ai-proxy)";
        base_url = "http://127.0.0.1:${toString config.my.cliProxyApi.port}/v1";
        # Keep ChatGPT authentication active for account identity and Remote.
        # The loopback-only proxy uses its own upstream OAuth credentials.
        requires_openai_auth = true;
        wire_api = "responses";
        supports_websockets = true;
      };
    };

    programs.opencode.settings.plugins = lib.mkIf (config.my.opencode.provider == "cli-proxy-api") [
      {
        package = "${opencodeProxySource}/opencode/cli-proxy-api";
        options = {
          baseUrl = "http://127.0.0.1:${toString config.my.cliProxyApi.port}/v1";
        };
      }
    ];
    programs.opencode.settings.providers.cli_proxy_api = lib.mkIf (config.my.opencode.provider == "cli-proxy-api") {
      package = "@opencode/ai/providers/openai/responses";
      name =
        if config.my.aiProxy.enable
        then "CLIProxyAPI (subscriptions + ai-proxy)"
        else "CLIProxyAPI (Codex subscriptions)";
      settings = {
        baseURL = "http://127.0.0.1:${toString config.my.cliProxyApi.port}/v1";
        # The SDK requires a value even though the loopback proxy does not
        # authenticate local clients.
        apiKey = "local";
      };
    };

    launchd.agents.cli-proxy-api = lib.mkIf pkgs.stdenv.isDarwin {
      enable = true;
      config = {
        ProgramArguments = [proxyBinary "-config" proxyConfig];
        EnvironmentVariables = {
          MANAGEMENT_PASSWORD = "local";
          MANAGEMENT_STATIC_PATH = "${proxyHome}/static";
        };
        WorkingDirectory = proxyHome;
        RunAtLoad = true;
        KeepAlive = true;
        ThrottleInterval = 5;
        StandardOutPath = "${proxyHome}/logs/stdout.log";
        StandardErrorPath = "${proxyHome}/logs/stderr.log";
      };
    };

    launchd.agents.cli-proxy-api-refresh = lib.mkIf (pkgs.stdenv.isDarwin && config.my.aiProxy.enable) {
      enable = true;
      config = {
        ProgramArguments = ["${proxyConfigRefresh}/bin/cli-proxy-api-refresh"];
        WorkingDirectory = proxyHome;
        RunAtLoad = true;
        StartInterval = aiProxyRefreshInterval;
        StandardOutPath = "${proxyHome}/logs/refresh-stdout.log";
        StandardErrorPath = "${proxyHome}/logs/refresh-stderr.log";
      };
    };

    systemd.user.services.cli-proxy-api = lib.mkIf pkgs.stdenv.isLinux {
      Unit = {
        Description = "CLIProxyAPI local subscription proxy";
        After = ["network-online.target"];
      };
      Service = {
        Environment = [
          "MANAGEMENT_PASSWORD=local"
          "MANAGEMENT_STATIC_PATH=${proxyHome}/static"
        ];
        ExecStart = "${proxyBinary} -config ${proxyConfig}";
        Restart = "on-failure";
        RestartSec = 5;
        WorkingDirectory = proxyHome;
      };
      Install.WantedBy = ["default.target"];
    };

    systemd.user.services.cli-proxy-api-refresh = lib.mkIf (pkgs.stdenv.isLinux && config.my.aiProxy.enable) {
      Unit.Description = "Refresh CLIProxyAPI ai-proxy models";
      Service = {
        Type = "oneshot";
        ExecStart = "${proxyConfigRefresh}/bin/cli-proxy-api-refresh";
        WorkingDirectory = proxyHome;
      };
    };

    systemd.user.timers.cli-proxy-api-refresh = lib.mkIf (pkgs.stdenv.isLinux && config.my.aiProxy.enable) {
      Unit.Description = "Periodically refresh CLIProxyAPI ai-proxy models";
      Timer = {
        OnBootSec = "0s";
        OnUnitActiveSec = "${toString aiProxyRefreshInterval}s";
        Persistent = true;
      };
      Install.WantedBy = ["timers.target"];
    };
  };
}
