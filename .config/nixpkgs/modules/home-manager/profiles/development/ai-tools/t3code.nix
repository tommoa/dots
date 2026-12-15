{
  config,
  lib,
  pkgs,
  ...
}: let
  palette = import ../../../../../themes/one-dark.nix;
  hex = color: "#${color}";
  defaultModel = config.my.codex.defaultModel;
  reasoningEffort = config.programs.codex.settings.model_reasoning_effort;
  localStateEnabled = config.my.aiTools.localStateRoot != null;
  localHome = "${config.my.aiTools.localStateRoot}/.t3";
  settingsScript =
    pkgs.runCommand "t3code-settings.py" {
      nativeBuildInputs = [pkgs.python3];
    } ''
      cp ${./t3code-settings.py} "$out"
      T3CODE_SETTINGS="$out" python3 ${../../../../../tests/test_t3code_settings.py} -v
    '';
  localBootstrap = pkgs.writeShellApplication {
    name = "t3code-local-bootstrap";
    runtimeInputs = [pkgs.python3];
    # The shared pointer avoids a closure cycle: managed settings name the
    # wrapped provider executables, which depend on this bootstrap.
    text = ''
      exec python3 ${settingsScript} --bootstrap \
        ${lib.escapeShellArg "${localHome}/userdata"} \
        ${lib.escapeShellArg "${config.xdg.configHome}/t3code/managed-settings.json"}
    '';
  };
  t3code = pkgs.t3code.override {
    # Both launchers use Home Manager's provider binaries and their wrappers.
    providerPackages = [config.home.profileDirectory];
  };
  cliPackage = pkgs.symlinkJoin {
    name = "t3code-cli-${t3code.version}";
    inherit (t3code) meta version;
    # Building the upstream wrapper requires both outputs, even for its CLI.
    paths = [t3code.unwrapped];
    passthru = {inherit (t3code) desktop;};
    nativeBuildInputs = [pkgs.makeWrapper];
    postBuild = ''
      wrapProgram "$out/bin/t3" \
        --prefix PATH : ${lib.escapeShellArg (lib.makeBinPath t3code.providerPackages)} \
        --set-default T3CODE_TELEMETRY_ENABLED false \
        ${lib.optionalString localStateEnabled ''
        --set T3CODE_HOME ${lib.escapeShellArg localHome} \
        --run ${lib.escapeShellArg "${localBootstrap}/bin/t3code-local-bootstrap"}
      ''}
    '';
  };
  defaultModelSelection = {
    instanceId = "codex";
    model = defaultModel;
  };

  t3Home =
    if localStateEnabled
    then localHome
    else "${config.home.homeDirectory}/.t3";
  serviceLogDir = "${t3Home}/userdata/logs";
  # Services don't inherit login shell startup, so expose the same tool
  # directories a login shell would for provider CLIs and their helpers.
  servicePath = lib.concatStringsSep ":" (
    lib.optional pkgs.stdenv.isLinux "/run/wrappers/bin"
    ++ [
      "${config.home.homeDirectory}/.local/bin"
      "${config.home.homeDirectory}/bin"
      "${config.home.profileDirectory}/bin"
      "/run/current-system/sw/bin"
      "/nix/var/nix/profiles/default/bin"
      "/usr/local/bin"
      "/usr/bin"
      "/bin"
      "/usr/sbin"
      "/sbin"
    ]
    ++ lib.optional pkgs.stdenv.isDarwin "/opt/homebrew/bin"
  );
  serviceExe = lib.getExe' config.programs.t3code.package "t3";
  serviceEnvironment = {
    PATH = servicePath;
    T3CODE_HOME = t3Home;
    T3CODE_TELEMETRY_ENABLED = "false";
    T3CODE_TRACE_MAX_FILES = "3";
  };

  # Corporate proxy IDs are absent from Codex's built-in catalog, and T3
  # silently substitutes its default for an unlisted model. Register every
  # corporate model selected by a global or project setting.
  corporateCodexModels = let
    settings = config.programs.t3code.userSettings;

    scopes = [settings] ++ builtins.attrValues (settings.projectSettingsOverrides or {});

    selections = lib.concatMap (role: lib.catAttrs role scopes) [
      "defaultModelSelection"
      "textGenerationModelSelection"
      "sourceControlWriterModelSelection"
      "reviewGuideModelSelection"
      "speechPostProcessingModelSelection"
    ];

    isCorporateCodex = selection:
      (selection.instanceId or null) == "codex" && lib.hasPrefix "ai-proxy/" selection.model;

    corporateSelections = lib.filter isCorporateCodex selections;
  in
    lib.unique (lib.catAttrs "model" corporateSelections);

  reasoningEffortDescriptor = {
    id = "reasoningEffort";
    label = "Reasoning";
    type = "select";

    options = map (effort: {
      id = effort;
      label = effort;
      isDefault = effort == reasoningEffort;
    }) (lib.unique ["low" "medium" "high" "xhigh" reasoningEffort]);
  };

  # Home Manager replaces arrays. Merge these by identity before its settings
  # activation so unrelated model options and custom models are retained.
  modelSettingsValue =
    {
      # The Nix-managed service owns the T3 home, so the desktop must not start
      # a competing server. Pair the desktop with the service once outside Nix.
      desktopSettings.localEnvironmentEnabled = false;
      defaultModelSelection =
        defaultModelSelection
        // {
          options = [
            {
              id = "reasoningEffort";
              value = reasoningEffort;
            }
          ];
        };
    }
    // lib.optionalAttrs (corporateCodexModels != []) {
      customModels =
        map (slug: {
          inherit slug;
          capabilities.optionDescriptors = [reasoningEffortDescriptor];
        })
        corporateCodexModels;
    };
  modelSettings = pkgs.writeText "t3code-model-settings.json" (builtins.toJSON modelSettingsValue);
  themeDefinition = {
    name = "One Dark";
    appearance = "dark";
    canvas = hex palette.background;
    accent = hex palette.blue;
    colors = {
      text = hex palette.foreground;
      codeBackground = hex palette.background;
      codeForeground = hex palette.foreground;
      sidebar = "#21252b";
      sidebarForeground = hex palette.foreground;
      sidebarMutedForeground = "#7f848e";
      sidebarControlSurface = hex palette.background;
      sidebarRowHover = hex palette.background;
      sidebarRowActive = "#2c313c";
      sidebarRowSelected = "#3e4451";
      sidebarBorder = "#181a1f";
      terminalBackground = hex palette.background;
      terminalForeground = hex palette.foreground;
      terminalCursor = hex palette.blue;
      terminalSelection = "#3e4451";
      accentForeground = hex palette.background;
      error = hex palette.red;
      errorForeground = hex palette.red;
      warning = hex palette.yellow;
      warningForeground = hex palette.yellow;
    };
  };
  theme = pkgs.writeText "t3code-one-dark.json" (builtins.toJSON themeDefinition);
  managedSettings = pkgs.writeText "t3code-managed-settings.json" (builtins.toJSON {
    inherit (config.programs.t3code) userSettings clientSettings;
    modelSettings = modelSettingsValue;
    theme = themeDefinition;
  });
in {
  config = {
    my.aiTools.localStatePaths = lib.mkIf (localStateEnabled && config.programs.t3code.enable) {
      "${config.home.homeDirectory}/.t3" = localHome;
    };
    # Also opt out on hosts managed only by Home Manager.
    home.sessionVariables.T3CODE_TELEMETRY_ENABLED = "false";
    systemd.user.sessionVariables.T3CODE_TELEMETRY_ENABLED = lib.mkIf pkgs.stdenv.isLinux "false";
    home.sessionVariables.T3CODE_HOME = lib.mkIf (localStateEnabled && config.programs.t3code.enable) localHome;
    home.packages = lib.optional (localStateEnabled && config.programs.t3code.enable) localBootstrap;
    programs.t3code = {
      enable = lib.mkDefault true;
      package = cliPackage;
      mutableUserSettings = true;
      mutableClientSettings = true;
      userSettings = {
        inherit defaultModelSelection;
        defaultTheme = "one-dark";
        # Reapply palette changes once per client, without resetting on every rebuild.
        defaultThemeSetAt = builtins.hashString "sha256" (builtins.toJSON themeDefinition);
        providerInstances = {
          codex = {
            driver = "codex";
            enabled = config.programs.codex.enable;
            config.binaryPath = lib.getExe config.programs.codex.package;
          };
          opencode = {
            driver = "opencode";
            enabled = config.programs.opencode.enable;
            config.binaryPath = lib.getExe config.programs.opencode.package;
          };
          cursor = {
            driver = "cursor";
            enabled = config.my.cursor.enable;
          };
        };
      };
      clientSettings = {
        fontFamilySans = "monospace";
        fontFamilyCode = "monospace";
        fontFamilyComposer = "monospace";
        fontFamilyTerminal = "monospace";
        fontSizeInterface = 16;
        fontSizePrompt = 14;
        fontSizeCode = 13;
        fontSizeTerminal = 12;
        fontSmoothing = true;
        notificationMode = "off";
        inAppNotificationsEnabled = false;
        panelAnimationDurationMs = 0;
      };
    };

    # Merge desktop preferences, normalize legacy client settings, and merge model
    # arrays before Home Manager merges ordinary preferences. Close the desktop
    # first to avoid its cached settings overwriting activation's changes.
    home.activation.t3codeSettingsCompatibility = lib.mkIf (config.programs.t3code.enable && !localStateEnabled) (lib.hm.dag.entryBetween ["t3codeSettingsActivation" "t3codeClientSettingsActivation"] ["linkGeneration"] ''
      run ${lib.getExe pkgs.python3} ${settingsScript} "$HOME/.t3/userdata" ${modelSettings}
    '');

    # Home Manager's upstream module always merges into ~/.t3 on activation.
    # For shared homes, publish an immutable baseline instead and let each
    # container apply it once, preserving runtime edits between generations.
    xdg.configFile."t3code/managed-settings.json" = lib.mkIf (config.programs.t3code.enable && localStateEnabled) {
      source = managedSettings;
    };
    home.activation.t3codeLocalSettings = lib.mkIf (localStateEnabled && config.programs.t3code.enable) (lib.hm.dag.entryAfter ["linkGeneration"] ''
      run ${localBootstrap}/bin/t3code-local-bootstrap
    '');
    home.activation.t3codeSettingsActivation = lib.mkIf localStateEnabled (lib.mkForce (lib.hm.dag.entryAfter [] ""));
    home.activation.t3codeClientSettingsActivation = lib.mkIf localStateEnabled (lib.mkForce (lib.hm.dag.entryAfter [] ""));

    # T3 rejects symlinked themes. Publish a regular file atomically instead.
    home.activation.t3codeTheme = lib.mkIf (config.programs.t3code.enable && !localStateEnabled) (lib.hm.dag.entryAfter ["writeBoundary"] ''
      theme_dir="$HOME/.t3/userdata/themes"
      run mkdir -p "$theme_dir"
      run install -m 644 ${theme} "$theme_dir/.one-dark.json.tmp"
      run mv -f "$theme_dir/.one-dark.json.tmp" "$theme_dir/one-dark.json"
    '');

    # Run the server from the Nix store so it tracks the installed package.
    # T3's own service runs a copy under ~/.t3/runtime that only `t3 update`
    # replaces, and it would compete for the T3 home and port.
    launchd.agents.t3code-server = lib.mkIf (pkgs.stdenv.isDarwin && config.programs.t3code.enable) {
      enable = true;
      config = {
        ProgramArguments = [serviceExe "serve"];
        EnvironmentVariables = serviceEnvironment;
        WorkingDirectory = config.home.homeDirectory;
        RunAtLoad = true;
        KeepAlive = true;
        # The server exits while another server owns the T3 home; retry until it is released.
        ThrottleInterval = 10;
        ExitTimeOut = 90;
        ProcessType = "Interactive";
        StandardOutPath = "${serviceLogDir}/server-service.log";
        StandardErrorPath = "${serviceLogDir}/server-service.log";
      };
    };

    systemd.user.services.t3code-server = lib.mkIf (pkgs.stdenv.isLinux && config.programs.t3code.enable) {
      Unit.Description = "T3 Code server";
      Service = {
        ExecStart = "${serviceExe} serve";
        Environment = lib.mapAttrsToList (name: value: "${name}=${value}") serviceEnvironment;
        WorkingDirectory = "%h";
        Restart = "on-failure";
        # The server exits while another server owns the T3 home; retry until it is released.
        RestartSec = "10s";
        TimeoutStopSec = "90s";
      };
      Install.WantedBy = ["default.target"];
    };

    home.activation.t3codePrepareLogDirectory = lib.mkIf (pkgs.stdenv.isDarwin && config.programs.t3code.enable) (lib.hm.dag.entryBetween ["setupLaunchAgents"] ["writeBoundary"] ''
      run mkdir -p ${lib.escapeShellArg serviceLogDir}
    '');

    home.activation.t3codeRetireSelfInstalledService = lib.mkIf (pkgs.stdenv.isLinux && config.programs.t3code.enable) (lib.hm.dag.entryBetween ["reloadSystemd"] ["linkGeneration"] ''
      legacy=${lib.escapeShellArg "${config.xdg.configHome}/systemd/user/t3code.service"}
      if [ -f "$legacy" ] && [ ! -L "$legacy" ]; then
        run ${pkgs.systemd}/bin/systemctl --user disable --now t3code.service || true
        run rm -f "$legacy"
      fi
    '');
  };
}
