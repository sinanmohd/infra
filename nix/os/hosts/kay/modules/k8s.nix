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
      # NOTE: [AGENT]: the subnet router hands LoadBalancer traffic in on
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

  # NOTE: only pod -> node, single node
  # - 4240 cilium health, cilium/cilium-agent probes the nodes
  # - 4244 hubble, hubble-relay/hubble-relay pulls flows from it
  # - 6443 apiserver, pods dial and cilium translates it to node ip
  # - 10250 kubelet, metrics-server/metrics-server dials it for metrics
  networking.firewall.extraInputRules = ''
    iifname { "lxc*", "cilium_*" } \
      ip saddr ${config.sinan.k8s.ipv4.podCidr} \
      tcp dport { 4240, 4244, 6443, 10250 } \
      accept
    iifname { "lxc*", "cilium_*" } \
      ip6 saddr ${config.sinan.k8s.ipv6.podCidr} \
      tcp dport { 4240, 4244, 6443, 10250 } \
      accept
  '';
}
