{
  pkgs,
  lib,
  ...
}: {
  programs.zen-browser = {
    enable = true;
    profiles.default = {
      # Hyprland handles Super+Alt+L on Linux and sends Zen its native Alt+L.
      keyboardShortcuts = lib.optional pkgs.stdenv.hostPlatform.isDarwin {
        id = "zen-new-little-window";
        key = "L";
        modifiers = {
          accel = true;
          alt = true;
        };
      };

      # Zen and Multi-Account Containers Sync own containers and site assignments.
      # Keep spaces browser-owned too: their container IDs are profile-local.
      search = {
        force = true;
        default = "ddg";
        privateDefault = "ddg";
      };
      settings = {
        "browser.contentblocking.category" = "standard";
        "browser.toolbars.bookmarks.visibility" = "always";
        "browser.startup.page" = 3;
        "browser.newtabpage.activity-stream.section.highlights.rows" = 2;
        "browser.newtabpage.activity-stream.topSitesRows" = 2;
        "privacy.donottrackheader.enabled" = true;
        "privacy.userContext.enabled" = true;
        "privacy.userContext.ui.enabled" = true;
        "sidebar.position_start" = false;
        "sidebar.visibility" = "hide-on-close";
        "widget.macos.sidebar-blend-mode.behind-window" = false;
        "zen.keyboard.global-shortcuts.enabled" = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin true;
        "zen.tabs.vertical" = true;
        "zen.tabs.vertical.right-side" = true;
        "zen.theme.content-element-separation" = 2;
        "zen.urlbar.behavior" = "float";
        "zen.view.compact.enable-at-startup" = true;
        "zen.view.compact.hide-toolbar" = true;
        "zen.view.compact.should-enable-at-startup" = true;
        "zen.widget.macos.window-vibrancy" = false;
        "zen.workspaces.continue-where-left-off" = true;
        "zen.workspaces.hide-default-container-indicator" = false;
      };
    };
    policies = let
      mkExtensionSettings = builtins.mapAttrs (
        _: pluginId: {
          install_url = "https://addons.mozilla.org/firefox/downloads/latest/${pluginId}/latest.xpi";
          installation_mode = "force_installed";
        }
      );
    in {
      ExtensionSettings = mkExtensionSettings {
        "uBlock0@raymondhill.net" = "ublock-origin";
        "{446900e4-71c2-419f-a6a7-df9c091e268b}" = "bitwarden-password-manager";
        "@testpilot-containers" = "multi-account-containers";
        "@contain-facebook" = "facebook-container";
        "{04188724-64d3-497b-a4fd-7caffe6eab29}" = "rust-search-extension";
        "enhancerforyoutube@maximerf.addons.mozilla.org" = "enhancer-for-youtube";
        "{c49b13b1-5dee-4345-925e-0c793377e3fa}" = "youtube-enhancer-vc";
      };
    };
    nativeMessagingHosts = lib.optionals pkgs.stdenv.hostPlatform.isLinux [pkgs.bitwarden-desktop];
  };
}
