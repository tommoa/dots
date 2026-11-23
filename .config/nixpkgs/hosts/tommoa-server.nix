# Standalone Home Manager configuration for personal servers.
{...}: {
  imports = map (profile: ../modules/home-manager/profiles/${profile}.nix) [
    "base"
    "development"
    "server"
    "ssh"
  ];
}
