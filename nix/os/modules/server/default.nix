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

  # NOTE: deploy-rs logs in as root, so activation needs no sudo
  services.openssh.settings.PermitRootLogin = "prohibit-password";
  users.users.root.openssh.authorizedKeys.keys =
    config.users.users.${user}.openssh.authorizedKeys.keys;
}
