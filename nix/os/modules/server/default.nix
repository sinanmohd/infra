{ config, ... }:
let
  user = config.global.userdata.name;
in
{
  imports = [
    ../common
  ];
  home-manager.users.${user}.imports = [
    ../../../home/modules/common
  ];

  # NOTE: deploy-rs logs in as root with a key, so activation needs no sudo.
  # Passwordless sudo is no safer, whoever can activate a system is root
  # anyway, and it turns a compromise of the normal user into root
  services.openssh.settings.PermitRootLogin = "prohibit-password";
  users.users.root.openssh.authorizedKeys.keys =
    config.users.users.${user}.openssh.authorizedKeys.keys;
}
