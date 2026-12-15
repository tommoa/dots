{
  pkgs,
  lib,
  config,
  ...
}: let
  provider = config.my.aiTools.provider;
  models = config.my.models;
  cursorViaT3Enabled = config.programs.t3code.enable && (config.programs.t3code.userSettings.providerInstances.cursor.enabled or false);
  codexNoImplicitInvocationPolicy = pkgs.writeText "codex-skill-openai.yaml" ''
    policy:
      allow_implicit_invocation: false
  '';
  corporate = config.my.aiTools.profile == "work";
  modelSelectionSkill = client: let
    opencode = client == "opencode";
    prefix = lib.optionalString opencode "${provider}/";
    personal = provider == "cli_proxy_api" && client != "cursor";
    cursor = cursorViaT3Enabled || (opencode && corporate);
    route = name: prefix: roles: "- ${name}: subagent `${prefix}${roles.subagent}`, coordinator `${prefix}${roles.coordinator}`.";
    routes = lib.concatStringsSep "\n" (
      lib.optional personal (route "Personal" prefix models.personal)
      ++ lib.optional corporate (route "Corporate" prefix models.work)
      ++ lib.optional cursor (route "Cursor" (lib.optionalString opencode "cursor/") models.cursor)
    );
    delegation =
      lib.optionalString personal ''
        - Use personal subscriptions only for personal tasks. A personal parent
          may delegate only to personal models.
      ''
      + lib.optionalString (corporate && provider == "cli_proxy_api") ''
        - CLIProxyAPI models with `ai-proxy/` are corporate; others are personal.
          A manual model change may leave the subagent default on the old route.
          Select the correct route explicitly or ask if the tool cannot do so.
      ''
      + lib.optionalString cursor ''
        - Corporate and Cursor parents may delegate to each other for work.
          Never send work to a personal model.
      ''
      + lib.optionalString (opencode && cursor) ''
        - Use OpenCode's `subagent` tool with `provider/model#variant` for explicit
          overrides. Cursor's native Task bridge does not pass overrides through.
      ''
      + lib.optionalString cursorViaT3Enabled ''
        - In T3, use `delegate_task` with the instance IDs and options reported by
          `orchestrator_capabilities`. For Cursor, use Haiku with `thinking: true`
          and `reasoning_effort: high`, or Opus with `effort: high`.
      '';
  in
    builtins.replaceStrings
    ["@reasoning-effort@" "@routes@" "@delegation@"]
    [models.reasoningEffort routes delegation]
    (builtins.readFile ../ai-skills/model-selection/SKILL.md);
  sharedSkillSources = {
    api-design-evaluation = ../ai-skills/api-design-evaluation;
    architectural-decision-record = ../ai-skills/architectural-decision-record;
    arena = ../ai-skills/arena;
    arena-loop = ../ai-skills/arena-loop;
    change-amplification = ../ai-skills/change-amplification;
    code-obviousness = ../ai-skills/code-obviousness;
    commit = ../ai-skills/commit;
    council = ../ai-skills/council;
    data-oriented-review = ../ai-skills/data-oriented-review;
    grilling = ../ai-skills/grilling;
    obscurity-review = ../ai-skills/obscurity-review;
    rethink = ../ai-skills/rethink;
    simplification-loop = ../ai-skills/simplification-loop;
    socratic-tutor = ../ai-skills/socratic-tutor;
    ui-design-evaluation = ../ai-skills/ui-design-evaluation;
  };
  withModelSelection = modelSelection: sharedSkillSources // {model-selection = modelSelection;};
  # Provider guidance depends on both the harness and the integrations enabled
  # on this machine; the model and effort policy remains shared.
  skillSourcesByHarness = {
    codex = withModelSelection (modelSelectionSkill "codex");
    cursor = withModelSelection (pkgs.writeTextDir "SKILL.md" (modelSelectionSkill "cursor"));
    opencode = withModelSelection (modelSelectionSkill "opencode");
  };
  # Multi-round loops require explicit invocation in both Codex and Cursor.
  # Both harnesses can consume the same directory with their own metadata.
  explicitSkills = lib.genAttrs ["arena-loop" "simplification-loop"] (name:
    pkgs.runCommandLocal "explicit-skill-${name}" {} ''
      mkdir -p "$out"
      cp -R ${sharedSkillSources.${name}}/. "$out/"
      if [ -e "$out/agents/openai.yaml" ]; then
        echo "${name} already provides agents/openai.yaml; merge its policy explicitly" >&2
        exit 1
      fi
      mkdir -p "$out/agents"
      cp ${codexNoImplicitInvocationPolicy} "$out/agents/openai.yaml"
      chmod u+w "$out/SKILL.md"
      sed -i '1a disable-model-invocation: true' "$out/SKILL.md"
    '');
  codexSkillsDir =
    if config.home.preferXdgDirectories
    then lib.removePrefix "${config.home.homeDirectory}/" "${config.xdg.configHome}/codex/skills"
    else ".codex/skills";
  # The skill option inspects directory paths during evaluation. home.file can
  # link these complete build outputs without realizing them while evaluating.
  codexSkillFiles = lib.mapAttrs' (name: source:
    lib.nameValuePair "${codexSkillsDir}/${name}" {
      inherit source;
    })
  explicitSkills;
in {
  config = lib.mkMerge [
    (lib.mkIf cursorViaT3Enabled (import ./cursor.nix {
      inherit config lib pkgs;
      skills = skillSourcesByHarness.cursor // explicitSkills;
    }))
    (lib.mkIf config.programs.codex.enable {
      home.file =
        codexSkillFiles
        // {
          ".codex/AGENTS.md" = {
            force = true;
            source = ../context.md;
          };
        };
      programs.codex.skills = removeAttrs skillSourcesByHarness.codex (builtins.attrNames explicitSkills);
    })
    (lib.mkIf config.programs.opencode.enable {
      programs.opencode.skills = skillSourcesByHarness.opencode;
      xdg.configFile."opencode/AGENTS.md".source = ../context.md;
    })
  ];
}
