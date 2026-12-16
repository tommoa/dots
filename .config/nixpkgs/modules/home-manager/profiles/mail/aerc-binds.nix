let
  archive = ":modify -inbox -deleted +archive<Enter>";
  delete = ":modify -inbox -archive +deleted<Enter>";
  restore = ":modify -deleted -archive +inbox<Enter>";

  # The message list and viewer share these actions. In the list, A/D/U mark
  # the entire thread before applying the same archive, delete or restore command.
  messageBindings = {
    "a" = archive;
    ".a" = archive;
    "d" = delete;
    ".d" = delete;
    "u" = restore;
    ".u" = restore;
    ".f" = ":flag -t -x Flagged<Enter>";
    ".s" = ":flag -t -x Seen<Enter>";
    ".." = ":modify-labels<space>";

    "|" = ":pipe<space>";
    "F" = ":forward<Enter>";
    "rr" = ":reply -a<Enter>";
    "rq" = ":reply -aq<Enter>";
    "Rr" = ":reply<Enter>";
    "Rq" = ":reply -q<Enter>";
  };

  # Lowercase archives a work queue item; uppercase puts it back in the queue.
  workTagBindings = {
    ".r" = ":modify -review +review-archive<Enter>";
    ".R" = ":modify +review -review-archive<Enter>";
    ".p" = ":modify -package +package-archive<Enter>";
    ".P" = ":modify +package -package-archive<Enter>";
    ".c" = ":modify -ci +ci-archive<Enter>";
    ".C" = ":modify +ci -ci-archive<Enter>";
  };

  # Keep global shortcuts out of the terminal and compose editor so keystrokes
  # reach the program inside. Keep tab navigation and use Ctrl-X for commands.
  terminalBindings = {
    "$noinherit" = "true";
    "$ex" = "<C-x>";
    "<C-l>" = ":prev-tab<Enter>";
    "<C-PgUp>" = ":prev-tab<Enter>";
    "<C-u>" = ":next-tab<Enter>";
    "<C-PgDn>" = ":next-tab<Enter>";
  };

  editorBindings =
    terminalBindings
    // {
      "<C-k>" = ":prev-field<Enter>";
      "<C-Up>" = ":prev-field<Enter>";
      "<C-j>" = ":next-field<Enter>";
      "<C-Down>" = ":next-field<Enter>";
    };
in {
  # Global bindings
  global = {
    "<C-l>" = ":prev-tab<Enter>";
    "<C-u>" = ":next-tab<Enter>";
    "\\[t" = ":prev-tab<Enter>";
    "\\]t" = ":next-tab<Enter>";
    "<C-t>" = ":term<Enter>";
    "?" = ":help keys<Enter>";
    "<C-c>" = ":prompt 'Quit?' quit<Enter>";
    "<C-q>" = ":prompt 'Quit?' quit<Enter>";
    "<C-z>" = ":suspend<Enter>";
  };

  # Message list bindings
  messages =
    messageBindings
    // {
      "q" = ":quit<Enter>";
      "<C-r>" = ":check-mail<Enter>";

      # Navigation
      "n" = ":next<Enter>";
      "<Down>" = ":next<Enter>";
      "<C-d>" = ":next 50%<Enter>";
      "<C-f>" = ":next 100%<Enter>";
      "<PgDn>" = ":next 100%<Enter>";

      "e" = ":prev<Enter>";
      "<Up>" = ":prev<Enter>";
      "<C-g>" = ":prev 50%<Enter>";
      "<C-b>" = ":prev 100%<Enter>";
      "<PgUp>" = ":prev 100%<Enter>";
      "g" = ":select 0<Enter>";
      "G" = ":select -1<Enter>";

      # Folder navigation
      "N" = ":next-folder<Enter>";
      "<C-Down>" = ":next-folder<Enter>";
      "E" = ":prev-folder<Enter>";
      "<C-Up>" = ":prev-folder<Enter>";
      "H" = ":collapse-folder<Enter>";
      "<C-Left>" = ":collapse-folder<Enter>";
      "I" = ":expand-folder<Enter>";
      "<C-Right>" = ":expand-folder<Enter>";

      # Marking
      "v" = ":mark -t<Enter>";
      "<Space>" = ":mark -t<Enter>:next<Enter>";
      "V" = ":mark -v<Enter>";

      # Threading
      "T" = ":toggle-threads<Enter>";
      "zc" = ":fold<Enter>";
      "zo" = ":unfold<Enter>";
      "za" = ":fold -t<Enter>";
      "zM" = ":fold -a<Enter>";
      "zR" = ":unfold -a<Enter>";
      "<tab>" = ":fold -t<Enter>";

      # Alignment
      "zz" = ":align center<Enter>";
      "zt" = ":align top<Enter>";
      "zb" = ":align bottom<Enter>";

      # Actions
      "<Enter>" = ":view<Enter>";

      # Thread variants
      "A" = ":mark -T<Enter>${archive}";
      "D" = ":mark -T<Enter>${delete}";
      "U" = ":mark -T<Enter>${restore}";

      # Compose
      "C" = ":compose<Enter>";
      "m" = ":compose<Enter>";
      "b" = ":bounce<space>";

      # Other commands
      "c" = ":cf<space>";
      "$" = ":term<space>";
      "!" = ":term<space>";

      # Search
      "/" = ":search<space>";
      "\\" = ":filter<space>";
      "k" = ":next-result<Enter>";
      "K" = ":prev-result<Enter>";
      "<Esc>" = ":clear<Enter>";

      # Split view
      "s" = ":split<Enter>";
      "S" = ":vsplit<Enter>";

      # Patch management
      "pl" = ":patch list<Enter>";
      "pa" = ":patch apply <Tab>";
      "pd" = ":patch drop <Tab>";
      "pb" = ":patch rebase<Enter>";
      "pt" = ":patch term<Enter>";
      "ps" = ":patch switch <Tab>";
    };

  # Don't use -f here: Drafts is a query view. Remembering it as the save
  # destination would put Gmail drafts in Drafts rather than [Gmail]/Drafts.
  "messages:folder=Drafts" = {
    "<Enter>" = ":recall<Enter>";
  };

  # Message viewer bindings
  view =
    messageBindings
    // {
      "/" = ":toggle-key-passthrough<Enter>/";
      "q" = ":close<Enter>";
      "O" = ":open<Enter>";
      "o" = ":open<Enter>";
      "S" = ":save<space>";

      "<C-y>" = ":copy-link <space>";
      "<C-o>" = ":open-link <space>";

      "H" = ":toggle-headers<Enter>";
      "<C-e>" = ":prev-part<Enter>";
      "<C-Up>" = ":prev-part<Enter>";
      "<C-n>" = ":next-part<Enter>";
      "<C-Down>" = ":next-part<Enter>";
      "N" = ":next<Enter>";
      "<C-Right>" = ":next<Enter>";
      "E" = ":prev<Enter>";
      "<C-Left>" = ":prev<Enter>";
    };

  # The viewer's / binding passes the search through to the pager. Esc returns
  # control to aerc.
  "view::passthrough" = {
    "$noinherit" = "true";
    "$ex" = "<C-x>";
    "<Esc>" = ":toggle-key-passthrough<Enter>";
  };

  # Work account bindings apply in both the list and the viewer.
  "messages:account=work" = workTagBindings;
  "view:account=work" = workTagBindings;

  terminal = terminalBindings;

  # Only the compose form uses Tab and Shift-Tab to change fields. Leave
  # those keys available to the editor when writing the message body.
  "compose::editor" = editorBindings;
  compose =
    editorBindings
    // {
      "$complete" = "<C-o>";
      "<A-p>" = ":switch-account -p<Enter>";
      "<C-Left>" = ":switch-account -p<Enter>";
      "<A-n>" = ":switch-account -n<Enter>";
      "<C-Right>" = ":switch-account -n<Enter>";
      "<tab>" = ":next-field<Enter>";
      "<backtab>" = ":prev-field<Enter>";
    };

  # Compose review: H adds a rendered HTML alternative, h removes it.
  "compose::review" = {
    "y" = ":send<Enter>";
    "n" = ":abort<Enter>";
    "s" = ":sign<Enter>";
    "x" = ":encrypt<Enter>";
    "v" = ":preview<Enter>";
    "H" = ":multipart text/html<Enter>";
    "h" = ":multipart -d text/html<Enter>";
    "p" = ":postpone<Enter>";
    "q" = ":choose -o d discard abort -o p postpone postpone<Enter>";
    "e" = ":edit<Enter>";
    "a" = ":attach<space>";
    "d" = ":detach<space>";
  };
}
