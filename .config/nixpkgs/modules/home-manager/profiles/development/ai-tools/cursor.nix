{
  config,
  lib,
  pkgs,
  skills,
}: let
  cursorHome = "${config.home.homeDirectory}/.cursor";
  manifest = (pkgs.formats.json {}).generate "cursor-shared-plugin.json" {
    name = "shared-ai-tools";
    rules = ["./rules/context.mdc"];
  };
  instructions = pkgs.writeText "cursor-context.mdc" ''
    ---
    alwaysApply: true
    ---

    ${builtins.readFile ../context.md}
  '';
  # The SDK discovers user-local plugins, but rejects child symlinks that escape
  # their parent directory. Keep the complete plugin contents in one store tree.
  pluginDirectory = pkgs.runCommandLocal "cursor-plugins" {} ''
    mkdir -p "$out/shared-ai-tools/.cursor-plugin" "$out/shared-ai-tools/rules"
    cp ${manifest} "$out/shared-ai-tools/.cursor-plugin/plugin.json"
    cp ${instructions} "$out/shared-ai-tools/rules/context.mdc"
  '';
  skillsSource = pkgs.runCommandLocal "cursor-skills" {} ''
    mkdir -p "$out"
    ${lib.concatStringsSep "\n" (lib.mapAttrsToList (name: source: ''
        cp -RL ${lib.escapeShellArg "${source}"} "$out/"${lib.escapeShellArg name}
      '')
      skills)}
  '';
  # T3's Cursor SDK ignores symlinked skills, so publish regular copies. Only
  # names in the manifest (or a pending list from an interrupted run) are
  # replaced or removed; any other skill in the way is backed up first. Work
  # files live outside the skills tree so Cursor never loads a partial copy.
  cursorSetup = pkgs.writeShellApplication {
    name = "cursor-setup";
    runtimeInputs = [pkgs.coreutils pkgs.flock];
    text = ''
      umask 077
      mkdir -p "$HOME/.cursor/plugins"
      ln -sfnT ${lib.escapeShellArg "${config.xdg.dataHome}/cursor/plugins"} "$HOME/.cursor/plugins/local"

      shopt -s nullglob
      root=${lib.escapeShellArg "${cursorHome}/skills"}
      work=${lib.escapeShellArg "${cursorHome}/.skills-sync"}
      manifest="$root/.nix-managed"
      source=${skillsSource}
      names=("$source"/*)
      names=("''${names[@]##*/}")
      current() {
        [ -f "$manifest" ] && [ "$(head -n 1 "$manifest")" = "$source" ] || return 1
        local name
        for name in "''${names[@]}"; do [ -d "$root/$name" ] || return 1; done
      }
      if current; then exit 0; fi
      mkdir -p "$root" "$work"
      exec 9> "$work/lock"
      flock 9
      if current; then exit 0; fi
      trap 'rm -rf -- "$work/stage" "$work/old"' EXIT
      managed=()
      for list in "$manifest" "$work/pending"; do
        if [ -f "$list" ]; then mapfile -t -O "''${#managed[@]}" managed < <(tail -n +2 "$list"); fi
      done
      is_managed() {
        local entry
        for entry in "''${managed[@]}"; do [ "$entry" = "$1" ] && return 0; done
        return 1
      }
      for name in "''${managed[@]}"; do
        case "$name" in "" | .* | */*) continue ;; esac
        if [ ! -e "$source/$name" ]; then rm -rf -- "''${root:?}/$name"; fi
      done
      present() { [ -e "$1" ] || [ -L "$1" ]; }
      # Back up before recording pending names, or a retry would treat a
      # user's skill as ours and replace it.
      for name in "''${names[@]}"; do
        target="$root/$name"
        if present "$target" && ! is_managed "$name"; then
          mkdir -p "$work/backup"
          backup="$work/backup/$name.$(date +%s)"
          mv -T "$target" "$backup"
          echo "cursor-setup: moved unmanaged $target to $backup" >&2
        fi
      done
      printf '%s\n' "$source" "''${names[@]}" > "$work/pending"
      for name in "''${names[@]}"; do
        target="$root/$name"
        rm -rf -- "$work/stage" "$work/old"
        cp -R "$source/$name" "$work/stage"
        chmod -R u+w "$work/stage"
        if present "$target"; then mv -T "$target" "$work/old"; fi
        mv -T "$work/stage" "$target"
      done
      mv -f "$work/pending" "$manifest"
    '';
  };
in {
  xdg.dataFile."cursor/plugins".source = pluginDirectory;
  home.activation.cursorSetup = lib.hm.dag.entryAfter ["linkGeneration"] ''
    run ${lib.getExe cursorSetup}
  '';
}
