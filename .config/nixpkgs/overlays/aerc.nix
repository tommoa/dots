self: super: {
  # Override aerc to patch vaxis with kitty graphics support in the
  # embedded terminal widget. This allows w3m's kitty image protocol
  # output to be decoded and re-rendered by vaxis, enabling inline
  # images in HTML email filters on terminals that support kitty
  # graphics (like ghostty).
  aerc = super.aerc.overrideAttrs (old: {
    patches =
      (old.patches or [])
      ++ [
        # Keep the sidebar's query folders alongside a writable Maildir for drafts.
        ./aerc-notmuch-query-map.patch
        ./aerc-notmuch-message-updates.patch
        ./aerc-notmuch-all-refresh.patch
      ]
      ++ super.lib.optional super.stdenv.hostPlatform.isDarwin ./aerc-fsevents.patch;

    postConfigure =
      (old.postConfigure or "")
      + ''
        # Vendor from nixpkgs' offline Go proxy, keeping its cached module hash.
        go mod vendor
        patch -p1 -d vendor/go.rockorager.dev/vaxis < ${./vaxis-kitty-graphics.patch}
        patch -p1 -d vendor/go.rockorager.dev/vaxis < ${./vaxis-tmux-passthrough.patch}
      '';
  });
}
