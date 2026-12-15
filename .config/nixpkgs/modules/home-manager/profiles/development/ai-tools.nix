{lib, ...}: {
  imports = [
    ./ai-tools/ai-proxy.nix
    ./ai-tools/codex.nix
    ./ai-tools/cursor.nix
    ./ai-tools/local-state.nix
    ./ai-tools/models.nix
    ./ai-tools/opencode.nix
    ./ai-tools/pi.nix
    ./ai-tools/skills.nix
    ./ai-tools/t3code.nix
  ];

  options.my.aiTools = {
    profile = lib.mkOption {
      type = lib.types.enum ["personal" "work"];
      default = "personal";
      description = "Whether this machine does work or personal AI tasks; work selects work models and permits work-only tools such as Cursor";
    };
    provider = lib.mkOption {
      type = lib.types.enum ["none" "litellm" "cli-proxy-api"];
      default = "none";
      description = ''
        Model provider shared by Codex, OpenCode and Pi. `none` leaves Codex on
        its direct login and disables OpenCode and Pi by default; the module
        implementing the selected provider configures each harness.
      '';
    };
  };

  config = {
    programs.mcp.enable = true;
  };
}
