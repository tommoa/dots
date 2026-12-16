{
  lib,
  pkgs,
  ...
}: let
  policy = pkgs.writeText "t3code-policy.json" (builtins.toJSON {
    schemaVersion = 1;
    organization = "Local Nix configuration";
    limits.telemetry = false;
  });
in {
  environment.etc = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
    "t3code/policy.json".source = policy;
  };

  system.activationScripts = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
    extraActivation.text = ''
      install -d -m 0755 "/Library/Application Support/T3Code"
      ln -sfn ${policy} "/Library/Application Support/T3Code/policy.json"
    '';
  };
}
