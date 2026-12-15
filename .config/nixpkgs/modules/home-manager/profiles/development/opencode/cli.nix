{
  theme.name = "one-dark";
  animations = true;
  diffs.wrap = "word";

  tabs = {
    layout = "vertical";
    indicators = "status";
  };

  session = {
    sidebar = "auto";
    scrollbar = false;
    thinking = "show";
  };

  keybinds = {
    # Colemak tab navigation
    "session.tab.next" = ["alt+n" "ctrl+tab" "alt+down"];
    "session.tab.previous" = ["alt+e" "ctrl+shift+tab" "alt+up"];
    "session.tab.next_unread" = ["alt+shift+n" "alt+shift+down"];
    "session.tab.previous_unread" = ["alt+shift+e" "alt+shift+up"];
    "session.tab.reopen" = ["<leader>z" "ctrl+shift+t"];

    # Colemak prompt navigation
    "input.word.backward" = ["alt+h" "alt+b" "alt+left" "ctrl+left"];
    "input.word.forward" = ["alt+i" "alt+f" "alt+right" "ctrl+right"];
    "input.select.word.backward" = ["alt+shift+h" "alt+shift+left" "ctrl+shift+left"];
    "input.select.word.forward" = ["alt+shift+i" "alt+shift+right" "ctrl+shift+right"];
    "input.visual.line.end" = "alt+u";
    "input.select.visual.line.end" = "alt+shift+u";

    # Conversation navigation
    "session.message.user.next" = "<leader>j";
    "session.message.user.previous" = "<leader>k";
    "session.toggle.thinking" = "<leader>h";
    "session.verbosity.cycle" = "<leader>v";

    # Session management
    "session.move" = "<leader>o";
    "session.fork" = "<leader>shift+f";
    "usage.show" = "<leader>shift+s";

    # Prompt management
    "prompt.stash" = "<leader>p";
    "prompt.stash.pop" = "<leader>shift+p";

    # Diff viewer
    "diff.open" = "<leader>d";
    "diff.down" = ["n" "j" "down"];
    "diff.up" = ["e" "up"];
    "diff.next_file" = ["k" "alt+down"];
  };
}
