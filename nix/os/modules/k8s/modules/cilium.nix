{
  config,
  lib,
  pkgs,
  inputsSinan,
  ...
}:
let
  cfg = config.sinan.k8s.cilium;
  k8sCfg = config.services.kubernetes;
  kubeVipCfg = config.sinan.k8s.kubeVip;
  isSingleNode = lib.elem "master" k8sCfg.roles && lib.length config.sinan.k8s.etcdMembers == 1;

  kubelib = inputsSinan.nix-kube-generators.lib { inherit pkgs; };
  libSinan = inputsSinan.self.lib { inherit pkgs; };

  # NOTE: the image tags and digests below are the ones this chart release
  # pins, bump them together
  # TODO: make bumping this and kube-vip easier, maybe with a script that
  # reads the pins from a file instead of this module
  chart = kubelib.downloadHelmChart {
    repo = "https://helm.cilium.io";
    chart = "cilium";
    # renovate: datasource=helm depName=cilium registryUrl=https://helm.cilium.io
    version = "1.20.6";
    chartHash = "sha256-ZWLY1U7HEFKuehY6Gv8pfehaN0ZPhBX8Rqe+kCwfxKo=";
  };
  images = {
    cilium = libSinan.ociImagePull {
      name = "quay.io/cilium/cilium";
      tag = "v1.20.6";
      digest = "sha256:1c74d06a0214bb81b427a4b1f975834664348aad8519b0a1b070b90a0db6fee7";
      hashes = {
        amd64 = "sha256-m0MQcdDezFn/lsxNIPPB9BYO+06J4wed4yALb4tlUNU=";
        arm64 = "sha256-fvzlwxIsceytfdcqDGoxjUYTsvbdOMuWxHLgI047Qfc=";
      };
    };
    operator = libSinan.ociImagePull {
      name = "quay.io/cilium/operator-generic";
      tag = "v1.20.6";
      digest = "sha256:f921e4fa5085f5b9f4d58778e41abe523c67ddc06903968c28554506fb37ad6c";
      hashes = {
        amd64 = "sha256-Jin7BUmNXpI3ST3s+nUPniVXrvgqQU3NbdJmP+8JXqo=";
        arm64 = "sha256-cJ4VkrRAWpEGtpsKyGMGzz/4mOaiadFDtPjzJunD4O4=";
      };
    };
    hubbleRelay = libSinan.ociImagePull {
      name = "quay.io/cilium/hubble-relay";
      tag = "v1.20.6";
      digest = "sha256:7fbe96cdbc3662a598a8dfb3e547f877822402a108b617d757041d0f1a0166b6";
      hashes = {
        amd64 = "sha256-dIy3Ued0hWLwb5vH7b+GeX8DY1PdY2GM9VZqGtsx8yQ=";
        arm64 = "sha256-GxuRaFfTLkhNcRnEF9OBE+bz7LcUlEOFOVJJ6bZEYlI=";
      };
    };
    hubbleUi = libSinan.ociImagePull {
      name = "quay.io/cilium/hubble-ui";
      tag = "v0.13.7";
      digest = "sha256:1773bca237e3fc3d922b50f6d0e40ef17f8eca3fe5cd1abc6620eef88a640346";
      hashes = {
        amd64 = "sha256-X5xmaLTOwlk6Cyk0/ggRKUEcx+LnTk+U5fhGGhoWdrk=";
        arm64 = "sha256-0O56lTtQIw06O4uykEn/njTKNxhVKOi+xXtIrAqVkRY=";
      };
    };
    hubbleUiBackend = libSinan.ociImagePull {
      name = "quay.io/cilium/hubble-ui-backend";
      tag = "v0.13.7";
      digest = "sha256:e47a10fb74ee01ac6230895dafb2f180558fbfc4ff3cc0409e767ee995525b0f";
      hashes = {
        amd64 = "sha256-CVpVtNys5owMO+5GJPvQmFRhErGfV+cn7UDU6/g8M94=";
        arm64 = "sha256-ANmuaZeVAAlY+q0XEYHfyhaXEIovm9CrWXFnzUa+D1Y=";
      };
    };
    certgen = libSinan.ociImagePull {
      name = "quay.io/cilium/certgen";
      tag = "v0.4.15";
      digest = "sha256:2f3b4dc1b2e16e57622a600922bb21d04f17448b68bae494c0c427f6b38fabf4";
      hashes = {
        amd64 = "sha256-fUal2+dR88FFTs2qc3qFpCVsSoNLiSONufmPYZOJcuY=";
        arm64 = "sha256-j8RkocqG+7Pt/0kWjc19T1DfUXNesoCnFcIMYkHn2I4=";
      };
    };
    envoy = libSinan.ociImagePull {
      name = "quay.io/cilium/cilium-envoy";
      tag = "v1.39.6-1797429936-be3ad306cce229ce1db92133f22896ce20ebaae8";
      digest = "sha256:1e8c95f83ea8b4837790e8277d0cacf585e8dfca29bcb0807967bc1a2c6e8411";
      hashes = {
        amd64 = "sha256-/NhK6ZpCNbVEP1nCk3Ujg8Ih81Lo/9I4B6l5vtR9q0c=";
        arm64 = "sha256-63A9P2tomosjeiqp2mgoz0gFwMu8bDmeYHt/ClKm8po=";
      };
    };
  };

  # NOTE: the kubelet empties /opt/cni/bin on every start and only links its cni
  # packages back, so cilium-cni comes from the agent image as a package instead
  # of being copied there by the agent
  ciliumCni = pkgs.runCommand "cilium-cni-${images.cilium.imageTag}" { } ''
    tar --extract --file ${images.cilium}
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
    ipam.mode = "kubernetes";
    rollOutCiliumPods = true;
    image = imageValues images.cilium;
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
      image = imageValues images.operator // {
        repository = "quay.io/cilium/operator";
        suffix = "";
      };
    }
    // lib.optionalAttrs isSingleNode {
      replicas = 1;
    };

    envoy.image = imageValues images.envoy;
    gatewayAPI = {
      gatewayClass.create = "true";
      enableAlpn = true;
      # TODO: enabled by default now, change this if istio gets involved
      enabled = config.sinan.k8s.gatewayCrds.enable;
    };

    certgen.image = imageValues images.certgen;
    hubble = {
      relay = {
        enabled = true;
        image = imageValues images.hubbleRelay;
      };
      ui = {
        enabled = true;
        frontend.image = imageValues images.hubbleUi;
        backend.image = imageValues images.hubbleUiBackend;
      };
      # NOTE: the helm method would render the private keys into /nix/store
      tls.auto.method = "cronJob";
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

    sinan.k8s.seedImages = lib.attrValues images;

    services.kubernetes = {
      addonManager = {
        bootstrapAddons = lib.mkMerge [
          (libSinan.mkChartAddons {
            name = "cilium";
            namespace = "kube-system";
            inherit chart;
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

    networking.firewall = lib.mkMerge [
      # NOTE: no rule for the NodePort range, cilium handles NodePorts in ebpf
      # 4240: cilium health, cilium-agent on other nodes and pods probes it
      # 4244: hubble, hubble-relay pulls flows from it
      # 8472/udp is cilium vxlan encapsulation between nodes
      (lib.mkIf (config.sinan.k8s.openFirewall && k8sCfg.kubelet.enable) {
        allowedTCPPorts = [
          4240
          4244
        ];
        allowedUDPPorts = [ 8472 ];
      })

      # NOTE: cilium marks packets for its l7 proxy (envoy) with 0x200/0xf00.
      # rpfilter drops them since their routing table only has a local route
      # via lo, and input drops them since they are NOTRACK and skip the
      # established rule. Only cilium sets the mark, so this opens no host
      # port
      (lib.mkIf k8sCfg.kubelet.enable {
        extraCommands = lib.mkIf (!config.networking.nftables.enable) ''
          ip46tables -t mangle -I nixos-fw-rpfilter \
            -m mark --mark 0x200/0xf00 -j RETURN 2> /dev/null || true
          ip46tables -A nixos-fw -m mark --mark 0x200/0xf00 -j nixos-fw-accept
        '';
        extraReversePathFilterRules = lib.mkIf config.networking.nftables.enable ''
          meta mark & 0xf00 == 0x200 accept comment "cilium l7 proxy"
        '';
        extraInputRules = lib.mkIf config.networking.nftables.enable ''
          meta mark & 0xf00 == 0x200 accept comment "cilium l7 proxy"
        '';
      })
    ];
  };
}
