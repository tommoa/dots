# Build a separate Gecko application directory for Zen's -app argument.
# The signed executable and its bundle stay in the upstream store path.
{
  lib,
  python3,
  runCommand,
  zen,
  scripts,
}: let
  app = "${zen}/Applications/${zen.applicationName}.app";
in
  runCommand "zen-provider-resources-${zen.version}" {
    passthru = {inherit app;};
  } ''
    resources="${app}/Contents/Resources"
    mkdir -p "$out"
    cp "$resources/application.ini" "$out/"
    ${python3}/bin/python3 ${./pack.py} "$resources/browser/omni.ja" \
      "$out/omni.ja" ${lib.escapeShellArgs scripts}
  ''
