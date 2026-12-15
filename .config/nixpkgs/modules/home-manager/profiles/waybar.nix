{
  isLaptop,
  lib,
  pkgs,
  powerProfilesEnabled,
  ...
}: let
  statusPalette = import ../../../themes/one-dark.nix;
  palette = import ../../../themes/palenight.nix;
  waybarWithIdleInhibitorSignal = pkgs.waybar.overrideAttrs (oldAttrs: {
    patches = (oldAttrs.patches or []) ++ [./waybar/idle-inhibitor-signal.patch];
  });
in {
  programs.waybar = {
    enable = true;
    package = waybarWithIdleInhibitorSignal;
    settings.mainBar = import ./waybar/settings.nix {
      inherit isLaptop lib pkgs powerProfilesEnabled;
    };
    style =
      builtins.replaceStrings
      ["@background@" "@muted@" "@red@" "@yellow@" "@white@"]
      [palette.background palette.muted statusPalette.red statusPalette.yellow palette.white]
      (builtins.readFile ./waybar/style.css);
    systemd = {
      enable = true;
      targets = ["wayland-session@hyprland.desktop.target"];
    };
  };
}
