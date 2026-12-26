{ config, lib, ... }:
let
  cfg = config.sinan.users.sopsPassword;
  user = config.global.userdata.name;
  email = config.global.userdata.email;
in
{
  options.sinan.users.sopsPassword.enable =
    lib.mkEnableOption "the user password from sops, needs the sops keys on the machine";

  config = {
    sops.secrets."user/hashed_password" = lib.mkIf cfg.enable {
      sopsFile = ./secrets.yaml;
      neededForUsers = true;
    };

    users.users.${user} = {
      uid = 1000;
      isNormalUser = true;
      description = email;
      extraGroups = [ "wheel" ];

      hashedPasswordFile = lib.mkIf cfg.enable config.sops.secrets."user/hashed_password".path;
      # WARN: without this the account is created locked, passwd and sudo would ask
      # for a password that does not exist. The hash is public in git, so change the
      # password with passwd after the first login
      initialHashedPassword = lib.mkIf (
        !cfg.enable
      ) "$y$j9T$5yekb7UNR3e1bHrPLqH/F.$zVIIDLBY4snxLQcdGCb1aHD2rIhs96fvdvPdNkstFcD";
      openssh.authorizedKeys.keys = [
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJnqxnFFvG1R/ZfP9GjRem3V9GfSK5pM1uEmsQZrMGWX sinan@exy"
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIL8LnyOuPmtKRqAZeHueNN4kfYvpRQVwCivSTq+SZvDU sinan@cez"
      ];
    };
  };
}
