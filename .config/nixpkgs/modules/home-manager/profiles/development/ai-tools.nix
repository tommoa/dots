{
  config,
  lib,
  pkgs,
  ...
}: let
  root = config.my.aiTools.localStateRoot;
  home = config.home.homeDirectory;
in {
  imports = [./ai-tools/skills.nix];

  options.my.models = lib.mkOption {
    readOnly = true;
    type = lib.types.attrs;
    default = import ./ai-tools/models.nix config.my.aiTools.provider;
    description = "Model IDs for the routes exposed by the primary provider";
  };

  options.my.aiTools = {
    localStateRoot = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Host-local volume for AI runtime state on servers with NFS homes";
    };
    profile = lib.mkOption {
      type = lib.types.enum ["personal" "work"];
      default = "personal";
      description = "Whether this host has access to corporate AI services";
    };
    provider = lib.mkOption {
      type = lib.types.enum ["litellm" "cli_proxy_api"];
      description = "Primary provider supplied by the work or CLIProxyAPI profile";
    };
  };

  config = {
    programs.mcp.enable = true;
    assertions = lib.optional (root != null) {
      assertion = pkgs.stdenv.hostPlatform.isLinux && lib.hasPrefix "/" root && !lib.hasPrefix "${home}/" root && root != home;
      message = "my.aiTools.localStateRoot must be an absolute Linux path outside the shared home directory.";
    };
  };
}
