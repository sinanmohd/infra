{ config, ... }:
let
  k8sCfg = config.sinan.k8s;
  wanInterface = "eno1";
  lbInterface = "lb";
  lbPeerInterface = "lb-peer";
  lbHost = "192.168.44.1";
  lbHost6 = "fd12:b0d8:44::1";
  gatewayHost = "192.168.44.192";
in
{
  imports = [
    ../../../modules/k8s
  ];

  sinan = {
    k8s = {
      enable = true;
      ipv6.enable = true;
      linstor.enable = true;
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
          lbPeerInterface
        ];
      };
      bootstrap.charts = {
        gateway-system = {
          path = ../../../../../charts/gateway-system;
          dependsOn = [
            "cert-manager-resources"
          ];
          valuesFiles = [
            ../../../../../charts/gateway-system/values.cilium.yaml
            ../../../../../values/gateway-system/values.sinan.yaml
          ];
        };
        cert-manager = {
          repo = "https://charts.jetstack.io";
          # renovate: datasource=helm depName=cert-manager registryUrl=https://charts.jetstack.io
          version = "v1.22.0";
          valuesFiles = [
            ../../../../../values/cert-manager/values.yaml
          ];
        };
        cert-manager-resources = {
          repo = "https://bedag.github.io/helm-charts/";
          chart = "raw";
          # renovate: datasource=helm depName=raw registryUrl=https://bedag.github.io/helm-charts/
          version = "2.0.2";
          namespace = "cert-manager";
          dependsOn = [
            "cert-manager"
          ];
          valuesFiles = [
            ../../../../../values/cert-manager-resources/values.sinan.yaml
            config.sops.secrets."cert-manager-resources/values".path
          ];
        };
        argocd = {
          repo = "https://argoproj.github.io/argo-helm";
          chart = "argo-cd";
          # renovate: datasource=helm depName=argo-cd registryUrl=https://argoproj.github.io/argo-helm
          version = "10.20.12";
          dependsOn = [
            "cert-manager"
          ];
          valuesFiles = [
            ../../../../../values/argocd/values.yaml
            ../../../../../values/argocd/values.sinan.yaml
            config.sops.secrets."argocd/values".path
          ];
        };
      };
      bootstrap.manifestFiles = [
        ../../../../../apps/bootstrap.yaml
      ];
    };

    certToolkit.dir = "nix/os/hosts/ovy/certs";
  };
  sops.secrets = {
    "argocd/values" = {
      sopsFile = ../../../../../values/argocd/secrets.sinan.yaml;
      format = "yaml";
      key = "";
    };
    "cert-manager-resources/values" = {
      sopsFile = ../../../../../values/cert-manager-resources/secrets.sinan.yaml;
      format = "yaml";
      key = "";
    };
  };

  services.kubernetes = {
    roles = [
      "master"
      "node"
    ];
    apiserver.advertiseAddress = lbHost;
    kubelet.nodeIp = "${lbHost},${lbHost6}";
  };

  networking = {
    nat = {
      enable = true;
      externalInterface = wanInterface;
      forwardPorts = [
        {
          sourcePort = 80;
          destination = "${gatewayHost}:80";
          proto = "tcp";
        }
        {
          sourcePort = 443;
          destination = "${gatewayHost}:443";
          proto = "tcp";
        }
        {
          sourcePort = 3478;
          destination = "${gatewayHost}:3478";
          proto = "udp";
        }
      ];
    };
    # NOTE: the gateway's listeners, dnat'd from the public ipv4
    # - 80 http, gateway-system/gateway-system-public serves it
    # - 443 https, gateway-system/gateway-system-public serves it
    # - 3478 stun, netbird/netbird-relay serves it through the udp listener
    firewall.interfaces.${wanInterface} = {
      allowedTCPPorts = [
        80
        443
      ];
      allowedUDPPorts = [ 3478 ];
    };
  };

  # NOTE: only pod -> node, single node
  # - 3366(3367 with tls) linstor satellite, linstor-controller/linstor-controller dials it
  # - 4240 cilium health, cilium/cilium-agent probes the nodes
  # - 4244 hubble, hubble-relay/hubble-relay pulls flows from it
  # - 6443 apiserver, pods dial and cilium translates it to node ip
  # - 10250 kubelet, metrics-server/metrics-server dials it for metrics
  networking.firewall.extraInputRules = ''
    iifname { "lxc*", "cilium_*" } \
      ip saddr ${k8sCfg.ipv4.podCidr} \
      tcp dport { 3366, 3367, 4240, 4244, 6443, 10250 } \
      accept
    iifname { "lxc*", "cilium_*" } \
      ip6 saddr ${k8sCfg.ipv6.podCidr} \
      tcp dport { 3366, 3367, 4240, 4244, 6443, 10250 } \
      accept
  '';
}
