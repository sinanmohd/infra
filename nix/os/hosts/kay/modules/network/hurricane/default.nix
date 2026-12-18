{
  config,
  pkgs,
  lib,
  ...
}:

let
  iface = "hurricane";
  remote = "216.218.221.42";

  clinet = "2001:470:35:72a::2";
  server = "2001:470:35:72a::1";

  prefix64 = "2001:470:36:72a::/64";
  prefix48 = "2001:470:ee65::/48";

  makeAddr =
    prefix: host:
    let
      split = lib.strings.splitString "/" prefix;
    in
    "${lib.head split}${host}/${lib.last split}";
in
{
  systemd.network = {
    config.routeTables.${iface} = 200;

    netdevs."20-${iface}" = {
      netdevConfig = {
        Kind = "sit";
        Name = iface;
        MTUBytes = 1472; # 1492(ppp0) - 20
      };
      tunnelConfig = {
        Remote = remote;
        TTL = 225;
        Independent = true;
      };
    };

    networks."40-${iface}" = {
      matchConfig.Name = iface;
      networkConfig.Address = [
        "${clinet}/64"
        (makeAddr prefix64 "1")
        (makeAddr prefix48 "1")
        (makeAddr prefix48 "1337")
      ];
      routes = [
        {
          Gateway = server;
          Table = iface;
        }
      ];
      routingPolicyRules = [
        {
          From = "${clinet}/64";
          Table = iface;
        }
        {
          From = prefix64;
          Table = iface;
        }
        {
          From = prefix48;
          Table = iface;
        }
      ];
    };
  };

  networking.firewall.extraInputRules = ''
    ip saddr ${remote} meta l4proto ipv6 accept comment "6in4 from ${iface}"
  '';

  sops.secrets = {
    "hurricane/username".sopsFile = ./secrets.yaml;
    "hurricane/update_key".sopsFile = ./secrets.yaml;
    "hurricane/tunnel_id".sopsFile = ./secrets.yaml;
  };

  services.pppd.script."01-${iface}" = {
    runtimeInputs = with pkgs; [
      curl
      coreutils
      iproute2
      iputils
    ];
    text = ''
      wan_ip="$4"
      username="$(cat ${config.sops.secrets."hurricane/username".path})"
      update_key="$(cat ${config.sops.secrets."hurricane/update_key".path})"
      tunnel_id="$(cat ${config.sops.secrets."hurricane/tunnel_id".path})"

      auth_url="https://$username:$update_key@ipv4.tunnelbroker.net/nic/update?hostname=$tunnel_id"
      until curl --silent "$auth_url"; do
          sleep 1
      done

      while [ ! -e /sys/class/net/${iface} ]; do
          sleep 1 # make sure ${iface} is up
      done

      ip tunnel change ${iface} local "$wan_ip" mode sit
    '';
  };
}
