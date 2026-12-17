# Desktop-only SSH deploy keys for GitHub and SourceHut.
{config, ...}: let
  keyPair = name: {
    "${name}" = {
      file = "${config.my.secretsPath}/ssh/${name}.age";
      path = "${config.home.homeDirectory}/.ssh/${name}";
      mode = "0600";
    };
    "${name}-pub" = {
      file = "${config.my.secretsPath}/ssh/${name}-pub.age";
      path = "${config.home.homeDirectory}/.ssh/${name}.pub";
      mode = "0644";
    };
  };
in {
  age.secrets = keyPair "github-deploy" // keyPair "srht-deploy";
}
