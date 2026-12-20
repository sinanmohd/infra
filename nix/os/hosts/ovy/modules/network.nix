{
  systemd.network.networks."10-wan" = {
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
}
