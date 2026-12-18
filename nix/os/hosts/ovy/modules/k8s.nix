let
  wanInterface = "eno1";
  lbInterface = "lb";
  lbHost = "192.168.44.1";
  lbHost6 = "fd12:b0d8:44::1";
in
{
  imports = [
    ../../../modules/k8s
  ];

  sinan = {
    k8s = {
      enable = true;
      ipv6.enable = true;
      cilium = {
        # NOTE: we only have one public ipv4, so ipv4 LoadBalancers live on
        # lb iface and the public ip gets dnat'd to them. ipv6 ones are public
        # from our /64, ovh looks them up with ndp on wan, so announce there
        loadBalancer = {
          interface = wanInterface;
          blocks = [
            {
              cidr = "192.168.44.192/26";
            }
            {
              cidr = "2001:41d0:602:347d::ffff:0/112";
            }
          ];
        };
        values.devices = [
          wanInterface
          lbInterface
        ];
      };
    };

    certToolkit.dir = "nix/os/hosts/ovy/certs";
  };

  services.kubernetes = {
    roles = [
      "master"
      "node"
    ];
    apiserver.advertiseAddress = lbHost;
    kubelet.nodeIp = "${lbHost},${lbHost6}";
  };
}
