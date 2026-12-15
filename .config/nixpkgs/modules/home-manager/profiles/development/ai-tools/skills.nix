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
  # Each section starts with a blank line so an empty guidance string leaves
  # the template's trailing newline intact.
  section = text: "\n" + text;
  # Only work machines enable the corporate AI proxy alongside CLIProxyAPI.
  routesGuidance = section ''
    ## Routes

    On CLIProxyAPI, IDs containing `ai-proxy/` are corporate; others are
    personal subscriptions, for personal tasks only. A subagent matches its
    parent's route, but work never runs on a personal subscription. Check the
    session's actual model, not the configured default.
  '';
  liteLLMGuidance = section ''
    ## Provider

    LiteLLM is the default model provider for this work profile.
  '';
  cursorGuidance = section ''
    ## Cursor

    Use Cursor for work tasks only. If the available tools cannot select the
    requested delegate model, ask once per session how to delegate.
  '';
  cursorViaT3Guidance = lib.optionalString cursorViaT3Enabled (section ''
    ## Cursor via T3

    When delegating to Cursor and the T3 delegation tools are available,
    use `delegate_task` on the `cursor` instance with IDs and options from
    `orchestrator_capabilities`: Haiku with `thinking: true` and
    `reasoning_effort: high`, Opus with `effort: high`.
  '');
  opencodeCursorGuidance = lib.optionalString config.my.opencode.cursorEnabled (section ''
    ## Cursor in OpenCode

    Cursor is an additional provider for work tasks only. On a Cursor route,
    prefer `cursor/${models.cursor.subagent}` for ordinary subagents and
    `cursor/${models.cursor.coordinator}` for new coordinators. Confirm model
    IDs and exact variant labels with OpenCode's models tool. When the user
    explicitly asks for a model or variant, use `provider/model#variant` with
    OpenCode's `subagent` tool if available. Cursor's native Task bridge does
    not pass through model or effort overrides.
  '');
  modelSelectionSkill = {
    guidance,
    roles,
  }:
    builtins.replaceStrings
    ["@profile@" "@subagent-model@" "@coordinator-model@" "@reasoning-effort@" "@provider-guidance@\n"]
    [config.my.aiTools.profile roles.subagent roles.coordinator models.reasoningEffort guidance]
    (builtins.readFile ../ai-skills/model-selection/SKILL.md);
  # OpenCode and Pi list models under their provider ID; Codex does not.
  harnessSkill = providerPrefix: extraGuidance:
    modelSelectionSkill {
      guidance =
        lib.optionalString (models.routePrefix != "") routesGuidance
        + lib.optionalString (provider == "litellm") liteLLMGuidance
        + cursorViaT3Guidance
        + extraGuidance;
      roles = {
        coordinator = providerPrefix + models.coordinator;
        subagent = providerPrefix + models.subagent;
      };
    };
  providerPrefix =
    if provider == "cli-proxy-api"
    then "cli_proxy_api/"
    else "${provider}/";
  cursorModelSelectionSkill = modelSelectionSkill {
    guidance = cursorGuidance + cursorViaT3Guidance;
    roles = models.cursor;
  };
  codexModelSelectionSkill = harnessSkill "" "";
  opencodeModelSelectionSkill = harnessSkill providerPrefix opencodeCursorGuidance;
  piModelSelectionSkill = harnessSkill providerPrefix "";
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
    codex = withModelSelection codexModelSelectionSkill;
    cursor = withModelSelection (pkgs.writeTextDir "SKILL.md" cursorModelSelectionSkill);
    opencode = withModelSelection opencodeModelSelectionSkill;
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
  piSkillFiles =
    lib.mapAttrs' (
      name: source:
        lib.nameValuePair ".pi/agent/skills/${name}" {
          inherit source;
        }
    )
    (sharedSkillSources // {model-selection = pkgs.writeTextDir "SKILL.md" piModelSelectionSkill;});
in {
  config = {
    my.cursor.skills = lib.mkIf config.my.cursor.enable (skillSourcesByHarness.cursor // explicitSkills);
    home.file = lib.mkMerge [
      (lib.mkIf config.my.pi.enable ({".pi/agent/AGENTS.md".source = ../context.md;} // piSkillFiles))
      (lib.mkIf config.programs.codex.enable codexSkillFiles)
      {
        ".codex/AGENTS.md" = {
          force = true;
          source = ../context.md;
        };
      }
    ];
    programs.opencode.skills = skillSourcesByHarness.opencode;
    programs.codex.skills = removeAttrs skillSourcesByHarness.codex (builtins.attrNames explicitSkills);
    xdg.configFile."opencode/AGENTS.md".source = ../context.md;
  };
}
