{
  config,
  lib,
  pkgs,
  ...
}: let
  # The hooks iterate folder_tags in order and look up each folder by tag.
  taggedFolders = mappings:
    builtins.listToAttrs mappings // {folder_tags = lib.catAttrs "name" mappings;};
  tag = lib.nameValuePair;
  notmuchAccounts = {
    personal.other_email = [config.accounts.email.accounts.tommoa.address "tommoa@ucc.asn.au"];
    shared = taggedFolders [(tag "rsvp" "RSVP")];
    tommoa = {
      archive = "Archive";
      sent = "Sent Messages";
    };
    work =
      {
        other_email = ["toma@aristanetworks.com"];
        archive = "Work";
      }
      // taggedFolders [
        (tag "escalation" "Escalation")
        (tag "review" "Reviews")
        (tag "review-archive" "archived-reviews")
        (tag "package" "Packages")
        (tag "package-archive" "archived-packages")
        (tag "ci" "Builds")
        (tag "ci-archive" "archived-builds")
        (tag "indus-release" "indus-release")
        (tag "quinn-release" "quinn-release")
        (tag "seine-release" "seine-release")
        (tag "design-reviews" "Design Reviews")
      ];
  };

  toIni = lib.generators.toINI {
    mkKeyValue = lib.generators.mkKeyValueDefault {
      mkValueString = value:
        if builtins.isList value
        then lib.concatStringsSep ";" value
        else lib.generators.mkValueStringDefault {} value;
    } "=";
  };

  # aerc treats a profile matching a directory in the current working directory
  # (for example, ~/work) as a deprecated database path.
  profileName = accountName: "mail-${accountName}";
  profileConfig = accountName: ".config/notmuch/${profileName accountName}/config";
  mkNotmuchConfig = accountName: settings: let
    account = config.accounts.email.accounts.${accountName};
  in
    toIni {
      database = {
        path = account.maildir.absPath;
        hook_dir = ".config/notmuch/runtime-hooks";
      };

      user =
        {
          name = account.realName;
          primary_email = account.address;
          inherit (account.folders) inbox trash;
        }
        // lib.optionalAttrs (account.flavor == "gmail.com") {
          type = "gmail";
          archive = "[Gmail]/All Mail";
          sent = "[Gmail]/Sent Mail";
        }
        // settings;

      new = {
        # Folder membership is assigned in post-new. Until that completes,
        # pre-new must not interpret indexing defaults as local routing edits.
        tags = ["unread" "new"];
        ignore = [
          ".mbsyncstate"
          ".uidvalidity"
          ".mbsyncstate.lock"
          ".mbsyncstate.journal"
          ".mbsyncstate.new"
        ];
      };

      search.exclude_tags = ["deleted" "spam"];
    };
in {
  # notmuch-addrlookup prefers NOTMUCH_CONFIG over --config, so set it for
  # each account even when aerc inherits a different database from the shell.
  accounts.email.accounts =
    lib.mapAttrs (accountName: _: {
      aerc.extraAccounts.source = "notmuch://${profileName accountName}";
      aerc.extraAccounts.address-book-cmd = lib.concatStringsSep " " [
        (lib.getExe' pkgs.coreutils "env")
        ''NOTMUCH_CONFIG="${config.home.homeDirectory}/${profileConfig accountName}"''
        (lib.getExe pkgs.notmuch-addrlookup)
        "--format=aerc -- %s"
      ];
    })
    notmuchAccounts;

  home.file = lib.mapAttrs' (accountName: settings:
    lib.nameValuePair (profileConfig accountName) {
      text = mkNotmuchConfig accountName settings;
    })
  notmuchAccounts;
}
