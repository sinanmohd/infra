{
  config,
  lib,
  pkgs,
  inputsSinan,
  ...
}:
let
  cfg = config.sinan.k8s.kubeVip;
  k8sCfg = config.services.kubernetes;

  isMaster = lib.elem "master" k8sCfg.roles;
  isSingleNode = isMaster && lib.length config.sinan.k8s.etcdMembers == 1;
  mkDefaultPriority = (lib.mkDefault null).priority;
  kubelib = inputsSinan.nix-kube-generators.lib { inherit pkgs; };
  libSinan = inputsSinan.self.lib { inherit pkgs; };

  # NOTE: kube-vip talks to the apiserver on localhost and holds its virtual
  # address, so it may only run on masters, which get this label
  kubeVipControlPlaneLabel = "kube-vip.infra.sinanmohd.com/control-plane";

  # NOTE: the appVersion of the chart release below
  kubeVipImage = libSinan.ociImagePull {
    name = "ghcr.io/kube-vip/kube-vip";
    tag = "v1.2.4";
    digest = "sha256:dde4c0669d9058c74c69c0bc2f0122e26900e1e4b913c03577cb6e4e28083079";
    hashes = {
      amd64 = "sha256-THDoRl3Nc2qkDpQKMSGaS8SwxkJTffzAMl75YKV3qZg=";
      arm64 = "sha256-/YwpG36aQXK6kqZDVPO4yGafJ3HkEIyuonb92B+GE14=";
    };
  };

  addresses = lib.concatStringsSep "," (
    [ cfg.address ] ++ lib.optional (cfg.addressIpv6 != null) cfg.addressIpv6
  );
in
{
  options.sinan.k8s.kubeVip = {
    enable = lib.mkEnableOption ''
      kube-vip, for a highly available apiserver address, announced over ARP
      and NDP'';

    address = lib.mkOption {
      type = lib.types.str;
      example = "192.168.1.100";
      description = ''
        Virtual IPv4 address of the apiserver. Workers reach the
        apiserver through it, masters use their own apiserver, so they
        come up before kube-vip runs.
      '';
    };

    interface = lib.mkOption {
      type = lib.types.str;
      example = "eth0";
      description = "Interface kube-vip announces the addresses on";
    };

    addressIpv6 = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "2001:db8::100";
      description = ''
        Virtual IPv6 address of the apiserver next to `address`, announced
        over NDP by the same master
      '';
    };

    values = lib.mkOption {
      type = lib.types.attrsOf lib.types.anything;
      default = { };
      example = {
        env.vip_leaseduration = "10";
      };
      description = ''
        Helm values for the kube-vip chart, merged over the ones this module
        sets, key by key, so nested settings keep their siblings. Lists
        replace the module's list as a whole.
      '';
    };
  };

  config = lib.mkMerge [
    (lib.mkIf (config.sinan.k8s.enable && isSingleNode) {
      sinan.k8s.kubeVip.enable = lib.mkOverride (mkDefaultPriority - 100) false;
    })

    (lib.mkIf (config.sinan.k8s.enable && cfg.enable) {
      sinan.k8s.seedImages = [ kubeVipImage ];

      # NOTE: applied as cluster admin, the chart holds ClusterRoles the addon
      # manager may not grant
      services.kubernetes.addonManager.bootstrapAddons = libSinan.mkChartAddons {
        name = "kube-vip";
        namespace = "kube-system";
        chart = kubelib.downloadHelmChart {
          repo = "https://kube-vip.github.io/helm-charts";
          chart = "kube-vip";
          # renovate: datasource=helm depName=kube-vip registryUrl=https://kube-vip.github.io/helm-charts
          version = "0.11.2";
          chartHash = "sha256-ZGRBTyhoRAzCUMABF/EB5Zuxwf7FNwoNGp+cFOxwrb0=";
        };
        kubeVersion = "v${k8sCfg.package.version}";
        values = lib.recursiveUpdate {
          image = libSinan.ociImageValues kubeVipImage;
          config.address = addresses;
          env = {
            port = toString k8sCfg.apiserver.securePort;
            vip_interface = cfg.interface;
            vip_arp = "true";
            vip_subnet = if cfg.addressIpv6 != null then "32,128" else "32";

            cp_enable = "true";
            # NOTE: [AGENT]: Cilium handles LoadBalancer services
            svc_enable = "false";
            vip_leaderelection = "true";
            # NOTE: on upstream, balances the address over every apiserver with
            # ipvs, a single holder is enough here
            lb_enable = "false";

            # NOTE: the kubernetes service ip needs kube-proxy or cilium, and
            # cilium needs the virtual address first, so talk to the apiserver
            # of this master directly
            KUBERNETES_SERVICE_HOST = "127.0.0.1";
            KUBERNETES_SERVICE_PORT = toString k8sCfg.apiserver.securePort;
          };
          nodeSelector.${kubeVipControlPlaneLabel} = "true";
          envValueFrom.vip_nodename.fieldRef.fieldPath = "spec.nodeName";
        } cfg.values;
      };

      services.kubernetes = {
        apiserverAddress = lib.mkOverride (mkDefaultPriority - 200) (
          if isMaster then
            "https://127.0.0.1:${toString k8sCfg.apiserver.securePort}"
          else
            "https://${cfg.address}:${toString k8sCfg.apiserver.securePort}"
        );
        apiserver.extraSANs = lib.mkIf isMaster (lib.splitString "," addresses);

        kubelet = lib.mkIf k8sCfg.kubelet.enable {
          extraOpts = lib.mkIf isMaster "--node-labels=${kubeVipControlPlaneLabel}=true";
        };

      };
    })
  ];
}
