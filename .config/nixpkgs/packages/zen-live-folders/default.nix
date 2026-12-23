{
  callPackage,
  lib,
  python3,
  runCommand,
  writeShellScriptBin,
  zen,
  probe ? false,
}: let
  resources = callPackage ./with-providers.nix {
    inherit zen;
    scripts = [./reviewboard.js ./bitbucket.js ./provider.js] ++ lib.optional probe ./check.js;
  };
  verify = ''
    set -eu
    app="${resources.app}"
    /usr/bin/codesign --verify --deep --strict \
      -R='anchor apple generic and identifier "app.zen-browser.zen" and certificate leaf[subject.OU] = "9V5K9TP787"' \
      "$app"
    unset XUL_APP_FILE
  '';
  launcher = writeShellScriptBin "zen-reviewboard" (verify
    + ''
      # Explicit profiles are useful for independent sessions and smoke tests.
      case "''${1:-}" in
        -profile|--profile|-P) ;;
        *) set -- -profile "$HOME/Library/Application Support/zen/Profiles/default" "$@" ;;
      esac
      exec "$app/Contents/MacOS/zen" -app "${resources}/application.ini" "$@"
    '');
  bundleId = "local.toma.zen-reviewboard";
  info = builtins.toFile "Info.plist" (lib.generators.toPlist {escape = true;} {
    CFBundleExecutable = "zen-launcher";
    CFBundleIconFile = "firefox.icns";
    CFBundleIconName = "AppIcon";
    CFBundleIdentifier = bundleId;
    CFBundleName = "Zen";
    CFBundlePackageType = "APPL";
    CFBundleURLTypes = [
      {
        CFBundleURLName = "Web URL";
        CFBundleTypeRole = "Viewer";
        CFBundleURLSchemes = ["http" "https"];
      }
    ];
    CFBundleVersion = "2";
    NSHighResolutionCapable = true;
  });
in
  if probe
  then
    writeShellScriptBin "zen-provider-probe" (verify
      + ''
        exec ${python3}/bin/python3 ${./probe.py} "$app" ${resources} ${./user.js} "$@"
      '')
  else
    runCommand "zen-reviewboard" {
      passthru = {
        inherit bundleId zen;
        dockScript = ./dock.js;
        registerScript = ./register.js;
      };
      meta = {
        mainProgram = "zen-reviewboard";
        platforms = lib.platforms.darwin;
      };
    } ''
      contents="$out/Applications/${zen.applicationName}.app/Contents"
      mkdir -p "$out/bin" "$contents/MacOS" "$contents/Resources"
      cp ${info} "$contents/Info.plist"
      cp "${resources.app}/Contents/Resources/"{firefox.icns,Assets.car} "$contents/Resources/"
      cp ${launcher}/bin/zen-reviewboard "$contents/MacOS/zen-launcher"
      ln -s ${launcher}/bin/zen-reviewboard "$out/bin/zen-reviewboard"

      # Preserve the upstream CLI's background launch and argument forwarding.
      cat > "$out/bin/zen-beta" <<EOF
      #!/bin/sh
      exec /usr/bin/open -na "$out/Applications/${zen.applicationName}.app" --args "\$@"
      EOF
      chmod +x "$out/bin/zen-beta"
    ''
