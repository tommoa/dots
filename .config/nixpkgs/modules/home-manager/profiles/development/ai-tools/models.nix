# Model choices for every AI harness and the generated model-selection skill.
{
  config,
  lib,
  ...
}: let
  cfg = config.my.models;
  active = cfg.${config.my.aiTools.profile};
  rolesOption = description: defaults:
    lib.mkOption {
      inherit description;
      default = {};
      type = lib.types.submodule {
        options = {
          coordinator = lib.mkOption {
            type = lib.types.str;
            default = defaults.coordinator;
            description = "Model for new sessions, reviews and coordinators";
          };
          subagent = lib.mkOption {
            type = lib.types.str;
            default = defaults.subagent;
            description = "Model for ordinary subagents";
          };
        };
      };
    };
in {
  options.my.models = {
    work = rolesOption "Models used by the work profile" {
      coordinator = "gpt-6.2-sol";
      subagent = "gpt-6-luna";
    };
    personal = rolesOption "Models used by the personal profile" {
      coordinator = "gpt-6.2-sol";
      subagent = "gpt-6-luna";
    };
    cursor = rolesOption "Models from Cursor's own catalog" {
      coordinator = "claude-opus-5-5";
      subagent = "claude-haiku-5-5";
    };
    reasoningEffort = lib.mkOption {
      type = lib.types.str;
      default = "high";
      description = "Reasoning effort for coordinators and subagents";
    };
    routePrefix = lib.mkOption {
      type = lib.types.str;
      default = "";
      description = "Prefix routing the active profile's models through the provider, such as `ai-proxy/` for corporate models via CLIProxyAPI";
    };
    coordinator = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = cfg.routePrefix + active.coordinator;
      defaultText = lib.literalExpression ''config.my.models.routePrefix + config.my.models.''${config.my.aiTools.profile}.coordinator'';
      description = "Routed coordinator model for this machine's profile";
    };
    subagent = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = cfg.routePrefix + active.subagent;
      defaultText = lib.literalExpression ''config.my.models.routePrefix + config.my.models.''${config.my.aiTools.profile}.subagent'';
      description = "Routed subagent model for this machine's profile";
    };
  };
}
