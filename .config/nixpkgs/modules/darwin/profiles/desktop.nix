{pkgs, ...}: let
  t3CodeApp = "^(Electron|T3 Code( \\(Beta\\))?)$";
  moveT3Code = pkgs.writeShellScript "move-t3-code" ''
    window=$(yabai -m query --windows --window "$1") || exit
    pid=$(printf '%s\n' "$window" | ${pkgs.jq}/bin/jq -er '
      select(.subrole == "AXStandardWindow" and .space != 3) | .pid
    ') || exit 0

    # The Nix launcher uses the shared Electron binary and passes the app as an argument.
    if [ "$(printf '%s\n' "$window" | ${pkgs.jq}/bin/jq -r .app)" = Electron ]; then
      case "$(/bin/ps -ww -p "$pid" -o command=)" in
        *"/libexec/t3code/apps/desktop"|*"/libexec/t3code/apps/desktop "*) ;;
        *) exit 0 ;;
      esac
    fi

    yabai -m window "$1" --space 3
  '';
  littleZenTitle = "(^| — )Little Zen$";
  centerLittleZen = pkgs.writeShellScript "center-little-zen" ''
    window=$(yabai -m query --windows --window "$1") || exit
    position=$(yabai -m query --displays | ${pkgs.jq}/bin/jq -er --argjson window "$window" '
      .[]
      | select(.index == $window.display)
      | .frame as $display
      | $window.frame as $frame
      | ($display.x + ($display.w - $frame.w) / 2 | round) as $x
      | ($display.y + ($display.h - $frame.h) / 2 | round) as $y
      | "abs:\($x):\($y)"
    ') || exit
    yabai -m window "$1" --move "$position"
  '';
in {
  environment.systemPackages = [
    pkgs.betterdisplay
  ];
  services.yabai = {
    enable = true;
    package = pkgs.yabai;
    enableScriptingAddition = true;

    config = {
      # Global settings
      # Avoid cursor warping when focus changes; it can look like focus theft.
      mouse_follows_focus = "off";
      # focus_follows_mouse = "autoraise";
      window_placement = "second_child";
      window_shadow = "on";
      window_opacity = "off";
      window_opacity_duration = 0.0;
      active_window_opacity = 1.0;
      normal_window_opacity = 0.90;
      insert_feedback_color = "0xffd75f5f";
      split_ratio = 0.50;
      auto_balance = "off";
      mouse_modifier = "cmd";
      mouse_action1 = "move";
      mouse_action2 = "resize";
      mouse_drop_action = "swap";

      # General space
      layout = "bsp";
      top_padding = 12;
      bottom_padding = 12;
      left_padding = 12;
      right_padding = 12;
      window_gap = 06;
    };

    extraConfig = ''
      yabai -m rule --add app='System Settings' manage=off
      yabai -m rule --add label=little-zen app='^Zen$' title='${littleZenTitle}' manage=off
      yabai -m rule --add label=zen app='^Zen$' title!='${littleZenTitle}' space=2
      yabai -m rule --add app='Obsidian' space=5
      yabai -m rule --add app='Discord' space=4
      yabai -m rule --add app='WhatsApp' space=4
      yabai -m rule --add app='Messenger' space=4
      yabai -m rule --add app='Messages' space=4
      yabai -m signal --add event=dock_did_restart action="sudo yabai --load-sa"
      yabai -m signal --add label=move-t3-code app='${t3CodeApp}' event=window_created action='${moveT3Code} "$YABAI_WINDOW_ID"'
      yabai -m signal --add label=center-little-zen app='^Zen$' title='${littleZenTitle}' event=window_created action='${centerLittleZen} "$YABAI_WINDOW_ID"'
      yabai -m signal --add app='^Ghostty$' event=window_created action='yabai -m space --layout bsp'
      yabai -m signal --add app='^Ghostty$' event=window_destroyed action='yabai -m space --layout bsp'
      sudo yabai --load-sa
    '';
  };

  services.skhd = {
    enable = true;
    package = pkgs.skhd;
  };
}
