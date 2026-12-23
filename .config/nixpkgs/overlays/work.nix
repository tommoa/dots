_self: super: {
  arista-browser-extension = super.callPackage ../packages/arista-browser-extension {};

  arista-browser-extension-signed =
    super.callPackage ../packages/arista-browser-extension/signed.nix {};

  arista-vscode-grammars = super.callPackage ../packages/arista-vscode-grammars {};
}
