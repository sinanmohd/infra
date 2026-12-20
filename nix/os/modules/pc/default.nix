{
  config,
  lib,
  pkgs,
  ...
}:
let
  user = config.global.userdata.name;
in
{
  imports = [
    ../common

    ./modules/getty.nix
    ./modules/network.nix
    ./modules/fonts.nix
    ./modules/nopolkit.nix
    ./modules/netbird.nix
  ];
  home-manager.users.${user}.imports = [
    ../../../home/modules/common
    ../../../home/modules/pc
  ];

  zramSwap.enable = true;
  swapDevices = lib.mkDefault [
    {
      device = "/swapfile";
      size = 2048; # 2GB
    }
  ];

  boot = {
    consoleLogLevel = 3;
    kernelPackages = pkgs.linuxPackages_latest;
  };

  services = {
    udev.extraRules =
      let
        cmd = "${pkgs.systemd}/bin/systemctl hibernate";
      in
      ''
        SUBSYSTEM=="power_supply", ATTR{status}=="Discharging", ATTR{capacity}=="[0-5]", RUN+="${cmd}"
      '';

    pipewire = {
      enable = true;
      pulse.enable = true;
      alsa.enable = true;
    };
  };

  documentation.dev.enable = true;
  users.users.${user}.extraGroups = [ "adbusers" ];

  environment = {
    systemPackages = with pkgs; [
      android-tools
      wiremix
      bluetui
    ];
    etc.nixos.source = "${config.users.users.${user}.home}/dev/infra";
  };
}
