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

    networking.firewall = lib.mkIf (config.sinan.k8s.openFirewall && k8sCfg.kubelet.enable) {
      # NOTE: the controller reaches the satellites on 3366 (3367 with tls)
      allowedTCPPorts = [
        3366
        3367
      ];
      # NOTE: DRBD port range LINSTOR hands out to resources
      allowedTCPPortRanges = [
        {
          from = 7000;
          to = 7999;
        }
      ];
    };
  };
}
