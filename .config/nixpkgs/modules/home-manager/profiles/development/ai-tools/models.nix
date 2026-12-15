provider: let
  personal = {
    coordinator = "gpt-6.3-astra";
    subagent = "gpt-6-luna";
  };
  # LiteLLM exposes bare model IDs. CLIProxyAPI prefixes the same upstream.
  prefix =
    if provider == "cli_proxy_api"
    then "ai-proxy/"
    else "";
  work = {
    # The corporate catalog does not yet offer Astra.
    coordinator = prefix + "gpt-6.2-sol";
    subagent = prefix + personal.subagent;
  };
  default =
    if provider == "litellm"
    then work
    else personal;
in {
  inherit personal work;
  inherit (default) coordinator subagent;
  reasoningEffort = "high";
  cursor = {
    coordinator = "claude-opus-5-5";
    subagent = "claude-haiku-5-5";
  };
}
