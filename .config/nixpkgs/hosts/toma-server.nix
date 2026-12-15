# Home Manager settings shared by the toma-* work servers.
{pkgs, ...}: {
  # The full development profile adds T3 Code and would shadow the work C/C++ tools.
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

  home.username = "toma";
  home.homeDirectory = "/home/toma";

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
  programs.t3code.enable = false;
}
