{
  config,
  lib,
  pkgs,
  username,
  ...
}: {
  home-manager.users.${username}._module.args = {
    # UWSM imports WAYLAND_DISPLAY before this target starts. Scope the
    # wallpaper, idle timer, Waybar and clipboard watcher to this session.
    hyprlandTarget = "wayland-session@hyprland.desktop.target";
    isLaptop = lib.mkDefault false;
    powerProfilesEnabled = config.services.tlp.pd.enable;
  };

  services.greetd = {
    enable = true;
    settings.default_session = {
      command = ''
        ${pkgs.tuigreet}/bin/tuigreet \
          --time \
          --remember \
          --cmd "uwsm start hyprland.desktop" \
          --theme "border=lightblue;text=gray;prompt=lightmagenta;time=lightcyan;action=lightred;button=lightblue;container=black;input=gray;greet=lightgreen"
      '';
      user = "greeter";
    };
  };

  # PipeWire compatibility for ALSA, 32-bit games and PulseAudio clients.
  services.pipewire = {
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
  };

  # Printing
  services.printing.enable = true;

  # Desktop programs
  programs.hyprland = {
    enable = true;
    withUWSM = true;
  };

  # GUI for managing GNOME keyring secrets
  programs.seahorse.enable = true;

  # Gaming
  programs.steam = {
    enable = true;
    remotePlay.openFirewall = true;
    localNetworkGameTransfers.openFirewall = true;
  };

  programs.gamescope.enable = true;

  # Gracefully stop Steam before shutdown to prevent mount hangs.
  # Uses shutdown-only pattern: service starts (runs ExecStart) only during shutdown,
  # so it won't interfere with nixos-rebuild.
  systemd.services.steam-shutdown = {
    description = "Gracefully stop Steam before shutdown";
    wantedBy = [
      "halt.target"
      "poweroff.target"
      "reboot.target"
    ];
    before = [
      "halt.target"
      "poweroff.target"
      "reboot.target"
      "umount.target"
    ];
    unitConfig = {
      DefaultDependencies = false;
    };
    serviceConfig = {
      Type = "oneshot";
      ExecStart = let
        stopScript = pkgs.writeShellScript "shutdown-steam" ''
          # Check if the main Steam process is running
          if ${pkgs.procps}/bin/pgrep -x steam > /dev/null 2>&1; then
            echo "Stopping Steam gracefully..."
            # Send TERM signal to Steam processes (exact match to avoid killing this script)
            ${pkgs.procps}/bin/pkill -TERM -x steam || true

            # Wait up to 15 seconds for Steam to exit
            for i in $(seq 1 15); do
              if ! ${pkgs.procps}/bin/pgrep -x steam > /dev/null 2>&1; then
                echo "Steam stopped gracefully"
                exit 0
              fi
              sleep 1
            done

            # Force kill if still running
            echo "Force killing remaining Steam processes..."
            ${pkgs.procps}/bin/pkill -9 -x steam || true
            sleep 1
          fi
          echo "Steam shutdown complete"
        '';
      in "${stopScript}";
      TimeoutStartSec = 25;
    };
  };

  # Environment variables
  environment.sessionVariables = {
    NIXOS_OZONE_WL = "1";
    SDL_VIDEODRIVER = "wayland";
  };
}
