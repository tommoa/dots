{
  requireFile,
  aristaMetadata ? builtins.fromJSON (builtins.readFile ./metadata.json),
}: let
  patchRevision = aristaMetadata.patchRevision or 0;
  extensionVersion =
    if patchRevision > 0
    then "${aristaMetadata.upstreamVersion}.${toString patchRevision}"
    else aristaMetadata.upstreamVersion;
in
  if aristaMetadata.signedXpiHash == null
  then null
  else
    requireFile {
      name = "arista-browser-extension-${extensionVersion}.xpi";
      hash = aristaMetadata.signedXpiHash;
      message = ''
        The signed Arista Browser Extension ${extensionVersion} is not in the Nix store.
        Run `bash packages/arista-browser-extension/update.sh` from the flake directory on the work Mac to build,
        sign, verify, and add it to the store.
      '';
    }
