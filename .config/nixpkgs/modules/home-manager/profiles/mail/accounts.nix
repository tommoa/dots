{
  config,
  lib,
  mailRuntime,
  ...
}: let
  common = {
    name,
    config,
    ...
  }: {
    realName = lib.mkDefault "Tom Almeida";
    # Sent is a query, not a physical copy-to destination.
    folders.sent = null;

    mbsync = {
      enable = true;
      create = "both";
      expunge = "both";
    };
    msmtp.enable = true;
    imapnotify = {
      enable = true;
      onNotify = "account=${name} ${mailRuntime}/bin/update-mail";
      # goimapnotify skips certificate verification if this is omitted.
      extraConfig.tlsOptions.rejectUnauthorized = true;
    };

    aerc = {
      enable = true;
      extraAccounts = {
        check-mail-cmd = "account=${name} exec ${mailRuntime}/bin/update-mail";
        check-mail-timeout = "30m";
        source = "notmuch://${config.maildir.absPath}";
        # Drafts need a writable Maildir even when reading through Notmuch.
        maildir-store = config.maildir.absPath;
        query-map = lib.mkDefault "~/.config/aerc/notmuch-map";
        folders-sort = lib.mkDefault "INBOX";
        default = "INBOX";
        outgoing = "msmtp -a ${name}";
      };
    };
  };

  gmail = {name, ...}: {
    imports = [common];

    flavor = "gmail.com";
    passwordCommand = ["${mailRuntime}/bin/oauth2-gmail" name];
    folders.drafts = "[Gmail]/Drafts";
    folders.trash = lib.mkDefault "[Gmail]/Bin";
    mbsync.extraConfig.account.AuthMechs = "XOAUTH2";
    msmtp.extraConfig.auth = "xoauth2";
    imapnotify = {
      boxes = lib.mkBefore ["INBOX" "[Gmail]/Sent Mail"];
      extraConfig.xoauth2 = true;
    };
  };
  selectedGmailFolders = [
    "!*"
    "![Gmail]*"
    "[Gmail]/Drafts"
    "[Gmail]/Sent Mail"
    "[Gmail]/All Mail"
  ];
  gmailAccounts = lib.filterAttrs (_: account: account.flavor == "gmail.com") config.accounts.email.accounts;
in {
  # Only client credentials are shared. Each machine stores its own refresh tokens.
  age.secrets = lib.genAttrs (
    ["tommoa-password"]
    ++ lib.concatMap (name: ["${name}-oauth2-client-id" "${name}-oauth2-client-secret"]) (builtins.attrNames gmailAccounts)
  ) (name: {file = "${config.my.secretsPath}/mail/${name}.age";});

  accounts.email.accounts = {
    personal = {config, ...}: {
      imports = [gmail];

      primary = true;
      address = "tommoa256@gmail.com";
      folders.inbox = "INBOX";
      mbsync.patterns = selectedGmailFolders ++ [config.folders.trash "INBOX"];
    };

    shared = {config, ...}: {
      imports = [gmail];

      address = "emilyandtom.almeida@gmail.com";
      realName = "Emily and Tom Almeida";
      folders.inbox = "Inbox";
      folders.trash = "[Gmail]/Trash";
      mbsync.patterns = selectedGmailFolders ++ [config.folders.trash "INBOX" "RSVP"];
      imapnotify.boxes = ["RSVP"];
      aerc.extraAccounts.query-map = "~/.config/aerc/shared-map";
    };

    work = {config, ...}: {
      imports = [gmail];

      address = "toma@arista.com";
      folders.inbox = "INBOX";
      mbsync = {
        patterns = [
          "*"
          "![Gmail]*"
          "[Gmail]/All Mail"
          "[Gmail]/Drafts"
          "[Gmail]/Sent Mail"
          config.folders.trash
          "!Purge*"
        ];
        # Large uploads can still be draining after mbsync's last socket callback.
        extraConfig.account.Timeout = 120;
      };
      imapnotify.boxes = ["Builds" "Escalation" "Work" "Reviews" "Packages"];
      aerc.extraAccounts = {
        query-map = "~/.config/aerc/work-map";
        folders-sort = "INBOX,Reviews,Escalations,CI,Packages,Archive";
      };
    };

    tommoa = {...}: {
      imports = [common];

      address = "tom@tommoa.me";
      userName = "tommoa256";
      passwordCommand = ["${mailRuntime}/bin/mail-secret" "tommoa-password"];
      imap = {
        host = "imap.mail.me.com";
        port = 993;
      };
      smtp = {
        host = "smtp.mail.me.com";
        port = 587;
        tls.useStartTls = true;
      };
      folders.inbox = "Inbox";
      folders.trash = "Deleted Messages";
      mbsync.extraConfig = {
        account = {
          Timeout = 0;
          AuthMechs = "LOGIN";
        };
        channel.CopyArrivalDate = true;
      };
      imapnotify.boxes = ["INBOX" "Sent Messages"];
    };
  };

  home.file = {
    ".config/aerc/notmuch-map".source = ./config/aerc-notmuch-map;
    ".config/aerc/shared-map".source = ./config/aerc-shared-map;
    ".config/aerc/work-map".source = ./config/aerc-work-map;
  };
}
