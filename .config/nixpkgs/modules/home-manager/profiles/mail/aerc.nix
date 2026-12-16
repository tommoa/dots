{
  lib,
  pkgs,
  ...
}: {
  # aerc renders image attachments directly through Vaxis. Force the Kitty
  # graphics protocol here; images embedded in HTML go through w3m below.
  home.sessionVariables.VAXIS_GRAPHICS = "kitty";

  programs.aerc = {
    enable = true;

    # aerc's stock w3m lacks inline image support. Use the tats/w3m fork
    # so the HTML filter can send Kitty graphics to aerc's patched Vaxis terminal.
    package = pkgs.aerc.override {w3m = pkgs.w3m-images;};
    extraBinds = import ./aerc-binds.nix;

    extraConfig = {
      # aerc expects accounts.conf to be private (0600), but Home Manager links
      # it to a world-readable file in the Nix store. It contains no credentials:
      # aerc reads local mail through Notmuch and sends through msmtp, which
      # retrieves credentials at runtime via oauth2-gmail or mail-secret.
      general.unsafe-accounts-conf = true;

      ui = {
        # Message index and folder list
        index-columns = "date<20,name<17,flags>4,subject<*";
        column-separator = "  ";
        dirlist-format = "%n %>r";

        # Show shorter timestamps for recent messages.
        timestamp-format = "2006-01-02 03:04 PM";
        this-day-time-format = "03:04 PM";
        this-week-time-format = "Mon 03:04";
        this-year-time-format = "Jan 02";

        sidebar-width = 22;
        empty-message = "(no messages)";
        empty-dirlist = "(no folders)";
        mouse-enabled = true;
        new-message-bell = true;
      };

      viewer = {
        pager = "less -R";
        alternatives = "text/plain,text/html";
        show-headers = false;
        header-layout = "From|To,Cc|Bcc,Date,Subject";
      };

      # Add rendered Markdown on demand, keeping the source as text/plain.
      multipart-converters."text/html" = "${lib.getExe pkgs.cmark-gfm} -e autolink -e strikethrough -e table";

      filters = {
        # "!" runs the filter interactively, bypassing the pager so w3m gets a TTY.
        # html-unsafe is aerc's w3m wrapper without network sandboxing, allowing
        # remote images to load. inline_img_protocol=4 forces Kitty graphics
        # without negotiating protocol support with the embedded terminal.
        "text/html" = "! html-unsafe -o inline_img_protocol=4";

        "text/plain" = "colorize";
        "text/calendar" = "calendar";
        "message/delivery-status" = "colorize";
        "message/rfc822" = "colorize";
        ".headers" = "colorize";
      };
    };
  };
}
