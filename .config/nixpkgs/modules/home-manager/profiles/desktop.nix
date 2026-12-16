{
  lib,
  pkgs,
  ...
}: let
  wallpaper = "/Users/toma/Pictures/image30.jpg";
in {
  imports = [./zen-browser.nix];

  home.activation.setWallpaper = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin (
    lib.hm.dag.entryAfter ["linkGeneration"] ''
      /usr/bin/osascript -e 'tell application "Finder" to set desktop picture to POSIX file "${wallpaper}"'
    ''
  );

  home.packages = with pkgs;
    lib.optional stdenv.hostPlatform.isLinux bitwarden-desktop
    ++ [obsidian discord];

  programs.ghostty = {
    enable = true;
    package = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin pkgs.ghostty-bin;
    settings = {
      theme = "One Half Dark";
      font-size = 15;
      font-family = "monospace";
      font-thicken = true;
      window-decoration = false;
      macos-option-as-alt = "left";
      confirm-close-surface = false;
    };
  };
}
