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

  home-manager.users.toma = {
    config,
    pkgs,
    ...
  }: let
    inherit (config.my.models) personal work;
    checkout = "docs/mm";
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
      "development/ai-tools/t3code-desktop"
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

    # Only the main checkout gets corporate defaults. Both clients still use
    # the same local CLIProxyAPI provider as the personal configuration.
    programs.git.ignores = [".codex/config.toml" ".opencode/opencode.jsonc"];
    programs.codex.settings.projects."${config.home.homeDirectory}/${checkout}".trust_level = "trusted";
    home.file."${checkout}/.codex/config.toml".source = (pkgs.formats.toml {}).generate "mm-codex.toml" {
      model = work.coordinator;
      review_model = work.coordinator;
      agents.default_subagent_model = work.subagent;
    };
    home.file."${checkout}/.opencode/opencode.jsonc".text = builtins.toJSON {
      model = "${config.my.aiTools.provider}/${work.coordinator}";
    };

    programs.t3code.userSettings =
      selectionsFor personal.subagent
      // {
        projectSettingsOverrides.${mmProjectId} =
          selectionsFor work.subagent
          // {
            defaultModelSelection = {
              instanceId = "codex";
              model = work.coordinator;
            };
          };
      };
  };
}
