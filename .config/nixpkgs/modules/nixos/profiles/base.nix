{
  config,
  lib,
  pkgs,
  username,
  ...
}: {
  imports = [
    ../../common/base.nix
    ../../common/nix.nix
    ../../common/fonts.nix
  ];

  # Bootloader
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.loader.systemd-boot.configurationLimit = 10;

  # Use the latest kernel unless a host selects a different one.
  boot.kernelPackages = lib.mkDefault pkgs.linuxPackages_latest;

  # Improved scheduler for games.
  services.scx = {
    enable = true;
    package = pkgs.scx.rustscheds;
    scheduler = "scx_lavd";
  };

  # Networking/interconnectivity
  networking.networkmanager.enable = true;
  hardware.bluetooth.enable = true;

  # Timezone and locale
  time.timeZone = lib.mkDefault "Australia/Sydney";
  i18n.defaultLocale = "en_AU.UTF-8";
  i18n.extraLocaleSettings = {
    LC_ADDRESS = "en_AU.UTF-8";
    LC_IDENTIFICATION = "en_AU.UTF-8";
    LC_MEASUREMENT = "en_AU.UTF-8";
    LC_MONETARY = "en_AU.UTF-8";
    LC_NAME = "en_AU.UTF-8";
    LC_NUMERIC = "en_AU.UTF-8";
    LC_PAPER = "en_AU.UTF-8";
    LC_TELEPHONE = "en_AU.UTF-8";
    LC_TIME = "en_AU.UTF-8";
  };

  # Keyboard configuration
  services.xserver.xkb = {
    layout = "us";
    variant = "colemak";
    options = "caps:escape";
  };
  console.useXkbConfig = true;

  # Turn on QMK for keyboards.
  hardware.keyboard.qmk.enable = true;

  # We need to enable nix-ld in order to use `uv` for Python executables.
  programs.nix-ld = {
    enable = pkgs.stdenv.isLinux;
  };

  # uv-managed Python expects a conventional CA bundle path that NixOS does
  # not provide, so point OpenSSL-based Python clients at the Nix CA bundle.
  environment.sessionVariables.SSL_CERT_FILE = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";

  # Make sure that we have a secrets service running.
  services.gnome.gnome-keyring.enable = true;
  security.pam.services.login.enableGnomeKeyring = true;
  security.pam.services.gdm-autologin.enableGnomeKeyring = true;

  age.secrets.login-hash.file = ../../../secrets/misc/login-hash.age;
  users = {
    defaultUserShell = pkgs.zsh;
    mutableUsers = false;
    users.${username} = {
      isNormalUser = true;
      description = "Tom Hill Almeida";
      hashedPasswordFile = config.age.secrets.login-hash.path;
      extraGroups = ["networkmanager" "wheel"];
    };
  };

  environment.loginShellInit = ''
    if [ -e $HOME/.profile ]
    then
    	. $HOME/.profile
    fi
  '';

  system.stateVersion = "26.05";
}
