{ ... }:
let
  wanInterface = "ppp0";

  gponInterface = "enp3s0";
  gponHost = "192.168.38.1";
  gponPrefix = 24;

  lanInterface_1 = "enp11s0f3u2c2";
  lanBridgeInterface = "lan";
  lanPrefix = 24;
  lanHost = "192.168.43.1";
  lanHost6 = "fd12:b0d8:43::1";
  lanPrefix6 = 64;

  # lanWapMac = "40:86:cb:d7:40:49";
  # lanWapIp = "192.168.43.2";
in
{
  systemd.network = {
    enable = true;
    netdevs = {
      "20-${lanBridgeInterface}" = {
        netdevConfig = {
          Kind = "bridge";
          Name = lanBridgeInterface;
        };
      };
    };
    networks = {
      "30-${lanInterface_1}" = {
        matchConfig.Name = lanInterface_1;
        networkConfig.Bridge = lanBridgeInterface;
      };
      "40-${lanBridgeInterface}" = {
        matchConfig.Name = lanBridgeInterface;
        linkConfig.RequiredForOnline = "routable";
        networkConfig = {
          Address = [
            "${lanHost}/${toString lanPrefix}"
            "${lanHost6}/${toString lanPrefix6}"
          ];
          DHCPServer = true;
          IPv6Forwarding = true;
          IPv4Forwarding = true;
        };
        dhcpServerConfig = {
          PoolOffset = 100;
          # NOTE: stop at .191, cilium owns .192/26 for LoadBalancers
          PoolSize = 92;
          DNS = "_server_address";
        };
      };
      "40-${gponInterface}" = {
        matchConfig.Name = gponInterface;
        networkConfig.Address = "${gponHost}/${toString gponPrefix}";
        linkConfig.RequiredForOnline = "routable";
      };
    };
  };
  networking = {
    nat = {
      enable = true;
      externalInterface = wanInterface;
      internalInterfaces = [ lanBridgeInterface ];
    };
    firewall = {
      allowedUDPPorts = [
        53
        67
      ];
      allowedTCPPorts = [ 53 ];
    };

    # NOTE: the nixos firewall has no forward chain unless it filters
    # forwarded traffic, so the clamp gets a table of its own
    nftables.tables.mss-clamp = {
      family = "inet";
      content = ''
        chain forward {
          type filter hook forward priority mangle; policy accept;
          oifname "${wanInterface}" tcp flags syn / syn,rst \
            tcp option maxseg size set rt mtu
        }
      '';
    };
  };

  services.resolved = {
    enable = true;
    settings.Resolve.DNSStubListenerExtra = lanHost;
  };
}
