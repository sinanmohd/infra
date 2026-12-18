{
  imports = [
    ./disko.nix
    ./modules/boot.nix
    ./modules/initrd-ssh.nix
    ./modules/network.nix
    ../../modules/common
  ];

  hardware.facter.reportPath = ./facter.json;
}
