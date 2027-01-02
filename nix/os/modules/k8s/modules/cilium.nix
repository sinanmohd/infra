{
  config,
  lib,
  pkgs,
  libSinan,
  pkgsSinan,
  ...
}:
let
  cfg = config.sinan.k8s.cilium;
  k8sCfg = config.services.kubernetes;
  kubeVipCfg = config.sinan.k8s.kubeVip;
  hasPrometheusOperatorCrds = config.sinan.k8s.prometheusOperatorCrds.enable;
  isSingleNode = lib.elem "master" k8sCfg.roles && lib.length config.sinan.k8s.etcdMembers == 1;
  isNativeRouting = cfg.values.routingMode or null == "native";

  # NOTE: the kubelet empties /opt/cni/bin on every start and only links its cni
  # packages back, so cilium-cni comes from the agent image as a package instead
  # of being copied there by the agent
  ciliumCni = pkgs.runCommand "cilium-cni-${pkgsSinan.pins.ciliumImages.cilium.imageTag}" { } ''
    tar --extract --file ${pkgsSinan.pins.ciliumImages.cilium}
    for layer in $(find . -name '*.tar'); do
      tar --extract --file "$layer" opt/cni/bin/cilium-cni 2> /dev/null || true
    done
    install -D --mode 555 opt/cni/bin/cilium-cni "$out/bin/cilium-cni"
  '';

  # NOTE: the chart refers to images by digest unless told not to, seeded images
  # lose the digest of the registry
  imageValues = image: libSinan.ociImageValues image // { useDigest = false; };

  values = {
    kubeProxyReplacement = true;
    bpf.masquerade = true;
    ipam.mode = "kubernetes";
    rollOutCiliumPods = true;
    image = imageValues pkgsSinan.pins.ciliumImages.cilium;
    l2announcements.enabled = true;

    # NOTE: without kube-proxy the kubernetes service ip only works once the
    # agent runs, so it needs the apiserver directly
    # NOTE: not networking.hostName, every master applies this chart and would
    # point the whole cluster at itself, so the masters keep overwriting each
    # other and rolling the agents. The first etcd member is the same on every
    # master
    k8sServiceHost =
      if kubeVipCfg.enable then kubeVipCfg.address else lib.head config.sinan.k8s.etcdMembers;
    k8sServicePort = toString k8sCfg.apiserver.securePort;

    # NOTE: the cni config and binary come from the kubelet, see ciliumCni var
    cni = {
      install = false;
      customConf = true;
    };

    operator = {
      image = imageValues pkgsSinan.pins.ciliumImages.operator // {
        repository = "quay.io/cilium/operator";
        suffix = "";
      };
      prometheus = {
        metricsService = true;
        serviceMonitor.enabled = hasPrometheusOperatorCrds;
      };
      dashboards.enabled = true;
    }
    // lib.optionalAttrs isSingleNode {
      replicas = 1;
    };

    envoy.image = imageValues pkgsSinan.pins.ciliumImages.envoy;
    envoy.prometheus.serviceMonitor.enabled = hasPrometheusOperatorCrds;
    gatewayAPI = {
      gatewayClass.create = "true";
      enableAlpn = true;
      # TODO: enabled by default now, change this if istio gets involved
      enabled = config.sinan.k8s.gatewayCrds.enable;
    };

    certgen.image = imageValues pkgsSinan.pins.ciliumImages.certgen;
    hubble = {
      relay = {
        enabled = true;
        image = imageValues pkgsSinan.pins.ciliumImages.hubbleRelay;
      };
      ui = {
        enabled = true;
        frontend.image = imageValues pkgsSinan.pins.ciliumImages.hubbleUi;
        backend.image = imageValues pkgsSinan.pins.ciliumImages.hubbleUiBackend;
      };
      # WARN: the helm method would render the private keys into /nix/store
      tls.auto.method = "cronJob";
      # NOTE: the namespace labels are what the hubble dashboards filter on, ips
      # and dns queries are left out to keep cardinality down
      metrics = {
        enabled = [
          "dns:labelsContext=source_namespace,destination_namespace"
          "drop:labelsContext=source_namespace,destination_namespace"
          "tcp:labelsContext=source_namespace,destination_namespace"
          "flow:labelsContext=source_namespace,destination_namespace"
          "icmp:labelsContext=source_namespace,destination_namespace"
          "port-distribution"
          "httpV2:labelsContext=source_namespace,source_workload,destination_namespace,destination_workload,traffic_direction"
        ];
        serviceMonitor.enabled = hasPrometheusOperatorCrds;
        dashboards.enabled = true;
      };
    };

    dashboards.enabled = true;
    prometheus = {
      enabled = true;
      metricsService = true;
      serviceMonitor = {
        enabled = hasPrometheusOperatorCrds;
        # NOTE: rendered at build time, helm cannot see the crds
        trustCRDsExist = true;
      };
    };
  }
  // lib.optionalAttrs config.sinan.k8s.ipv6.enable (
    {
      ipv6.enabled = true;
    }
    // lib.optionalAttrs (cfg.loadBalancer.interface != null) {
      extraConfig = {
        enable-ipv6-ndp = "true";
        ipv6-mcast-device = cfg.loadBalancer.interface;
      };
    }
  );
in
{
  options.sinan.k8s.cilium = {
    values = lib.mkOption {
      type = lib.types.attrsOf lib.types.anything;
      default = { };
      example = {
        operator.replicas = 1;
      };
      description = ''
        Helm values for the Cilium chart, merged over the ones this module
        sets, key by key, so nested settings keep their siblings. Lists
        replace the module's list as a whole.
      '';
    };

    loadBalancer = {
      interface = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "eth0";
        description = ''
          Interface Cilium announces LoadBalancer addresses on, and listens
          for IPv6 NDP multicast on when `sinan.k8s.ipv6.enable` is set.
          When null, all detected devices are used.
        '';
      };

      pools = lib.mkOption {
        type = lib.types.attrsOf (
          lib.types.submodule {
            options = {
              blocks = lib.mkOption {
                type = lib.types.listOf (lib.types.attrsOf lib.types.str);
                example = [
                  {
                    start = "192.168.1.200";
                    stop = "192.168.1.250";
                  }
                  {
                    cidr = "2001:db8::/112";
                  }
                ];
                description = ''
                  IP blocks of the pool, each either `{ cidr = "..."; }` or
                  `{ start = "..."; stop = "..."; }`
                '';
              };
              serviceSelector = lib.mkOption {
                type = lib.types.nullOr (lib.types.attrsOf lib.types.anything);
                default = null;
                example = {
                  matchLabels.lb-pool = "public";
                };
                description = ''
                  Label selector of the Services that may get addresses from
                  the pool, any Service when null
                '';
              };
            };
          }
        );
        default = { };
        example = {
          default.blocks = [
            {
              cidr = "192.168.1.192/26";
            }
          ];
        };
        description = ''
          `CiliumLoadBalancerIPPool`s by name
        '';
      };
    };
  };

  config = lib.mkIf config.sinan.k8s.enable {
    assertions = [
      {
        assertion =
          cfg.loadBalancer.pools != { } && config.sinan.k8s.ipv6.enable -> cfg.loadBalancer.interface != null;
        message = "sinan.k8s.cilium.loadBalancer.interface must be set when sinan.k8s.ipv6.enable and pools are set";
      }
    ];

    sinan.k8s.seedImages = lib.attrValues pkgsSinan.pins.ciliumImages;

    services.kubernetes = {
      addonManager = {
        bootstrapAddons = lib.mkMerge [
          (pkgsSinan.mkChartAddons {
            name = "cilium";
            namespace = "kube-system";
            chart = pkgsSinan.pins.ciliumChart;
            kubeVersion = "v${k8sCfg.package.version}";
            values = lib.recursiveUpdate values cfg.values;
          })
          (lib.mkIf (cfg.loadBalancer.pools != { }) {
            cilium-lb-addon-manager-cr = {
              apiVersion = "rbac.authorization.k8s.io/v1";
              kind = "ClusterRole";
              metadata.name = "system:kube-addon-manager:cilium-lb";
              rules = [
                {
                  apiGroups = [ "cilium.io" ];
                  resources = [
                    "ciliumloadbalancerippools"
                    "ciliuml2announcementpolicies"
                  ];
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
              ];
            };
            cilium-lb-addon-manager-crb = {
              apiVersion = "rbac.authorization.k8s.io/v1";
              kind = "ClusterRoleBinding";
              metadata.name = "system:kube-addon-manager:cilium-lb";
              roleRef = {
                apiGroup = "rbac.authorization.k8s.io";
                kind = "ClusterRole";
                name = "system:kube-addon-manager:cilium-lb";
              };
              subjects = [
                {
                  kind = "User";
                  name = "system:kube-addon-manager";
                }
              ];
            };
          })
        ];
        addons = lib.mkIf (cfg.loadBalancer.pools != { }) (
          lib.mapAttrs' (
            name: pool:
            lib.nameValuePair "cilium-lb-ip-pool-${name}" {
              apiVersion = "cilium.io/v2";
              kind = "CiliumLoadBalancerIPPool";
              metadata = {
                inherit name;
                labels."addonmanager.kubernetes.io/mode" = "Reconcile";
              };
              spec = {
                inherit (pool) blocks;
              }
              // lib.optionalAttrs (pool.serviceSelector != null) {
                inherit (pool) serviceSelector;
              };
            }
          ) cfg.loadBalancer.pools
          // {
            cilium-l2-announcement-policy = {
              apiVersion = "cilium.io/v2alpha1";
              kind = "CiliumL2AnnouncementPolicy";
              metadata = {
                name = "default";
                labels."addonmanager.kubernetes.io/mode" = "Reconcile";
              };
              spec = {
                loadBalancerIPs = true;
              }
              // lib.optionalAttrs (cfg.loadBalancer.interface != null) {
                interfaces = [ "^${lib.escapeRegex cfg.loadBalancer.interface}$" ];
              };
            };
          }
        );
      };

      flannel.enable = false;
      proxy.enable = false;
      # NOTE: the agent and its init containers are privileged
      # TODO: restrict this to cillium only
      apiserver.allowPrivileged = true;

      kubelet = lib.mkIf k8sCfg.kubelet.enable {
        cni = {
          packages = [ ciliumCni ];
          config = [
            {
              cniVersion = "0.3.1";
              name = "cilium";
              type = "cilium-cni";
              enable-debug = false;
            }
          ];
        };
      };
    };

    # NOTE: the kubelet preStart imports every seeded image again on each start,
    # the cilium images take minutes, past the default 90s, and every retry
    # starts the import over
    # TODO: UPSTREAM: only seed images if it's not already seeded
    systemd.services.kubelet.serviceConfig.TimeoutStartSec = lib.mkIf k8sCfg.kubelet.enable (
      lib.mkDefault "10min"
    );

    # NOTE: no rule for the NodePort range, cilium handles NodePorts in ebpf
    sinan.k8s.firewall = lib.mkIf k8sCfg.kubelet.enable {
      # NOTE: node -> node
      # - 4240 cilium health, cilium/cilium-agent probes the other agents
      # - 8472/udp cilium vxlan, pod traffic between the nodes
      nodeToNode = {
        tcpPorts = [ 4240 ];
        udpPorts = lib.optional (!isNativeRouting) 8472;
      };

      # NOTE: pod -> node
      # - 4240 cilium health, cilium/cilium-agent probes the nodes
      # - 4244 hubble, hubble-relay/hubble-relay pulls flows from it
      # - 9962 cilium agent metrics, monitoring/vmagent scrapes it
      # - 9963 cilium operator metrics, monitoring/vmagent scrapes it
      # - 9964 cilium envoy metrics, monitoring/vmagent scrapes it
      # - 9965 hubble metrics, monitoring/vmagent scrapes it
      podToNode.tcpPorts = [
        4240
        4244
        9962
        9963
        9964
        9965
      ];
    };

    # NOTE: cilium marks packets for its l7 proxy (envoy) with 0x200/0xf00.
    # rpfilter drops them since their routing table only has a local route
    # via lo, and input drops them since they are NOTRACK and skip the
    # established rule. Only cilium sets the mark, so this opens no host
    # port
    networking.firewall = lib.mkIf k8sCfg.kubelet.enable {
      extraReversePathFilterRules = ''
        meta mark & 0xf00 == 0x200 accept comment "cilium l7 proxy"
      '';
      extraInputRules = ''
        meta mark & 0xf00 == 0x200 accept comment "cilium l7 proxy"
      '';
    };
  };
}
