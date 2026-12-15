# Home Manager settings shared by the toma-* work servers.
{
  config,
  pkgs,
  ...
}: {
  # The full development profile adds C/C++ tools that would shadow work tools.
  imports = map (profile: ../modules/home-manager/profiles/${profile}.nix) [
    "base"
    "development/ai-tools"
    "development/javascript"
    "development/lua"
    "development/nix"
    "development/python"
    # Work AI keys only, never deploy keys.
    "secrets/ai-work"
    "ssh"
  ];

  my.opencode = {
    enable = true;
    enableCursor = true;
    package = pkgs.opencode2;
    disablePythonFormatters = true;
  };

  # Homes are NFS-shared, so AI tool state lives on each server's local /user
  # volume. Pi has no local-state support yet.
  my.aiTools.localStateRoot = "/user";
  my.pi.enable = false;

  # Without CLIProxyAPI here, text generation uses a low-effort native Codex agent.
  programs.t3code.userSettings.textGenerationModelSelection = {
    instanceId = "codex";
    model = config.my.codex.subagentModel;
    options = [
      {
        id = "reasoningEffort";
        value = "low";
      }
    ];
  };
}
