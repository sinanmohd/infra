let
  lbInterface = "lb";
  lbHost = "192.168.44.1";
  lbPrefix = 24;
  lbHost6 = "fd12:b0d8:44::1";
  lbPrefix6 = 64;
in
{
  systemd.network = {
    netdevs."20-${lbInterface}".netdevConfig = {
      Kind = "dummy";
      Name = lbInterface;
    };

    networks = {
      "10-wan" = {
        matchConfig.Name = "enp4s0f0";
        networkConfig = {
          DHCP = "ipv4";
          Address = "2001:41d0:602:347d::/64";
        };
        routes = [
          {
            Gateway = "2001:41d0:602:34ff:ff:ff:ff:ff";
            GatewayOnLink = true;
          }
        ];
      };

      "40-${lbInterface}" = {
        matchConfig.Name = lbInterface;
        networkConfig.Address = [
          "${lbHost}/${toString lbPrefix}"
          "${lbHost6}/${toString lbPrefix6}"
        ];
      };
    };
  };
}
