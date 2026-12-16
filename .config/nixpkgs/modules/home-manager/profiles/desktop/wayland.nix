{
  config,
  lib,
  osConfig,
  pkgs,
  ...
}: let
  palette = import ../../../../themes/palenight.nix;
  pop = {
    name = "Pop";
    package = pkgs.pop-icon-theme;
  };
  hyprlandTarget = "wayland-session@hyprland.desktop.target";
  timezoneWlsunset = pkgs.callPackage ../../../../packages/wlsunset-timezone {
    inherit (osConfig.time) timeZone;
  };
in {
  home.packages = with pkgs; [
    blueman
    brightnessctl
    grim
    pavucontrol
    playerctl
    wl-clipboard
    wlsunset
  ];

  programs.ghostty.settings.keybind = ["global:super+enter=new_window"];

  gtk = {
    enable = true;
    colorScheme = "dark";
    iconTheme = pop;
    cursorTheme = pop;
    theme = {
      name = "Pop-dark";
      package = pkgs.pop-gtk-theme;
    };
  };

  home.pointerCursor =
    pop
    // {
      enable = true;
      gtk.enable = true;
    };

  systemd.user.services.swaybg = {
    # UWSM's compositor-specific target keeps the wallpaper scoped to Hyprland.
    Unit = {
      Description = "Wayland wallpaper background";
      PartOf = [hyprlandTarget];
      After = [hyprlandTarget];
      # The selected image lives outside the flake and may be absent on a new host.
      ConditionPathExists = "%h/img/wallpapers/current";
    };
    Service = {
      ExecStart = "${pkgs.swaybg}/bin/swaybg -i %h/img/wallpapers/current -m fill";
      Restart = "on-failure";
    };
    Install.WantedBy = [hyprlandTarget];
  };

  services.swayidle = {
    enable = true;
    systemdTargets = [hyprlandTarget];
    timeouts = [
      {
        timeout = 300;
        command = "${pkgs.swaylock}/bin/swaylock -f";
      }
      {
        timeout = 600;
        command = "${pkgs.hyprland}/bin/hyprctl dispatch dpms off";
        resumeCommand = "${pkgs.hyprland}/bin/hyprctl dispatch dpms on";
      }
    ];
    events."before-sleep" = "${pkgs.swaylock}/bin/swaylock -f";
  };

  programs.swaylock = {
    enable = true;
    settings = {
      color = palette.background;
      ring-color = palette.muted;
      inside-color = palette.cyan;
      key-hl-color = palette.blue;
      inside-wrong-color = palette.red;
      bs-hl-color = palette.magenta;
      ring-ver-color = palette.green;
      inside-ver-color = palette.green;
      inside-clear-color = palette.yellow;
    };
  };

  programs.wofi = {
    enable = true;
    settings = {
      run-always_parse_args = true;
      insensitive = true;
    };
    style =
      builtins.replaceStrings
      ["@background@" "@red@" "@muted@" "@white@"]
      [palette.background palette.red palette.muted palette.white]
      (builtins.readFile ./wofi/style.css);
  };

  services.mako = {
    enable = true;
    settings = {
      default-timeout = 10000;
      border-color = "#${lib.toUpper palette.magenta}";
      text-color = "#${palette.foreground}";
      background-color = "#${palette.background}";
      "mode=do-not-disturb" = {
        invisible = true;
      };
    };
  };
  services.swayosd.enable = true;

  # The launcher resolves coordinates during its build. Home Manager's wlsunset
  # module requires coordinates during evaluation, so retain its session binding
  # here while using the configured timezone as the only location input.
  systemd.user.services.wlsunset = {
    Unit = {
      Description = "Day/night gamma adjustments for Wayland compositors.";
      After = [config.wayland.systemd.target];
      PartOf = [config.wayland.systemd.target];
      ConditionEnvironment = "WAYLAND_DISPLAY";
    };
    Service.ExecStart = "${timezoneWlsunset}/bin/wlsunset -t 4500 -T 6500 -g 1.0";
    Install.WantedBy = [config.wayland.systemd.target];
  };
}
