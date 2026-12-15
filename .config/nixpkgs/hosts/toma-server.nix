# Home Manager settings shared by the toma-* work servers.
{...}: {
  # The full development profile would shadow the work C/C++ tools.
  imports = map (profile: ../modules/home-manager/profiles/${profile}.nix) [
    "base"
    "development/ai-tools/codex"
    "development/ai-tools/opencode"
    "development/javascript"
    "development/lua"
    "development/nix"
    "development/python"
    # Work AI keys only, never deploy keys.
    "secrets/ai-work"
    "ssh"
  ];

  home.username = "toma";
  home.homeDirectory = "/home/toma";

  # Use the project's Python tooling instead of OpenCode's formatter defaults.
  programs.opencode.settings.formatter = {
    ruff.disabled = true;
    uv.disabled = true;
  };

  # Homes are NFS-shared, so AI tool state lives on each server's local /user volume.
  my.aiTools.localStateRoot = "/user";
}
