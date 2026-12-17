# System-wide Nix policy and maintenance schedules for NixOS and nix-darwin.
{
  lib,
  pkgs,
  username,
  ...
}: {
  # Required by desktop applications including Discord, Obsidian and Steam.
  nixpkgs.config.allowUnfree = true;

  nix = lib.mkMerge [
    {
      settings.experimental-features = ["nix-command" "flakes"];
      settings.trusted-users = [username];

      gc.automatic = true;
      gc.options = "--delete-older-than 7d";
      optimise.automatic = true;
    }

    # Weekly garbage collection and daily optimisation use systemd timers on
    # Linux and launchd calendar intervals on macOS (Weekday 0 is Sunday).
    (
      if pkgs.stdenv.hostPlatform.isLinux
      then {
        package = pkgs.lix;
        settings.log-format = "bar";
        gc.dates = "weekly";
        optimise.dates = ["04:00"];
      }
      else {
        gc.interval = {
          Weekday = 0;
          Hour = 0;
          Minute = 0;
        };
        optimise.interval = {
          Hour = 0;
          Minute = 0;
        };
      }
    )
  ];
}
