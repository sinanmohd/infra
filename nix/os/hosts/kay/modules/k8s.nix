{ config, ... }:
let
  lanInterface = "lan";
  lanHost = "192.168.43.1";
  lanHost6 = "fd12:b0d8:43::1";
in
{
  imports = [
    ../../../modules/k8s
  ];

  sinan.certToolkit.dir = "nix/os/hosts/kay/certs";

  sinan.k8s = {
    enable = true;
    ipv6.enable = true;
    cilium = {
      loadBalancer = {
        interface = lanInterface;
        # NOTE: dhcp stops at .191, see router.nix
        pools.default.blocks = [
          {
            cidr = "192.168.43.192/26";
          }
          {
            cidr = "2001:470:ee65:ffff::/112";
          }
        ];
      };
      # NOTE: the subnet router hands LoadBalancer traffic in on
      # tailscale0, only cilium's ebpf there turns the ip into a pod
      values.devices = [
        lanInterface
        config.services.tailscale.interfaceName
      ];
    };
  };

  services.kubernetes = {
    roles = [
      "master"
      "node"
    ];
    apiserver.advertiseAddress = lanHost;
    kubelet.nodeIp = "${lanHost},${lanHost6}";
  };
}
