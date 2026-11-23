{
  config,
  pkgs,
  ...
}: {
  imports = [
    ../modules/nixos/hardware/james.nix
    ../modules/nixos/profiles/base.nix
    ../modules/nixos/profiles/desktop.nix
    ../modules/nixos/profiles/impermanence.nix
  ];

  config = {
    nixpkgs.hostPlatform = "x86_64-linux";
    networking.hostName = "james";

    # Zen improved gaming usermode switching in CS2 on this machine.
    boot.kernelPackages = pkgs.linuxPackages_zen;

    my.impermanence = {
      enable = true;
      resetRoot = true;
      cleanup.enable = true;
    };

    age.secrets.login-hash.file = ../secrets/misc/login-hash.age;
    users.mutableUsers = false;
    users.users.tommoa = {
      isNormalUser = true;
      description = "Tom Hill Almeida";
      hashedPasswordFile = config.age.secrets.login-hash.path;
      extraGroups = [
        "networkmanager"
        "wheel"
      ];
      shell = pkgs.zsh;
      packages = [];
    };

    home-manager.users.tommoa = {
      # Automatic login needs a separate secret to unlock the keyring.
      imports = map (profile: ../modules/home-manager/profiles/${profile}.nix) [
        "secrets/keyring-unlock"
      ];

      # This sensor path is specific to James's hardware.
      programs.waybar.settings.mainBar.temperature."hwmon-path-abs" = "/sys/devices/pci0000:00/0000:00:18.3/hwmon";
    };

    services.greetd.settings.initial_session = {
      user = "tommoa";
      command = "uwsm start hyprland.desktop";
    };
  };
}
