let
  lbInterface = "lb";
  lbPeerInterface = "lb-peer";
  lbHost = "192.168.44.1";
  lbPrefix = 24;
  lbHost6 = "fd12:b0d8:44::1";
  lbPrefix6 = 64;
in
{
  boot.kernel.sysctl = {
    # NOTE: lb-peer answers arp for the pool on behalf of lb, the requests
    # come from our own lb ip, which the kernel drops by default. rp_filter
    # fails on an interface without an ip, so turn it off as well
    "net.ipv4.conf.${lbPeerInterface}.accept_local" = 1;
    "net.ipv4.conf.${lbPeerInterface}.rp_filter" = 0;
    # NOTE: after the dnat, early demux attaches the socket envoy holds for
    # the connection to the packet, and the kernel drops forwarded packets
    # that have one. Without this only the syn gets through
    "net.ipv4.tcp_early_demux" = 0;
  };

  systemd.network = {
    # NOTE: the public ipv4 is dnat'd to the LoadBalancers, but that happens
    # after cilium has already looked at the packet on wan. With a veth the
    # packet goes out of lb and comes back in on lb-peer, where cilium sees
    # it again. A dummy would just drop it
    netdevs."20-${lbInterface}" = {
      netdevConfig = {
        Kind = "veth";
        Name = lbInterface;
      };
      peerConfig.Name = lbPeerInterface;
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

      # NOTE: no ip of its own, it answers arp for the pool so the packets
      # sent out of lb end up here
      "40-${lbPeerInterface}" = {
        matchConfig.Name = lbPeerInterface;
        networkConfig = {
          IPv4ProxyARP = true;
          LinkLocalAddressing = "no";
          IPv6AcceptRA = false;
        };
        linkConfig.RequiredForOnline = "no";
      };
    };
  };
}
