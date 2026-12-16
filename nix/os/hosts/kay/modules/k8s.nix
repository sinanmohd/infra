{ ... }:
let
  lanInterface = "lan";
  lanHost = "192.168.43.1";
in
{
  imports = [
    ../../../modules/k8s
  ];

  sinan.k8s = {
    enable = true;
    cilium.loadBalancer = {
      interface = lanInterface;
      # NOTE: dhcp stops at .191, see router.nix
      blocks = [
        {
          cidr = "192.168.43.192/26";
        }
      ];
    };
  };

  services.kubernetes = {
    roles = [
      "master"
      "node"
    ];
    apiserver.advertiseAddress = lanHost;
    kubelet.nodeIp = lanHost;
  };
}
