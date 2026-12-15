# Shared by direct LiteLLM clients and CLIProxyAPI's corporate discovery.
# These values enter the Nix store. Only refer to the key by name or path.
homeDirectory: {
  baseUrl = "https://ai-proxy.infra.corp.arista.io";
  apiKeyEnv = "LITELLM_API_KEY";
  keyFile = "${homeDirectory}/.config/ai-keys/litellm";
  headers = {};
  routeOverrides = {
    responses = [];
    chat = [];
  };
  defaults = {
    input = ["text"];
    context = 128000;
    output = 16384;
  };
}
