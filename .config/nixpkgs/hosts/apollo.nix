{pkgs, ...}: {
  nixpkgs.hostPlatform = "aarch64-darwin";

  imports = [
    ../modules/darwin/profiles/base.nix
    ../modules/darwin/profiles/desktop.nix
  ];

  system.primaryUser = "toma";
  users.users.toma = {
    description = "Tom Hill Almeida";
    home = "/Users/toma";
    shell = pkgs.zsh;
  };

  home-manager.users.toma = {config, ...}: let
    personalModel = config.my.models.personal.subagent;
    # This host's active profile is work, so its routed subagent is corporate.
    workModel = config.my.models.subagent;
    # T3 project ID for /Users/toma/docs/mm, obtained from its project list.
    # Re-check this binding if the project is re-added or T3 state is migrated.
    mmProjectId = "1db5574f-e379-4e68-8020-b56fbd2c30c3";
    # Lightweight text uses the API route; review guides need a coding agent
    # to inspect the checkout. Both roles follow the same model per project.
    selectionsFor = model: {
      textGenerationModelSelection = {
        instanceId = "cli-proxy-titles";
        inherit model;
      };
      reviewGuideModelSelection = {
        instanceId = "codex";
        inherit model;
      };
    };
  in {
    imports = map (profile: ../modules/home-manager/profiles/${profile}.nix) [
      "base"
      "desktop"
      "development"
      "development/cli-proxy-api"
      "development/ai-tools/codex"
      "development/ai-tools/opencode"
      "development/ai-tools/t3code"
      "mail"
      "obsidian"
      "secrets/ai"
      "secrets/ai-work"
      "secrets/arista-report"
      "secrets/deploy-keys"
      "secrets/git-signing"
      "ssh"
      "ssh/work"
      "work-browser"
    ];

    targets.darwin.copyApps.enable = false;
    targets.darwin.linkApps.enable = true;

    programs.t3code.userSettings =
      selectionsFor personalModel
      // {
        projectSettingsOverrides.${mmProjectId} = selectionsFor workModel;
      };
  };
}
