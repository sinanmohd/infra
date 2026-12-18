{
  lib,
  pkgs,
  extendModules,
  ...
}:
let
  unwrapped =
    (extendModules {
      modules = [
        {
          disabledModules = [ ./boot.nix ];
          boot.loader.systemd-boot.enable = true;
        }
      ];
    }).config.system.build.installBootLoader;
in
{
  boot = {
    loader.systemd-boot.enable = true;
    kernelPackages = pkgs.linuxPackages_latest;
  };

  # HACK: bootctl refuses the ESP on mdraid since it is not a gpt
  # partition, the relax flag skips that check. metadata 1.0 keeps the
  # raid superblock at the end, so the firmware still sees plain vfat
  system.build.installBootLoader = lib.mkForce (
    pkgs.writeShellScript "install-bootloader-relaxed-esp" ''
      SYSTEMD_RELAX_ESP_CHECKS=1 exec ${unwrapped} "$@"
    ''
  );
}
