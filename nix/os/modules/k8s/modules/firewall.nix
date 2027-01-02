{
  config,
  lib,
  ...
}:
let
  cfg = config.sinan.k8s.firewall;
  sinanK8sCfg = config.sinan.k8s;
  k8sCfg = config.services.kubernetes;
  kubeVipCfg = sinanK8sCfg.kubeVip;

  isMaster = lib.elem "master" k8sCfg.roles;
  isSingleNode = isMaster && lib.length sinanK8sCfg.etcdMembers == 1;
  isNativeRouting = sinanK8sCfg.cilium.values.routingMode or null == "native";

  # NOTE: the node to node interfaces can carry other traffic too, like public
  # LoadBalancer addresses, so traffic between nodes is only let in to a node
  # address or the virtual ip of the apiserver
  nodeDestinations = lib.unique (
    cfg.nodeToNode.addresses
    ++ lib.optionals kubeVipCfg.enable (
      [ kubeVipCfg.address ] ++ lib.optional (kubeVipCfg.addressIpv6 != null) kubeVipCfg.addressIpv6
    )
  );

  portOptions = {
    tcpPorts = lib.mkOption {
      type = lib.types.listOf portType;
      default = [ ];
      example = [
        10124
        "7000-7999"
      ];
      description = ''
        TCP ports and port ranges to let in, on top of the ones the modules of
        `sinan.k8s` add
      '';
    };
    udpPorts = lib.mkOption {
      type = lib.types.listOf portType;
      default = [ ];
      description = ''
        UDP ports and port ranges to let in, on top of the ones the modules of
        `sinan.k8s` add
      '';
    };
  };
  portType = lib.types.either lib.types.port (lib.types.strMatching "[0-9]+-[0-9]+");

  /**
    Keep the addresses of one ip family.

    # Inputs

    `family`

    : `ip` or `ip6`, like nftables names them

    `addresses`

    : IPv4 and IPv6 addresses or CIDRs

    # Type

    ```
    ofFamily :: String -> [String] -> [String]
    ```

    # Examples
    :::{.example}
    ## `ofFamily` usage example

    ```nix
    ofFamily "ip6" [ "10.0.0.1" "fd00::1" ]
    => [ "fd00::1" ]
    ```

    :::
  */
  ofFamily = family: lib.filter (address: lib.hasInfix ":" address == (family == "ip6"));

  /**
    Write an nftables match. Needs at least one element, nftables rejects empty
    sets.

    # Inputs

    `selector`

    : What to match, like `tcp dport`

    `elements`

    : Values to let through, written as they are

    # Type

    ```
    mkMatch :: String -> [String | Int] -> String
    ```

    # Examples
    :::{.example}
    ## `mkMatch` usage example

    ```nix
    mkMatch "tcp dport" [ 53 "7000-7999" ]
    => "tcp dport { 53, 7000-7999 } "
    ```

    :::
  */
  mkMatch = selector: elements: "${selector} { ${lib.concatMapStringsSep ", " toString elements} } ";

  /**
    Write the input rules that let sources in on some ports, one per ip family
    and protocol. Combinations without a source, destination or port get no
    rule.

    # Inputs

    `comment`

    : Comment of the rules

    `interfaces`

    : Interfaces the packets come in on, any when empty

    `sources`

    : Addresses or CIDRs the packets come from

    `destinations`

    : Addresses or CIDRs the packets go to, any when empty

    `ports`

    : Set with the `tcpPorts` and `udpPorts` to let in

    # Type

    ```
    mkRules :: AttrSet -> String
    ```

    # Examples
    :::{.example}
    ## `mkRules` usage example

    ```nix
    mkRules {
      comment = "node to node";
      interfaces = [ "eth1" ];
      sources = [ "10.0.0.1" "fd00::1" ];
      ports = {
        tcpPorts = [ 6443 "7000-7999" ];
        udpPorts = [ 8472 ];
      };
    }
    => ''
      iifname { "eth1" } ip saddr { 10.0.0.1 } tcp dport { 6443, 7000-7999 } accept comment "node to node"
      iifname { "eth1" } ip saddr { 10.0.0.1 } udp dport { 8472 } accept comment "node to node"
      iifname { "eth1" } ip6 saddr { fd00::1 } tcp dport { 6443, 7000-7999 } accept comment "node to node"
      iifname { "eth1" } ip6 saddr { fd00::1 } udp dport { 8472 } accept comment "node to node"
    ''
    ```

    :::
  */
  mkRules =
    {
      comment,
      interfaces,
      sources,
      destinations ? [ ],
      ports,
    }:
    lib.concatStrings (
      lib.mapCartesianProduct
        (
          { family, protocol }:
          let
            saddr = ofFamily family sources;
            daddr = ofFamily family destinations;
            dport = lib.unique ports."${protocol}Ports";
            hasDestination = destinations == [ ] || daddr != [ ];
          in
          lib.optionalString (saddr != [ ] && hasDestination && dport != [ ]) (
            lib.optionalString (interfaces != [ ]) (
              mkMatch "iifname" (map (interface: ''"${interface}"'') interfaces)
            )
            + mkMatch "${family} saddr" saddr
            + lib.optionalString (daddr != [ ]) (mkMatch "${family} daddr" daddr)
            + mkMatch "${protocol} dport" dport
            + "accept comment \"${comment}\"\n"
          )
        )
        {
          family = [
            "ip"
            "ip6"
          ];
          protocol = [
            "tcp"
            "udp"
          ];
        }
    );
in
{
  options.sinan.k8s.firewall = {
    enable =
      lib.mkEnableOption ''
        the firewall rules that let the pods and nodes of the cluster reach this
        node, on the ports of what it runs. Nothing outside the cluster is let
        in''
      // {
        default = true;
      };

    podToNode = portOptions;

    nodeToNode = portOptions // {
      interfaces = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = sinanK8sCfg.cilium.values.devices or [ ];
        defaultText = lib.literalExpression "config.sinan.k8s.cilium.values.devices or [ ]";
        example = [ "eth1" ];
        description = ''
          Interfaces the other nodes come in on, and with native routing their
          pods too. When empty, nodes are let in on every interface.
        '';
      };

      addresses = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        example = [
          "192.168.1.1"
          "fd00::1"
        ];
        description = ''
          IPv4 and IPv6 addresses of every node, masters included. No rule is
          added when empty.
        '';
      };
    };
  };

  config = lib.mkIf sinanK8sCfg.enable {
    assertions = [
      {
        assertion = cfg.enable && !isSingleNode -> cfg.nodeToNode.addresses != [ ];
        message = ''
          sinan.k8s.firewall.nodeToNode.addresses must be set in a cluster of
          several nodes. The firewall only lets the other nodes in from these
          addresses
        '';
      }
      {
        assertion =
          cfg.enable && !isSingleNode && k8sCfg.kubelet.enable && isNativeRouting
          -> cfg.nodeToNode.interfaces != [ ];
        message = ''
          sinan.k8s.cilium.values.devices or
          sinan.k8s.firewall.nodeToNode.interfaces must be set when a cluster of
          several nodes uses native routing. Pods of the other nodes come in on
          these interfaces, the firewall has to let them in
        '';
      }
    ];

    networking = lib.mkIf cfg.enable {
      nftables.enable = true;

      firewall.extraInputRules = lib.concatStrings [
        (mkRules {
          comment = "k8s node to node";
          interfaces = cfg.nodeToNode.interfaces;
          sources = cfg.nodeToNode.addresses;
          destinations = nodeDestinations;
          ports = cfg.nodeToNode;
        })
        (mkRules {
          comment = "k8s pod to node";
          interfaces = [
            "lxc*"
            "cilium_*"
          ]
          # NOTE: with native routing, pods of the other nodes come in on the
          # interfaces of the nodes, otherwise on cilium_vxlan
          ++ lib.optionals isNativeRouting cfg.nodeToNode.interfaces;
          sources = [
            sinanK8sCfg.ipv4.podCidr
          ]
          ++ lib.optional sinanK8sCfg.ipv6.enable sinanK8sCfg.ipv6.podCidr;
          ports = cfg.podToNode;
        })
        # NOTE: without native routing, cilium masquerades pods that dial
        # another node to the ip of their own node
        (lib.optionalString (!isNativeRouting) (mkRules {
          comment = "k8s masqueraded pod to node";
          interfaces = cfg.nodeToNode.interfaces;
          sources = cfg.nodeToNode.addresses;
          destinations = nodeDestinations;
          ports = cfg.podToNode;
        }))
      ];
    };
  };
}
