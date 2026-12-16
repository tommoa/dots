self: super:
{
  arista-browser-extension = super.callPackage ../packages/arista-browser-extension {};

  arista-browser-extension-signed =
    super.callPackage ../packages/arista-browser-extension/signed.nix {};
}
// (import ./w3m.nix self super)
// (import ./aerc.nix self super)
