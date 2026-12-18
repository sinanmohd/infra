{ config, ... }:
let
  user = config.global.userdata.name;
in
{
  boot.initrd = {
    network = {
      enable = true;
      ssh = {
        enable = true;
        # NOTE: go straight to the luks prompt on login
        authorizedKeys = map (
          key: ''command="systemctl default" ${key}''
        ) config.users.users.${user}.openssh.authorizedKeys.keys;
        # NOTE: clients complain about the initrd host key if we use 22
        port = 2222;
        # NOTE: must be exist before build, pass it to nixos-anywhere with
        # --extra-files on install
        hostKeys = [ "/etc/secrets/initrd/ssh_host_ed25519_key" ];
      };
    };

    systemd.network.networks."10-wan" = config.systemd.network.networks."10-wan";
  };
}
