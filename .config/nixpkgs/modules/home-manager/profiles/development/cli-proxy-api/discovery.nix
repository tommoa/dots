{
  lib,
  pkgs,
  proxyHome,
  baseConfig,
  runtimeConfig,
  aiProxy,
}: let
  # Activation and refresh share this lock so discovery never publishes models
  # against a different generation's base configuration.
  lock = "${runtimeConfig}.lock";
  runtimeBase = "${proxyHome}/base.json";
  options = (pkgs.formats.json {}).generate "cli-proxy-api-ai-proxy-options.json" {
    inherit (aiProxy) apiKeyEnv baseUrl headers keyFile routeOverrides;
  };
  generator = pkgs.runCommandLocal "cli-proxy-api-config-generator" {} ''
    mkdir -p "$out/cli-proxy-api" "$out/ai-providers"
    cp ${./config.ts} "$out/cli-proxy-api/config.ts"
    cp ${../ai-providers/routing.ts} "$out/ai-providers/routing.ts"
  '';
  refresh = pkgs.writeShellApplication {
    name = "cli-proxy-api-refresh";
    runtimeInputs = [pkgs.bun pkgs.flock];
    text = ''
      exec flock "${lock}" \
        bun run ${generator}/cli-proxy-api/config.ts \
          "${runtimeBase}" ${options} "${runtimeConfig}"
    '';
  };
in {
  home.packages = [refresh];

  # Keep discovered models available between activation and the next refresh.
  home.activation.cliProxyApiRuntimeConfig = lib.hm.dag.entryAfter ["cliProxyApiDirectories"] ''
    run ${pkgs.flock}/bin/flock "${lock}" sh -c '
      umask 077
      # Overwrite config.json only when the declarative base changed or
      # the cache is missing. Otherwise leave the previously-discovered
      # model list intact until the next successful refresh.
      if ! ${pkgs.diffutils}/bin/cmp -s ${baseConfig} "${runtimeBase}" \
          || [ ! -s "${runtimeConfig}" ]; then
        ${pkgs.coreutils}/bin/cp ${baseConfig} "${runtimeConfig}"
        ${pkgs.coreutils}/bin/chmod 600 "${runtimeConfig}"
      fi
      # base.json is the generator input; keep it in lock-step with the
      # active declarative config so the next refresh starts from truth.
      ${pkgs.coreutils}/bin/cp ${baseConfig} "${runtimeBase}"
      ${pkgs.coreutils}/bin/chmod 600 "${runtimeBase}"
    '
  '';

  launchd.agents.cli-proxy-api-refresh = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
    enable = true;
    config = {
      ProgramArguments = ["${refresh}/bin/cli-proxy-api-refresh"];
      WorkingDirectory = proxyHome;
      RunAtLoad = true;
      StartInterval = 180;
      StandardOutPath = "${proxyHome}/logs/refresh-stdout.log";
      StandardErrorPath = "${proxyHome}/logs/refresh-stderr.log";
    };
  };
}
