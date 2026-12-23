{
  fetchFromGitiles,
  lib,
  runCommand,
  aristaVscodeMetadata ? builtins.fromJSON (builtins.readFile ./metadata.json),
}: let
  source = fetchFromGitiles {
    url = "https://gerrit.corp.arista.io/plugins/gitiles/tools/arista-vscode";
    rev = aristaVscodeMetadata.rev;
    hash = aristaVscodeMetadata.sourceHash;
  };
in
  runCommand "arista-vscode-grammars-${aristaVscodeMetadata.upstreamVersion}" {
    passthru = {
      upstreamRev = aristaVscodeMetadata.rev;
      upstreamVersion = aristaVscodeMetadata.upstreamVersion;
    };

    meta = {
      description = "Arista TAC and AReX TextMate syntax grammars from tools/arista-vscode";
      homepage = "https://gerrit.corp.arista.io/plugins/gitiles/tools/arista-vscode";
      license = lib.licenses.unfree;
    };
  } ''
    mkdir -p "$out/syntaxes"
    cp ${source}/syntaxes/tac.tmLanguage.json "$out/syntaxes/tac.tmLanguage.json"
    cp ${source}/syntaxes/arex.tmLanguage.json "$out/syntaxes/arex.tmLanguage.json"
  ''
