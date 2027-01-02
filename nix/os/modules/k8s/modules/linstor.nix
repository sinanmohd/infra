{
  config,
  lib,
  ...
}:
let
  cfg = config.sinan.k8s.linstor;
  k8sCfg = config.services.kubernetes;
in
{
  options.sinan.k8s.linstor = {
    enable = lib.mkEnableOption ''
      LINSTOR block storage through the Piraeus operator, replicated or
      local, on the LVM volume group of every node'';
  };

  config = lib.mkIf (config.sinan.k8s.enable && cfg.enable) {
    boot = lib.mkIf k8sCfg.kubelet.enable {
      extraModulePackages = [ config.boot.kernelPackages.drbd ];
      kernelModules = [
        "drbd"
        "drbd_transport_tcp"
        "nfsv4"
      ];
      # NOTE: recommended by LINSTOR for hosts that load drbd themselves,
      # https://piraeus.io/docs/stable/how-to/talos/
      extraModprobeConfig = ''
        options drbd usermode_helper=disabled
      '';
    };

    sinan.k8s.firewall = lib.mkIf k8sCfg.kubelet.enable {
      # NOTE: node -> node
      # - 7000-7999 DRBD, port range LINSTOR hands out to resources
      nodeToNode.tcpPorts = [ "7000-7999" ];

      # NOTE: pod -> node
      # - 3366 linstor satellite, linstor-controller/linstor-controller dials it
      # - 3367 linstor satellite with tls, linstor-controller/linstor-controller
      #   dials it
      # - 9942 drbd-reactor on the satellite, monitoring/vmagent scrapes it
      podToNode.tcpPorts = [
        3366
        3367
        9942
      ];
    };
  };
}
