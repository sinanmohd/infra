{
  config,
  options,
  lib,
  pkgs,
  inputsSinan,
  libSinan,
  pkgsSinan,
  ...
}:
let
  cfg = config.sinan.k8s;
  k8sCfg = config.services.kubernetes;
  kubelib = inputsSinan.nix-kube-generators.lib { inherit pkgs; };

  k8sCa = config.sinan.certToolkit.cas.kubernetes;
  etcdCa = config.sinan.certToolkit.cas.etcd;
  frontProxyCa = config.sinan.certToolkit.cas.frontProxy;

  isMaster = lib.elem "master" k8sCfg.roles;
  isSingleNode = isMaster && lib.length cfg.etcdMembers == 1;
  kubectl = lib.getExe' k8sCfg.package "kubectl";
  mkDefaultPriority = (lib.mkDefault null).priority;
  corednsMetricsPort = 9153;
  kubeletResolvConf = "/run/kubelet-resolv-conf/resolv.conf";
  hostDnsUsed = k8sCfg.kubelet.enable && nodeIpv4 != null;
  controlPlaneLabel = "node-role.kubernetes.io/control-plane";
  nodeIpv4 =
    if k8sCfg.kubelet.nodeIp != null then
      lib.head (lib.splitString "," k8sCfg.kubelet.nodeIp)
    else
      null;

  hostAddresses =
    let
      /**
        The static ipv4 and ipv6 addresses of an interface, without their
        prefix lengths.

        # Inputs

        `interface`

        : Evaluated `networking.interfaces.<name>`

        # Type

        ```
        interfaceAddresses :: AttrSet -> [String]
        ```
      */
      interfaceAddresses =
        interface: lib.catAttrs "address" (interface.ipv4.addresses ++ interface.ipv6.addresses);
    in
    lib.concatMap interfaceAddresses (lib.attrValues config.networking.interfaces);

  /**
    Compute the first IP in a CIDR range, used for the default kubernetes
    apiserver service IP (e.g. 10.0.0.1 for 10.0.0.0/24). An IPv6 range has
    to end its network address in `::`, which is how they are written.

    # Inputs

    `cidr`

    : An IPv4 or IPv6 CIDR string (e.g. "10.0.0.0/24" or "fd10:2::/112")

    # Type

    ```
    firstServiceIp :: String -> String
    ```

    # Examples
    :::{.example}
    ## `firstServiceIp` usage example

    ```nix
    firstServiceIp "10.0.0.0/24"
    => "10.0.0.1"
    firstServiceIp "fd10:2::/112"
    => "fd10:2::1"
    ```

    :::
  */
  firstServiceIp =
    cidr:
    let
      network = lib.head (lib.splitString "/" cidr);
    in
    if lib.hasInfix ":" cidr then
      if lib.hasSuffix "::" network then
        "${network}1"
      else
        throw "sinan.k8s: the IPv6 range ${cidr} must end its network address in ::"
    else
      lib.concatStringsSep "." (lib.take 3 (lib.splitString "." network)) + ".1";

  /**
    The files a client needs to talk to the apiserver with a leaf of the
    kubernetes CA, in the shape of the upstream `kubeconfig` options.

    # Inputs

    `leaf`

    : Evaluated `sinan.certToolkit.cas.kubernetes.leaves.<name>`

    # Type

    ```
    clientCert :: AttrSet -> { caFile :: String; certFile :: String; keyFile :: String; }
    ```
  */
  clientCert = leaf: {
    caFile = k8sCa.root.certPath;
    certFile = leaf.certPath;
    keyFile = leaf.keyPath;
  };

  /**
    Write a kubeconfig for the apiserver of this cluster to the store.

    # Inputs

    `name`

    : Name of the kubeconfig, used for its file and user name

    `leaf`

    : Evaluated `sinan.certToolkit.cas.kubernetes.leaves.<name>` to log in with

    # Type

    ```
    mkKubeconfig :: String -> AttrSet -> Derivation
    ```
  */
  mkKubeconfig =
    name: leaf:
    k8sCfg.lib.mkKubeConfig name (
      clientCert leaf
      // {
        server = k8sCfg.apiserverAddress;
      }
    );

  adminKubeconfig = mkKubeconfig "cluster-admin" k8sCa.leaves.admin;
in
{
  options = {
    sinan.k8s = {
      enable = lib.mkEnableOption ''
        Kubernetes with root and leaf certs from the cert toolkit, and Cilium
        from its upstream chart as the CNI and kube-proxy replacement, with
        Hubble, in place of flannel and kube-proxy.

        Without kube-proxy the agents reach the apiserver directly: through
        `sinan.k8s.kubeVip.address` when kube-vip is enabled, which stays up
        when a master goes down, otherwise through the first of
        `sinan.k8s.etcdMembers` alone, which is not highly available'';

      gatewayCrds.enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = ''
          Whether to install the Kubernetes Gateway API CRDs into
          `services.kubernetes.addonManager.bootstrapAddons`, so controllers
          like Cilium and Istio find them on startup.
        '';
      };

      prometheusOperatorCrds.enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = ''
          Whether to install the Prometheus Operator CRDs, ServiceMonitor,
          PodMonitor, PrometheusRule and the rest, into
          `services.kubernetes.addonManager.bootstrapAddons`, so the bootstrap
          addons, like Cilium, can ship their own ServiceMonitors.
        '';
      };

      ipv4 = {
        podCidr = lib.mkOption {
          type = lib.types.str;
          default = "10.42.0.0/16";
          description = ''
            IPv4 range of the pods.
          '';
        };

        serviceCidr = lib.mkOption {
          type = lib.types.str;
          default = "10.43.0.0/16";
          description = ''
            IPv4 range of the Service cluster IPs
          '';
        };
      };

      ipv6 = {
        enable = lib.mkEnableOption ''
          dual-stack, IPv4 first, so pods and Services get an IPv6 address too.
          Services that don't set `ipFamilyPolicy` default to `PreferDualStack`.
          Every node needs an IPv6 address, set both of its addresses in
          `services.kubernetes.kubelet.nodeIp` as `<ipv4>,<ipv6>`'';

        podCidr = lib.mkOption {
          type = lib.types.str;
          default = "fd12:b0d8:b00b::/56";
          description = ''
            IPv6 range of the pods, each node gets a /64 of it. ULA by
            default, pods reach the outside through masquerade on the node.
          '';
        };

        serviceCidr = lib.mkOption {
          type = lib.types.str;
          default = "fd12:b0d8:babe::/112";
          description = ''
            IPv6 range of the Service cluster IPs, its network address has to
            end in `::`
          '';
        };
      };

      etcdMembers = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ config.networking.hostName ];
        defaultText = lib.literalExpression "[ config.networking.hostName ]";
        example = [
          "master1"
          "master2"
          "master3"
        ];
        description = ''
          Host names of the masters forming the etcd cluster, each reachable
          by its name and running etcd under it. Sets every member's name,
          advertised URLs and initial cluster, and the etcd servers of the
          apiserver. The default is a single member on this master.
        '';
      };

      seedImages = lib.mkOption {
        type = lib.types.listOf lib.types.package;
        default = [ ];
        description = ''
          Container image tarballs, plain or gzipped, imported into containerd
          before the kubelet starts so the node never pulls them. Unlike
          `services.kubernetes.kubelet.seedDockerImages` they are imported as
          many at once as the host has cores. Every image is tried even when
          one fails, the log names each failed image and the kubelet does not
          start until all of them are in. Each imported image is labeled with
          its tarball, a tarball whose images are already labeled with it is
          skipped. The images of
          `services.kubernetes.kubelet.seedDockerImages` are seeded through
          this option instead of by the kubelet.
        '';
      };
    };

    services.kubernetes = {
      # NOTE: upstream addonManager.addons uses shallow-merged attrs
      addonManager.addons = lib.mkOption {
        apply =
          addons:
          if cfg.enable && addons ? coredns-deploy then
            lib.recursiveUpdate addons {
              coredns-deploy.spec.template.spec = {
                affinity.podAntiAffinity.requiredDuringSchedulingIgnoredDuringExecution = [
                  {
                    labelSelector.matchLabels.k8s-app = "kube-dns";
                    topologyKey = "kubernetes.io/hostname";
                  }
                ];
                containers =
                  let
                    setMetricsPort =
                      port: port // lib.optionalAttrs (port.name == "metrics") { containerPort = corednsMetricsPort; };
                  in
                  map (
                    container: container // { ports = map setMetricsPort container.ports; }
                  ) addons.coredns-deploy.spec.template.spec.containers;
              };
              coredns-svc.metadata.annotations."prometheus.io/port" = toString corednsMetricsPort;
            }
          else
            addons;
      };

      # TODO: upstream coredns' metrics on 9153. The nixpkgs dns addon hardcodes
      # 10055, which breaks scrapers by default, they all expect coredns' usual
      # 9153, like the coredns scrape of victoria-metrics-k8s-stack here. Until
      # then the corefile, the container port and the service annotation are all
      # patched to 9153, and a change to the default corefile's prometheus line
      # silently skips the swap
      addons.dns.corefile = lib.mkOption {
        apply =
          corefile:
          if cfg.enable then
            lib.replaceStrings
              [ "prometheus :10055" ]
              [
                "prometheus :${toString corednsMetricsPort}"
              ]
              corefile
          else
            corefile;
      };

      kubelet.seedDockerImages = lib.mkOption {
        apply = images: if cfg.enable then [ ] else images;
      };
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = !options.services.kubernetes.masterAddress.isDefined;
        message = ''
          services.kubernetes.masterAddress is not used by sinan.k8s, set
          sinan.k8s.etcdMembers on masters and services.kubernetes.apiserverAddress
          on workers, or enable sinan.k8s.kubeVip
        '';
      }
    ];

    sinan.certToolkit = {
      dir = lib.mkDefault "nix/os/modules/k8s/certs";
      defaults.key = lib.mkDefault {
        algo = "ecdsa";
        size = 256;
      };
      rootDefaults.expiry = lib.mkDefault "876000h";
      leafDefaults = {
        expiry = lib.mkDefault "87600h";
        usages = lib.mkDefault [
          # NOTE: lets the key sign the tls handshake, needed by ecdsa and rsa
          # keys alike
          "signing"

          # NOTE: lets the peer encrypt a secret with the public key, only rsa
          # key exchange does that, ecdsa keys cannot encrypt, so it is unused
          # with the ecdsa keys here
          "key encipherment"

          # NOTE: actual use case most of the time
          "client auth"
        ];
      };

      cas = {
        kubernetes = {
          root.commonName = lib.mkDefault "kubernetes-ca";
          leaves = lib.mkMerge [
            (lib.mkIf isMaster {
              apiserver = {
                commonName = "kube-apiserver";
                hosts = lib.unique (
                  [
                    "kubernetes"
                    "kubernetes.default"
                    "kubernetes.default.svc"
                    "kubernetes.default.svc.${k8sCfg.addons.dns.clusterDomain}"
                    "127.0.0.1"
                    "::1"
                    "localhost"
                    config.networking.hostName
                    config.networking.fqdnOrHostName
                  ]
                  ++ map firstServiceIp (lib.splitString "," k8sCfg.apiserver.serviceClusterIpRange)
                  ++ hostAddresses
                  ++ lib.optional (k8sCfg.apiserver.advertiseAddress != null) k8sCfg.apiserver.advertiseAddress
                  ++ k8sCfg.apiserver.extraSANs
                );
                usages = [
                  "signing"
                  "key encipherment"
                  "server auth"
                ];
                sops = {
                  owner = "kubernetes";
                  restartUnits = [ "kube-apiserver.service" ];
                };
              };
              apiserverKubeletClient = {
                commonName = "system:kube-apiserver";
                sops = {
                  owner = "kubernetes";
                  restartUnits = [ "kube-apiserver.service" ];
                };
              };
              serviceAccount = {
                commonName = "system:service-account-signer";
                # NOTE: tokens are checked against this exact key, not a CA, so
                # every apiserver must sign and verify with the same
                shared = true;
                usages = [
                  "signing"
                  "key encipherment"
                ];
                sops = {
                  owner = "kubernetes";
                  restartUnits = [
                    "kube-apiserver.service"
                    "kube-controller-manager.service"
                  ];
                };
              };
              controllerManagerClient = {
                commonName = "system:kube-controller-manager";
                sops = {
                  owner = "kubernetes";
                  restartUnits = [ "kube-controller-manager.service" ];
                };
              };
              schedulerClient = {
                commonName = "system:kube-scheduler";
                sops = {
                  owner = "kubernetes";
                  restartUnits = [ "kube-scheduler.service" ];
                };
              };
              addonManager = {
                commonName = "system:kube-addon-manager";
                sops = {
                  owner = "kubernetes";
                  restartUnits = [ "kube-addon-manager.service" ];
                };
              };
              admin = {
                commonName = "cluster-admin";
                names.O = "system:masters";
                sops = {
                  owner = "root";
                  restartUnits = [ ];
                };
              };
            })

            # NOTE: a master runs these too, tainted so it gets no pods, the
            # apiserver only reaches pods and services through them
            (lib.mkIf k8sCfg.kubelet.enable {
              kubelet = {
                commonName = k8sCfg.kubelet.hostname;
                hosts = lib.unique (
                  [
                    k8sCfg.kubelet.hostname
                    config.networking.hostName
                    config.networking.fqdnOrHostName
                    "127.0.0.1"
                    "::1"
                    "localhost"
                  ]
                  ++ hostAddresses
                  ++ lib.optionals (k8sCfg.kubelet.nodeIp != null) (lib.splitString "," k8sCfg.kubelet.nodeIp)
                );
                usages = [
                  "signing"
                  "key encipherment"
                  "server auth"
                ];
                sops = {
                  owner = "root";
                  restartUnits = [ "kubelet.service" ];
                };
              };
              kubeletClient = {
                commonName = "system:node:${k8sCfg.kubelet.hostname}";
                names.O = "system:nodes";
                sops = {
                  owner = "root";
                  restartUnits = [ "kubelet.service" ];
                };
              };
            })
          ];
        };

        # NOTE: its only leaf cert lets the apiserver pass the user of a request
        # on to an aggregated api like metrics-server. Anyone with a leaf cert of
        # this CA can pose as any user there, so it must not sign anything else
        frontProxy = lib.mkIf isMaster {
          root.commonName = lib.mkDefault "kubernetes-front-proxy-ca";
          leaves.client = {
            commonName = "front-proxy-client";
            sops = {
              owner = "kubernetes";
              restartUnits = [ "kube-apiserver.service" ];
            };
          };
        };

        etcd = lib.mkIf isMaster {
          root.commonName = lib.mkDefault "etcd-ca";
          leaves = {
            server = {
              commonName = "etcd";
              hosts = lib.unique (
                [
                  "127.0.0.1"
                  "::1"
                  "localhost"
                  config.networking.hostName
                  config.networking.fqdnOrHostName
                ]
                ++ map libSinan.urlToHost (
                  config.services.etcd.advertiseClientUrls ++ config.services.etcd.initialAdvertisePeerUrls
                )
                ++ hostAddresses
              );
              usages = [
                "signing"
                "key encipherment"
                "server auth"
                # NOTE: also the peer cert, so it is a client cert too
                "client auth"
              ];
              sops = {
                owner = "etcd";
                restartUnits = [ "etcd.service" ];
              };
            };
            client = {
              commonName = "etcd-client";
              sops = {
                owner = "kubernetes";
                restartUnits = [ "kube-apiserver.service" ];
              };
            };
          };
        };
      };
    };

    services.kubernetes = {
      # NOTE: cert toolkit gives prod ready alternative
      easyCerts = lib.mkForce false;
      addonManager.bootstrapAddons = lib.mkMerge [
        (lib.mkIf cfg.gatewayCrds.enable (
          lib.listToAttrs (
            map (object: {
              name = lib.toLower "gateway-api-${object.kind}-${object.metadata.name}";
              value = object;
            }) (kubelib.fromYAML (builtins.readFile pkgsSinan.pins.gatewayApiCrds))
          )
        ))
        (lib.mkIf cfg.prometheusOperatorCrds.enable (
          lib.listToAttrs (
            map (object: {
              name = lib.toLower "prometheus-operator-${object.kind}-${object.metadata.name}";
              value = object;
            }) (kubelib.fromYAML (builtins.readFile pkgsSinan.pins.prometheusOperatorCrds))
          )
        ))
        # NOTE: charts rarely set ipFamilyPolicy, which defaults to ipv4 only.
        # That leaves ipv6 LoadBalancers and UDPRoutes to them without a
        # backend. Create only, on update the apiserver already filled it in
        (lib.mkIf cfg.ipv6.enable {
          service-prefer-dual-stack-policy = {
            apiVersion = "admissionregistration.k8s.io/v1";
            kind = "MutatingAdmissionPolicy";
            metadata.name = "service-prefer-dual-stack";
            spec = {
              failurePolicy = "Ignore";
              reinvocationPolicy = "Never";
              matchConstraints.resourceRules = [
                {
                  apiGroups = [ "" ];
                  apiVersions = [ "v1" ];
                  operations = [ "CREATE" ];
                  resources = [ "services" ];
                }
              ];
              matchConditions = [
                {
                  name = "family-policy-unset";
                  expression = ''!has(object.spec.ipFamilyPolicy) && object.spec.type != "ExternalName"'';
                }
              ];
              mutations = [
                {
                  patchType = "ApplyConfiguration";
                  applyConfiguration.expression = ''Object{spec: Object.spec{ipFamilyPolicy: "PreferDualStack"}}'';
                }
              ];
            };
          };
          service-prefer-dual-stack-binding = {
            apiVersion = "admissionregistration.k8s.io/v1";
            kind = "MutatingAdmissionPolicyBinding";
            metadata.name = "service-prefer-dual-stack";
            spec.policyName = "service-prefer-dual-stack";
          };
        })
      ];
      # NOTE: nixos upstream passes it to the kubelet as --root-dir, with
      # default being /var/lib/kubernetes, while every other distro usually
      # uses /var/lib/kubelet. This breaks charts like velero
      dataDir = lib.mkDefault "/var/lib/kubelet";
      caFile = lib.mkDefault k8sCa.root.certPath;
      apiserverAddress = lib.mkOverride (mkDefaultPriority - 100) (
        if isMaster then
          libSinan.hostToUrl "127.0.0.1" k8sCfg.apiserver.securePort
        else
          throw "sinan.k8s: set services.kubernetes.apiserverAddress on workers, or enable sinan.k8s.kubeVip"
      );
      clusterCidr = lib.mkDefault (
        lib.concatStringsSep "," ([ cfg.ipv4.podCidr ] ++ lib.optional cfg.ipv6.enable cfg.ipv6.podCidr)
      );

      apiserver = lib.mkMerge [
        {
          serviceClusterIpRange = lib.mkDefault (
            lib.concatStringsSep "," (
              [ cfg.ipv4.serviceCidr ] ++ lib.optional cfg.ipv6.enable cfg.ipv6.serviceCidr
            )
          );
        }

        (lib.mkIf isMaster {
          tlsCertFile = k8sCa.leaves.apiserver.certPath;
          tlsKeyFile = k8sCa.leaves.apiserver.keyPath;
          clientCaFile = k8sCa.root.certPath;
          kubeletClientCaFile = k8sCa.root.certPath;
          kubeletClientCertFile = k8sCa.leaves.apiserverKubeletClient.certPath;
          kubeletClientKeyFile = k8sCa.leaves.apiserverKubeletClient.keyPath;
          proxyClientCertFile = frontProxyCa.leaves.client.certPath;
          proxyClientKeyFile = frontProxyCa.leaves.client.keyPath;
          # NOTE: upstream has no options for these, without them an aggregated
          # api cannot tell who sent a request
          extraOpts = lib.concatStringsSep " " [
            "--requestheader-client-ca-file=${frontProxyCa.root.certPath}"
            "--requestheader-allowed-names=${frontProxyCa.leaves.client.commonName}"
            "--requestheader-username-headers=X-Remote-User"
            "--requestheader-group-headers=X-Remote-Group"
            "--requestheader-extra-headers-prefix=X-Remote-Extra-"
          ];
          serviceAccountKeyFile = k8sCa.leaves.serviceAccount.certPath;
          serviceAccountSigningKeyFile = k8sCa.leaves.serviceAccount.keyPath;
          etcd = {
            servers = lib.mkOverride (mkDefaultPriority - 1) (
              map (member: libSinan.hostToUrl member 2379) cfg.etcdMembers
            );
            caFile = etcdCa.root.certPath;
            certFile = etcdCa.leaves.client.certPath;
            keyFile = etcdCa.leaves.client.keyPath;
          };
        })
      ];

      # NOTE: listen on the node ip so pods can scrape /metrics
      # TODO: upstream the usual 10257 and 10259 ports, nixpkgs still uses the
      # removed insecure ports' 10252 and 10251, and the delegated auth
      # kubeconfigs, without them every /metrics scrape gets a 403
      controllerManager = lib.mkIf isMaster {
        serviceAccountKeyFile = k8sCa.leaves.serviceAccount.keyPath;
        rootCaFile = k8sCa.root.certPath;
        kubeconfig = clientCert k8sCa.leaves.controllerManagerClient;
        bindAddress = lib.mkIf (nodeIpv4 != null) nodeIpv4;
        securePort = 10257;
        extraOpts =
          let
            kubeconfig = k8sCfg.lib.mkKubeConfig "kube-controller-manager" k8sCfg.controllerManager.kubeconfig;
          in
          "--authentication-kubeconfig=${kubeconfig} --authorization-kubeconfig=${kubeconfig}";
      };

      scheduler = lib.mkIf isMaster {
        kubeconfig = clientCert k8sCa.leaves.schedulerClient;
        address = lib.mkIf (nodeIpv4 != null) nodeIpv4;
        port = 10259;
        extraOpts =
          let
            kubeconfig = k8sCfg.lib.mkKubeConfig "kube-scheduler" k8sCfg.scheduler.kubeconfig;
          in
          "--authentication-kubeconfig=${kubeconfig} --authorization-kubeconfig=${kubeconfig}";
      };

      kubelet = lib.mkIf k8sCfg.kubelet.enable {
        clientCaFile = k8sCa.root.certPath;
        tlsCertFile = k8sCa.leaves.kubelet.certPath;
        tlsKeyFile = k8sCa.leaves.kubelet.keyPath;
        kubeconfig = clientCert k8sCa.leaves.kubeletClient;
        # NOTE: graceful shutdown fails the pods so they get recreated on
        # another node, a single node has none and leaves piles of failed pods
        extraConfig = {
          shutdownGracePeriod = lib.mkDefault (if isSingleNode then "0s" else "30s");
          shutdownGracePeriodCriticalPods = lib.mkDefault (if isSingleNode then "0s" else "10s");
          resolvConf = lib.mkDefault (
            if hostDnsUsed then kubeletResolvConf else "/run/systemd/resolve/resolv.conf"
          );
          # NOTE: kernel quirk, pods inherit ipv4 forwarding from the node,
          # ipv6 from the kernel defaults instead (off)
          allowedUnsafeSysctls = lib.mkIf cfg.ipv6.enable [ "net.ipv6.conf.all.forwarding" ];
        };

        # NOTE: upstream taints master only nodes with unschedulable and the
        # node-role master key kubeadm dropped in 1.25, keep only its
        # control-plane successor that charts tolerate
        unschedulable = lib.mkOverride (mkDefaultPriority - 1) false;
        taints.master = lib.mkIf (!lib.elem "node" k8sCfg.roles) {
          key = lib.mkForce "node-role.kubernetes.io/control-plane";
          value = lib.mkForce "";
        };
      };

      addons.dns.corednsImage = lib.mkDefault pkgsSinan.pins.corednsImage;
      addons.dns.replicas = lib.mkIf (lib.length cfg.etcdMembers == 1) (lib.mkDefault 1);
    };

    services = {
      etcd = lib.mkIf isMaster {
        name = config.networking.hostName;
        advertiseClientUrls = [ (libSinan.hostToUrl config.networking.hostName 2379) ];
        initialAdvertisePeerUrls = [ (libSinan.hostToUrl config.networking.hostName 2380) ];
        initialCluster = map (member: "${member}=${libSinan.hostToUrl member 2380}") cfg.etcdMembers;
        certFile = lib.mkDefault etcdCa.leaves.server.certPath;
        keyFile = lib.mkDefault etcdCa.leaves.server.keyPath;
        trustedCaFile = lib.mkDefault etcdCa.root.certPath;
        peerCertFile = lib.mkDefault etcdCa.leaves.server.certPath;
        peerKeyFile = lib.mkDefault etcdCa.leaves.server.keyPath;
        peerTrustedCaFile = lib.mkDefault etcdCa.root.certPath;
        extraConf.LISTEN_METRICS_URLS = lib.mkIf (nodeIpv4 != null) "http://${nodeIpv4}:2381";
      };

      resolved = {
        enable = true;
        settings.Resolve.DNSStubListenerExtra = lib.mkIf hostDnsUsed [
          nodeIpv4
        ];
      };
    };

    sinan.k8s = {
      seedImages = lib.concatLists options.services.kubernetes.kubelet.seedDockerImages.definitions;
      firewall = {
        # NOTE: node -> node
        # - 2379 etcd client, kube-apiserver dials it
        # - 2380 etcd peer, etcd dials the other members
        # - 6443 apiserver, kubelet and kube-vip on every node dial it
        # - 10250 kubelet, kube-apiserver dials it for logs, exec and port-forward
        nodeToNode.tcpPorts =
          lib.optionals isMaster [
            2379
            2380
            k8sCfg.apiserver.securePort
          ]
          ++ lib.optional k8sCfg.kubelet.enable k8sCfg.kubelet.port;

        # NOTE: pod -> node
        # - 53 resolved, kube-system/coredns forwards to it
        # - 2381 etcd metrics, monitoring/vmagent scrapes it
        # - 6443 apiserver, pods dial and cilium translates it to node ip
        # - 10257 controller manager, monitoring/vmagent scrapes its metrics
        # - 10259 scheduler, monitoring/vmagent scrapes its metrics
        # - 9100 node exporter, monitoring/vmagent scrapes it
        # - 10250 kubelet, metrics-server/metrics-server dials it for metrics
        podToNode = {
          tcpPorts =
            lib.optional hostDnsUsed 53
            ++ lib.optionals isMaster [
              2381
              k8sCfg.apiserver.securePort
              10257
              10259
            ]
            ++ lib.optionals k8sCfg.kubelet.enable [
              9100
              k8sCfg.kubelet.port
            ];
          udpPorts = lib.optional hostDnsUsed 53;
        };
      };
    };

    systemd = {
      services = {
        kubelet-seed-images = lib.mkIf (k8sCfg.kubelet.enable && cfg.seedImages != [ ]) {
          description = "Import the container images of sinan.k8s.seedImages";
          requires = [ "containerd.service" ];
          after = [ "containerd.service" ];
          requiredBy = [ "kubelet.service" ];
          before = [ "kubelet.service" ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
          };
          script =
            let
              ctr = "${lib.getExe' pkgs.containerd "ctr"} --namespace k8s.io";
              label = "sinan.k8s.seed-image";
              seedImage = pkgs.writers.writeDash "seed-image" ''
                # NOTE: the label names a nix store path as tarball, so a
                # tag that now points to another image is imported again
                imported=$(${ctr} images list --quiet 'labels."${label}"=="'"$1"'"') || exit 1
                if [ -n "$imported" ]; then
                  echo "skipped $1, already imported"
                  exit 0
                fi

                if ! ${ctr} images import --label "${label}=$1" "$1" >/dev/null; then
                  echo "failed to import $1" >&2
                  exit 1
                fi
                echo "imported $1"
              '';
            in
            ''
              printf '%s\n' ${lib.escapeShellArgs cfg.seedImages} |
                xargs --max-procs="$(nproc)" --max-args=1 ${seedImage}
            '';
        };

        kubelet-resolv-conf = lib.mkIf hostDnsUsed {
          description = "Write the resolv.conf of the kubelet";
          after = [ "systemd-resolved.service" ];
          wants = [ "systemd-resolved.service" ];
          requiredBy = [ "kubelet.service" ];
          before = [ "kubelet.service" ];
          startLimitIntervalSec = 0;
          serviceConfig = {
            Type = "oneshot";
            RuntimeDirectory = "kubelet-resolv-conf";
            RuntimeDirectoryPreserve = true;
          };
          script = ''
            sed 's/^nameserver 127\.0\.0\.53$/nameserver ${nodeIpv4}/' \
              /run/systemd/resolve/stub-resolv.conf > ${kubeletResolvConf}.tmp
            mv ${kubeletResolvConf}.tmp ${kubeletResolvConf}
          '';
        };

        # NOTE: UPSTREAM: etcd is Type=notify, wait for it
        kube-apiserver = lib.mkIf (k8sCfg.apiserver.enable && config.services.etcd.enable) {
          wants = [ "etcd.service" ];
          after = [ "etcd.service" ];
        };

        kube-addon-manager = lib.mkIf (isMaster && k8sCfg.addonManager.enable) {
          environment.KUBECONFIG = mkKubeconfig "addon-manager" k8sCa.leaves.addonManager;
          # NOTE: the bootstrap addons hold the rbac rules the addon manager itself
          # needs, so they are applied as cluster admin, which upstream only does
          # with easyCerts
          serviceConfig.ExecStartPre =
            let
              addons = k8sCfg.addonManager.bootstrapAddons;
              # NOTE: kubectl refuses an applyset whose objects sit in
              # another namespace than its parent
              byNamespace = lib.groupBy (name: addons.${name}.metadata.namespace or "kube-system") (
                lib.attrNames addons
              );
              namespaces =
                lib.optional (byNamespace ? kube-system) "kube-system"
                ++ lib.remove "kube-system" (lib.attrNames byNamespace);
              applyNamespace = namespace: ''
                ${kubectl} apply --validate=false --prune \
                  --server-side --force-conflicts --field-manager=bootstrap-addons \
                  --applyset=bootstrap-addons --namespace ${namespace} \
                  ${lib.concatMapStringsSep " " (
                    name: "--filename ${pkgs.writeText "${name}.json" (lib.toJSON addons.${name})}"
                  ) byNamespace.${namespace}}
              '';
              bootstrap = pkgs.writeShellScript "kube-addon-manager-bootstrap" ''
                set -e
                export KUBECONFIG=${adminKubeconfig}
                # NOTE: without this runs as root with the HOME of the kubernetes
                # user, kubectl would cache into a root owned ~/.kube there that
                # kube-addons can no longer read its kuberc from
                export HOME=/root

                until ${kubectl} cluster-info > /dev/null 2>&1; do
                  sleep 1
                done

                export KUBECTL_APPLYSET=true
                ${lib.concatMapStrings applyNamespace namespaces}
              '';
            in
            lib.mkIf (addons != { }) [ "+${bootstrap}" ];
        };

        # NOTE: kubelet can't set node-role.kubernetes.io on its own for security
        kube-control-plane-label = lib.mkIf (isMaster && k8sCfg.kubelet.enable) {
          description = "Kubernetes control plane node label";
          wantedBy = [ "multi-user.target" ];
          wants = [
            "kube-apiserver.service"
            "kubelet.service"
          ];
          after = [
            "kube-apiserver.service"
            "kubelet.service"
          ];
          environment = {
            KUBECONFIG = adminKubeconfig;
            # NOTE: kubectl caches into ~/.kube, keep it in root's home
            HOME = "/root";
          };
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
          };
          script = ''
            until ${kubectl} label node --overwrite \
              ${lib.escapeShellArg (lib.toLower k8sCfg.kubelet.hostname)} \
              ${controlPlaneLabel}= > /dev/null 2>&1; do
              sleep 1
            done
          '';
        };
      };
      # NOTE: the search domains change when a link (eg: tailscale0) comes up
      # WARN: new resolvcof only picked up at pod start
      paths.kubelet-resolv-conf = lib.mkIf hostDnsUsed {
        wantedBy = [ "multi-user.target" ];
        pathConfig.PathChanged = "/run/systemd/resolve/stub-resolv.conf";
      };
      tmpfiles.rules = lib.mkIf isMaster [
        "L+ /root/.kube/config - - - - /etc/kubernetes/cluster-admin.kubeconfig"
      ];
    };

    environment = {
      systemPackages = [ k8sCfg.package ];
      # NOTE: it's okay, the KUBECONFIG only contains path to keys
      etc."kubernetes/cluster-admin.kubeconfig" = lib.mkIf isMaster {
        source = adminKubeconfig;
      };
      variables.KUBECONFIG = lib.mkIf isMaster (lib.mkDefault "/etc/kubernetes/cluster-admin.kubeconfig");
    };

    # NOTE: without the host dns, kubelet hands resolved's resolv.conf to
    # coredns. resolved leaves FallbackDNS out of it as soon as any link
    # (eg: tailscale0) has dns of its own, so coredns fails
    networking.nameservers = lib.mkIf (k8sCfg.kubelet.enable && !hostDnsUsed) (
      lib.mkDefault [
        "1.1.1.1#one.one.one.one"
        "8.8.8.8#dns.google"
        "9.9.9.9#dns.quad9.net"
        "1.0.0.1#one.one.one.one"
        "8.8.4.4#dns.google"
        "149.112.112.112#dns.quad9.net"
        "2606:4700:4700::1111#one.one.one.one"
        "2001:4860:4860::8888#dns.google"
        "2620:fe::fe#dns.quad9.net"
        "2606:4700:4700::1001#one.one.one.one"
        "2001:4860:4860::8844#dns.google"
        "2620:fe::9#dns.quad9.net"
      ]
    );

    # NOTE: the upstream kubelet module only sets net.ipv4.ip_forward, pods and
    # LoadBalancers need it for ipv6 too
    boot.kernel.sysctl."net.ipv6.conf.all.forwarding" = lib.mkIf cfg.ipv6.enable (lib.mkDefault 1);
  };
}
