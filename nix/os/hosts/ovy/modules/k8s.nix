{ config, pkgs, ... }:
let
  k8sCfg = config.sinan.k8s;
  authConfig = pkgs.writeText "authentication-config.json" (
    builtins.toJSON {
      apiVersion = "apiserver.config.k8s.io/v1";
      kind = "AuthenticationConfiguration";
      jwt = [
        {
          issuer = {
            url = "https://auth.sinanmohd.com/realms/core";
            audiences = [ "kubernetes" ];
          };
          claimMappings = {
            username = {
              claim = "preferred_username";
              prefix = "oidc:";
            };
            groups = {
              claim = "groups";
              prefix = "oidc:";
            };
          };
        }
      ];
    }
  );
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
      linstor.enable = true;
      cilium = {
        loadBalancer = {
          interface = wanInterface;
          pools = {
            private = {
              blocks = [
                {
                  cidr = "192.168.44.192/26";
                }
                {
                  cidr = "fd12:b0d8:44::ffff:0/112";
                }
              ];
              serviceSelector.matchLabels.lb-pool = "private";
            };
            public = {
              blocks = [
                {
                  cidr = "51.83.237.125/32";
                }
                {
                  cidr = "2001:41d0:602:347d::ffff:0/112";
                }
              ];
              serviceSelector.matchLabels.lb-pool = "public";
            };
          };
        };
        values.devices = [
          wanInterface
          lbInterface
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
          version = "10.20.14";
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
    apiserver = {
      advertiseAddress = lbHost;
      extraOpts = "--authentication-config=${authConfig}";
    };
    controllerManager.extraOpts = "--terminated-pod-gc-threshold=8";
    addonManager.bootstrapAddons = {
      oidc-addon-manager-cr = {
        apiVersion = "rbac.authorization.k8s.io/v1";
        kind = "ClusterRole";
        metadata.name = "system:kube-addon-manager:oidc";
        rules = [
          {
            apiGroups = [ "rbac.authorization.k8s.io" ];
            resources = [ "clusterrolebindings" ];
            verbs = [
              "get"
              "list"
              "watch"
              "create"
              "update"
              "patch"
              "delete"
            ];
          }
          {
            apiGroups = [ "rbac.authorization.k8s.io" ];
            resources = [ "clusterroles" ];
            resourceNames = [ "cluster-admin" ];
            verbs = [ "bind" ];
          }
        ];
      };
      oidc-addon-manager-crb = {
        apiVersion = "rbac.authorization.k8s.io/v1";
        kind = "ClusterRoleBinding";
        metadata.name = "system:kube-addon-manager:oidc";
        roleRef = {
          apiGroup = "rbac.authorization.k8s.io";
          kind = "ClusterRole";
          name = "system:kube-addon-manager:oidc";
        };
        subjects = [
          {
            kind = "User";
            name = "system:kube-addon-manager";
          }
        ];
      };
    };
    addonManager.addons.oidc-cluster-admin = {
      apiVersion = "rbac.authorization.k8s.io/v1";
      kind = "ClusterRoleBinding";
      metadata = {
        name = "oidc-cluster-admin";
        labels."addonmanager.kubernetes.io/mode" = "Reconcile";
      };
      roleRef = {
        apiGroup = "rbac.authorization.k8s.io";
        kind = "ClusterRole";
        name = "cluster-admin";
      };
      subjects = [
        {
          apiGroup = "rbac.authorization.k8s.io";
          kind = "Group";
          name = "oidc:cluster-admin";
        }
      ];
    };
    kubelet.nodeIp = "${lbHost},${lbHost6}";
  };

  systemd.network = {
    netdevs."20-${lbInterface}".netdevConfig = {
      Kind = "dummy";
      Name = lbInterface;
    };
    networks."40-${lbInterface}" = {
      matchConfig.Name = lbInterface;
      networkConfig.Address = [
        "${lbHost}/24"
        "${lbHost6}/64"
      ];
    };
  };

  # NOTE: only pod -> node, single node
  # - 3366(3367 with tls) linstor satellite, linstor-controller/linstor-controller dials it
  # - 4240 cilium health, cilium/cilium-agent probes the nodes
  # - 4244 hubble, hubble-relay/hubble-relay pulls flows from it
  # - 6443 apiserver, pods dial and cilium translates it to node ip
  # - 10250 kubelet, metrics-server/metrics-server dials it for metrics
  # - 9100 node exporter, monitoring/vmagent scrapes it
  # - 2381 etcd metrics, monitoring/vmagent scrapes it
  # - 9942 drbd-reactor on the linstor satellite, monitoring/vmagent scrapes it
  # - 9962, 9963, 9964, 9965 cilium agent, operator, envoy and hubble metrics,
  #   monitoring/vmagent scrapes them
  # - 10257 controller manager, monitoring/vmagent scrapes its metrics
  # - 10259 scheduler, monitoring/vmagent scrapes its metrics
  networking.firewall.extraInputRules = ''
    iifname { "lxc*", "cilium_*" } \
      ip saddr ${k8sCfg.ipv4.podCidr} \
      tcp dport { 2381, 3366, 3367, 4240, 4244, 6443, 9100, 9942, 9962, 9963, 9964, 9965, 10250, 10257, 10259 } \
      accept
    iifname { "lxc*", "cilium_*" } \
      ip6 saddr ${k8sCfg.ipv6.podCidr} \
      tcp dport { 2381, 3366, 3367, 4240, 4244, 6443, 9100, 9942, 9962, 9963, 9964, 9965, 10250, 10257, 10259 } \
      accept
  '';
}
