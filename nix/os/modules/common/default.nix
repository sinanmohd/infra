{
  config,
  pkgs,
  lib,
  inputsSinan,
  ...
}:
let
  user = config.global.userdata.name;
in
{
  disabledModules = [
    "services/networking/pppd.nix"
  ];
  imports = [
    ../../../global/modules/common

    ./modules/nix.nix
    ./modules/user.nix
    ./modules/shell.nix
    ./modules/pppd.nix
    ./modules/network.nix
  ];

  home-manager.users.${user}.imports = [
    ../../../home/modules/common
  ];
  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    extraSpecialArgs = { inherit inputsSinan; };
  };
  # required by installed Home Manager via its NixOS module + useUserPackages = true
  environment.pathsToLink = [
    "/share/applications"
    "/share/xdg-desktop-portal"
  ];

  # NOTE: required by xdg-document-portal (nixpak), aslo
  # kdeconnect unmounts sshfs with the fuse2 `fusermount -u`, without it
  # a dropped connection leaves a stale mount that breaks every later mount
  # with "Transport endpoint is not connected"
  security.wrappers =
    lib.genAttrs
      [
        "fusermount"
        "fusermount3"
      ]
      (_: {
        source = "${pkgs.fuse3}/bin/fusermount3";
        setuid = true;
        owner = "root";
        group = "root";
      });

  system.stateVersion = "26.05";
  time.timeZone = "Asia/Kolkata";
  sops.age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
  programs.nix-index-database.comma.enable = true;
  programs.nix-index = {
    enableBashIntegration = false;
    enableFishIntegration = false;
    enableZshIntegration = false;
  };

  networking.nftables.enable = lib.mkDefault true;

  zramSwap.enable = true;
  swapDevices = lib.mkDefault [
    {
      device = "/swapfile";
      size = 2048; # 2GB
    }
  ];

  boot = {
    loader.timeout = 0;
    tmp.cleanOnBoot = true;
  };

  services.udev.extraRules =
    let
      cmd = "${pkgs.systemd}/bin/systemctl hibernate";
    in
    ''
      SUBSYSTEM=="power_supply", ATTR{status}=="Discharging", ATTR{capacity}=="[0-5]", RUN+="${cmd}"
    '';
}
