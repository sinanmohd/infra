{
  imports = [
    ./disko.nix
    ./modules/initrd-ssh.nix
    ./modules/network.nix
    ../../modules/common
  ];

  hardware.facter.reportPath = ./facter.json;
  boot.loader.systemd-boot.enable = true;
}
