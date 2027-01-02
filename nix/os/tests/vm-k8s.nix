{
  lib,
  testers,
  self,
}:
let
  masters = [
    "master1"
    "master2"
    "master3"
  ];
  workers = [
    "worker1"
    "worker2"
  ];

  k8sApiIpHA = "192.168.1.69";
  k8sApiIpv6HA = "2001:db8:1::69";

  loadBalancerRange = {
    first = 200;
    last = 210;
  };

  common =
    { config, nodes, ... }:
    {
      key = "common.k8s.tests.infra.sinanmohd.com";
      imports = [ self.nixosModules.k8s ];

      services = {
        # NOTE: the vms share one host disk, don't cortisol spike the disk
        etcd.extraConf.UNSAFE_NO_FSYNC = "true";
        kubernetes.kubelet.nodeIp = "${config.networking.primaryIPAddress},${config.networking.primaryIPv6Address}";
        resolved.enable = true;
      };

      sinan.k8s = {
        enable = true;
        firewall.nodeToNode.addresses = lib.concatMap (node: [
          node.networking.primaryIPAddress
          node.networking.primaryIPv6Address
        ]) (lib.filter (node: node.sinan.k8s.enable or false) (lib.attrValues nodes));
        ipv6.enable = true;
        cilium = {
          loadBalancer = {
            interface = "eth1";
            pools.default.blocks = [
              {
                start = "192.168.1.${toString loadBalancerRange.first}";
                stop = "192.168.1.${toString loadBalancerRange.last}";
              }
              {
                start = "2001:db8:1::${toString loadBalancerRange.first}";
                stop = "2001:db8:1::${toString loadBalancerRange.last}";
              }
            ];
          };
          values = {
            devices = [ "eth1" ];
            routingMode = "native";
            autoDirectNodeRoutes = true;
            ipv4NativeRoutingCIDR = config.sinan.k8s.ipv4.podCidr;
            ipv6NativeRoutingCIDR = config.sinan.k8s.ipv6.podCidr;

            loadBalancer = {
              mode = "dsr";
              dsrDispatch = "opt";
              algorithm = "maglev";
            };
            maglev.hashSeed = "clPxrNefZal62Max";
            pmtuDiscovery.enabled = true;
          };
        };
        kubeVip = {
          enable = lib.mkDefault true;
          address = k8sApiIpHA;
          addressIpv6 = k8sApiIpv6HA;
          interface = "eth1";
        };
      };
      sinan.certToolkit = {
        createCerts = true;
        clusterFrom = lib.mkIf (config.networking.hostName != "master1") nodes.master1.sinan.certToolkit;
      };

      networking.useDHCP = false;
      systemd.network = {
        enable = true;
        wait-online.enable = false;
        networks."99-eth0-dhcp" = {
          matchConfig.Name = "eth0";
          networkConfig.DHCP = "yes";
          dhcpV4Config.UseHostname = "no";
        };
      };

      virtualisation = {
        # NOTE: vm-k8s-5 test went down to 132s -> 85s
        cores = 2;
        # NOTE: the seeded images are getting big with cillium
        diskSize = 6 * 1024;
        # NOTE: room for the cilium agent next to the control plane
        memorySize = 2 * 1024;
      };
    };

  master =
    { config, ... }:
    {
      imports = [ common ];
      services.kubernetes = {
        roles = [ "master" ];
        apiserver.advertiseAddress = config.networking.primaryIPAddress;
      };
      sinan.k8s.bootstrap.charts.gateway-system = {
        path = ../../../charts/gateway-system;
        valuesFiles = [
          ../../../charts/gateway-system/values.cilium.yaml
        ];
      };
    };

  # NOTE: one of the masters of the etcd cluster in `masters`
  clusteredMaster = {
    imports = [ master ];
    sinan.k8s.etcdMembers = masters;
  };

  worker = {
    imports = [ common ];
    services.kubernetes.roles = [ "node" ];
  };

  # NOTE: a machine outside the cluster, its packets reach the nodes over the
  # wire. Curls from the nodes are handled by their own cilium and never take
  # that path
  client =
    { pkgs, ... }:
    {
      environment.systemPackages = [ pkgs.curl ];
    };

  /**
    Build a vm test that boots a cluster and waits until the control
    plane answers on every master and every node reports Ready. It then
    checks that only the front proxy leaf cert may pass a user on to the
    apiserver and that masters can reach pods over the pod network.

    # Inputs

    `args`

    : An attribute set containing:

      `name`

      : Name of the test

      `nodes`

      : The vms of the cluster, masters are named `master<n>`. A vm named
        `client` is not part of the cluster, it reaches the services from
        outside

      `interactiveBootstrap`

      : Whether the masters install charts with `sinan.k8s.bootstrap`
        when the test is run interactively, off by default

    # Type

    ```
    mkTest :: { name :: String; nodes :: { [String] :: Module }; interactiveBootstrap :: Bool; } -> Derivation
    ```
  */
  mkTest =
    {
      name,
      nodes,
      interactiveBootstrap ? false,
    }:
    testers.runNixOSTest {
      inherit name nodes;
      interactive = {
        sshBackdoor.enable = true;
        defaults =
          { config, pkgs, ... }:
          lib.mkIf (lib.elem "master" config.services.kubernetes.roles) (
            lib.mkMerge [
              {
                environment.systemPackages = with pkgs; [
                  k9s
                  btop
                  neovim
                  curl
                  kubernetes-helm
                  tmux
                ];
              }
              # NOTE: sinan.k8s.bootstrap is only tried by hand. Its charts and
              # their images are pulled from the internet, which only an
              # interactive run reaches, and it is not on the critical path,
              # it only matters when a cluster is first set up.
              (lib.mkIf interactiveBootstrap {
                sinan.k8s.bootstrap.charts = {
                  cert-manager = {
                    repo = "https://charts.jetstack.io";
                    # renovate: datasource=helm depName=cert-manager registryUrl=https://charts.jetstack.io
                    version = "v1.22.0";
                    valuesFiles = [
                      ../../../values/cert-manager/values.yaml
                    ];
                  };
                  argocd = {
                    repo = "https://argoproj.github.io/argo-helm";
                    chart = "argo-cd";
                    # renovate: datasource=helm depName=argo-cd registryUrl=https://argoproj.github.io/argo-helm
                    version = "10.21.2";
                    dependsOn = [
                      "cert-manager"
                    ];
                  };
                };

                virtualisation = {
                  cores = lib.mkForce 4;
                  diskSize = lib.mkForce (16 * 1024);
                  memorySize = lib.mkForce (6 * 1024);
                };
              })
            ]
          );
      };

      testScript =
        { nodes, ... }:
        let
          cas = nodes.master1.sinan.certToolkit.cas;
          frontProxy = cas.frontProxy.leaves.client;
          kubelet = cas.kubernetes.leaves.kubeletClient;
        in
        ''
          import json

          start_all()

          masters = [machine for machine in machines if machine.name.startswith("master")]
          cluster = [machine for machine in machines if machine.name != "client"]
          clients = [machine for machine in machines if machine.name == "client"]
          for master in masters:
              master.wait_for_unit("etcd.service")
          for master in masters:
              master.wait_for_unit("kube-apiserver.service")
              master.wait_until_succeeds("kubectl cluster-info")
          master1.wait_until_succeeds("kubectl get --raw /healthz | grep ok")

          for machine in cluster:
              master1.wait_until_succeeds(f"kubectl wait --for=condition=Ready node/{machine.name} --timeout=10s")


          def status_as_admin(cert: str, key: str) -> str:
              """Ask the apiserver for the namespaces, claiming to be an admin in the headers"""
              return master1.succeed(
                  "curl --silent --output /dev/null --write-out '%{http_code}'"
                  " --cacert ${cas.kubernetes.root.certPath}"
                  f" --cert {cert} --key {key}"
                  " --header 'X-Remote-User: someone'"
                  " --header 'X-Remote-Group: system:masters'"
                  " https://master1:6443/api/v1/namespaces"
              )


          with subtest("only the front proxy leaf cert may pass a user on"):
              assert status_as_admin("${frontProxy.certPath}", "${frontProxy.keyPath}") == "200"
              assert status_as_admin("${kubelet.certPath}", "${kubelet.keyPath}") == "403"
              master1.succeed(
                  "kubectl --namespace kube-system get configmap extension-apiserver-authentication"
                  " --output jsonpath='{.data.requestheader-client-ca-file}' | grep BEGIN"
              )


          def url(address: str, port: int | str) -> str:
              """An http url, with the brackets an IPv6 address needs"""
              host = f"[{address}]" if ":" in address else address
              return f"http://{host}:{port}"


          def pod_ips() -> list[str]:
              """The addresses of a coredns pod, empty until it has them"""
              return master1.wait_until_succeeds(
                  "kubectl --namespace kube-system get pods --selector k8s-app=kube-dns"
                  " --output jsonpath='{.items[0].status.podIPs[*].ip}'"
              ).split()


          with subtest("masters can reach pods over the pod network on both IPv4 and IPv6"):
              retry(lambda _: len(pod_ips()) == 2)
              addresses = pod_ips()
              assert any(":" in address for address in addresses), addresses
              for master in masters:
                  for address in addresses:
                      master.wait_until_succeeds(f"curl --silent --fail {url(address, 10054)}/health")


          def all_pods_ready(last_try: bool) -> bool:
              """Whether every pod is Ready, or Succeeded like finished jobs"""
              pods = master1.succeed(
                  "kubectl get pods --all-namespaces --output jsonpath='{range .items[*]}"
                  "{.metadata.namespace}/{.metadata.name} {.status.phase}"
                  " {.status.conditions[?(@.type==\"Ready\")].status}{\"\\n\"}{end}'"
              ).strip().splitlines()
              not_ready = [
                  pod for pod in pods
                  if pod.split()[1] != "Succeeded" and pod.split()[2:] != ["True"]
              ]
              if last_try:
                  print("pods not ready:", not_ready)
              return not_ready == []


          with subtest("every pod is ready or has succeeded"):
              retry(all_pods_ready)
              coredns_nodes = master1.succeed(
                  "kubectl --namespace kube-system get pods --selector k8s-app=kube-dns"
                  " --output jsonpath='{.items[*].spec.nodeName}'"
              ).split()
              if len(cluster) == 1:
                  assert len(coredns_nodes) == 1, coredns_nodes
              else:
                  assert len(coredns_nodes) == 2 and len(set(coredns_nodes)) == 2, coredns_nodes


          if ${if nodes.master1.sinan.k8s.kubeVip.enable then "True" else "False"}:
              with subtest("the apiserver answers on both virtual ips"):
                  for address in ["${k8sApiIpHA}", "[${k8sApiIpv6HA}]"]:
                      master1.wait_until_succeeds(
                          f"kubectl --server https://{address}:6443 get --raw /healthz | grep ok"
                      )


          def dual_stack_service(name: str, service_type: str) -> None:
              """A coredns health service with an address of each family"""
              manifest = json.dumps({
                  "apiVersion": "v1",
                  "kind": "Service",
                  "metadata": {"name": name, "namespace": "kube-system"},
                  "spec": {
                      "type": service_type,
                      "ipFamilyPolicy": "RequireDualStack",
                      "ipFamilies": ["IPv4", "IPv6"],
                      "selector": {"k8s-app": "kube-dns"},
                      "ports": [{"port": 10054, "targetPort": 10054}],
                  },
              })
              master1.succeed(f"kubectl apply --filename - <<'EOF'\n{manifest}\nEOF")


          def load_balancer_ips(machine: BaseMachine) -> list[str]:
              """The addresses of the coredns-health service, empty until it has them"""
              return machine.succeed(
                  "kubectl --namespace kube-system get service coredns-health"
                  " --output jsonpath='{.status.loadBalancer.ingress[*].ip}'"
              ).split()


          def l2_lease_holder(machine: BaseMachine) -> str:
              """The node holding Cilium's L2 announcement lease for coredns-health"""
              rc, out = machine.execute(
                  "kubectl --namespace kube-system get lease cilium-l2announce-kube-system.coredns-health"
                  " --output jsonpath='{.spec.holderIdentity}'"
              )
              if rc != 0:
                  return ""
              return out.strip()


          with subtest("a LoadBalancer service gets an ip of each family from the pools"):
              dual_stack_service("coredns-health", "LoadBalancer")
              retry(lambda _: len(load_balancer_ips(master1)) == 2)
              lb_addresses = load_balancer_ips(master1)
              ipv4 = next(address for address in lb_addresses if ":" not in address)
              ipv6 = next(address for address in lb_addresses if ":" in address)
              assert ipv4.startswith("192.168.1.")
              assert ${toString loadBalancerRange.first} <= int(ipv4.rsplit(".", 1)[1]) <= ${toString loadBalancerRange.last}
              assert ipv6.startswith("2001:db8:1::")
              retry(lambda _: l2_lease_holder(master1) in {m.name for m in cluster})
              for machine in cluster + clients:
                  for address in lb_addresses:
                      machine.wait_until_succeeds(f"curl --silent --fail {url(address, 10054)}/health")


          def gateway_ips() -> list[str]:
              """The addresses of the shared Gateway, empty until it has them"""
              return master1.succeed(
                  "kubectl --namespace gateway-system get gateway gateway-system-public"
                  " --output jsonpath='{.status.addresses[*].value}'"
              ).split()


          with subtest("an HTTPRoute from another namespace is served by the shared Gateway on both families"):
              master1.wait_until_succeeds(
                  "kubectl --namespace kube-system get configmap k8s-bootstrap-chart-gateway-system"
              )
              master1.succeed("kubectl create namespace gateway-test")
              manifests = json.dumps({
                  "apiVersion": "v1",
                  "kind": "List",
                  "items": [
                      {
                          "apiVersion": "gateway.networking.k8s.io/v1",
                          "kind": "HTTPRoute",
                          "metadata": {"name": "coredns-health", "namespace": "gateway-test"},
                          "spec": {
                              "parentRefs": [{"name": "gateway-system-public", "namespace": "gateway-system"}],
                              "hostnames": ["coredns.test"],
                              "rules": [{"backendRefs": [
                                  {"name": "coredns-health", "namespace": "kube-system", "port": 10054},
                              ]}],
                          },
                      },
                      {
                          "apiVersion": "gateway.networking.k8s.io/v1",
                          "kind": "ReferenceGrant",
                          "metadata": {"name": "gateway-test", "namespace": "kube-system"},
                          "spec": {
                              "from": [{
                                  "group": "gateway.networking.k8s.io",
                                  "kind": "HTTPRoute",
                                  "namespace": "gateway-test",
                              }],
                              "to": [{"group": "", "kind": "Service"}],
                          },
                      },
                  ],
              })
              master1.succeed(f"kubectl apply --filename - <<'EOF'\n{manifests}\nEOF")
              master1.wait_until_succeeds(
                  "kubectl --namespace gateway-system wait gateway gateway-system-public"
                  " --for=condition=Programmed --timeout=10s"
              )
              retry(lambda _: len(gateway_ips()) == 2)
              for machine in cluster + clients:
                  for address in gateway_ips():
                      machine.wait_until_succeeds(
                          f"curl --silent --fail --max-time 5 --header 'Host: coredns.test' {url(address, 80)}/health"
                      )


          with subtest("a NodePort service answers on every node and family, test firewall rules"):
              dual_stack_service("coredns-nodeport", "NodePort")
              node_port = master1.succeed(
                  "kubectl --namespace kube-system get service coredns-nodeport"
                  " --output jsonpath='{.spec.ports[0].nodePort}'"
              ).strip()
              for machine in cluster:
                  # NOTE: kubelet registers the node with its eth1 addr
                  node_ips = master1.succeed(
                      f"kubectl get node {machine.name} --output"
                      " jsonpath='{.status.addresses[?(@.type==\"InternalIP\")].address}'"
                  ).split()
                  assert len(node_ips) == 2, node_ips
                  for address in node_ips:
                      master1.wait_until_succeeds(f"curl --silent --fail {url(address, node_port)}/health")


          def holds(machine: BaseMachine, address: str) -> bool:
              """Whether kube-vip announces the address from this machine"""
              return machine.execute(f"ip address show eth1 | grep --fixed-strings ' {address}/'")[0] == 0


          if len(masters) > 1:
              with subtest("the cluster keeps working when the master holding the virtual ip goes down"):
                  holder = next(master for master in masters if holds(master, "${k8sApiIpHA}"))
                  assert holds(holder, "${k8sApiIpv6HA}")
                  lb_addresses = load_balancer_ips(master1)
                  assert isinstance(holder, QemuMachine)
                  holder.crash()
                  survivors = [master for master in masters if master is not holder]
                  surviving_machines = [machine for machine in cluster if machine is not holder]
                  surviving_names = {machine.name for machine in surviving_machines}

                  for address in ["${k8sApiIpHA}", "[${k8sApiIpv6HA}]"]:
                      survivors[0].wait_until_succeeds(
                          f"kubectl --server https://{address}:6443 get --raw /healthz | grep ok"
                      )

                  # NOTE: loadbalancer stays reachable
                  retry(lambda _: l2_lease_holder(survivors[0]) in surviving_names)
                  for machine in surviving_machines:
                      for address in lb_addresses:
                          machine.wait_until_succeeds(f"curl --silent --fail --max-time 2 {url(address, 10054)}/health")

                  # NOTE: the agents reach the apiserver through the virtual ip,
                  # every survivor has to reconnect once it moves, cilium-dbg
                  # status in its agent checks that
                  for master in survivors:
                      agent = (
                          "kubectl --namespace kube-system get pods --selector k8s-app=cilium"
                          f" --field-selector spec.nodeName={master.name} --output name"
                      )
                      master.wait_until_succeeds(
                          f"kubectl --namespace kube-system exec $({agent}) --container cilium-agent"
                          " -- cilium-dbg status --brief"
                      )
        '';
    };
in
{
  # NOTE: single node cluster that is both master and worker
  vm-k8s-1 = mkTest {
    name = "vm-k8s-1";
    interactiveBootstrap = true;
    nodes = {
      master1 = {
        imports = [
          master
          worker
        ];
      };
      inherit client;
    };
  };

  # NOTE: three masters sharing etcd cluster, each also a worker
  vm-k8s-3 = mkTest {
    name = "vm-k8s-3";
    interactiveBootstrap = true;
    nodes = lib.genAttrs masters (_: {
      imports = [
        clusteredMaster
        worker
      ];
    });
  };

  # NOTE: three masters sharing etcd cluster and two workers
  vm-k8s-5 = mkTest {
    name = "vm-k8s-5";
    nodes = lib.genAttrs masters (_: clusteredMaster) // lib.genAttrs workers (_: worker);
  };
}
