{
  imports = [
    ./disko.nix
    ./modules/boot.nix
    ./modules/initrd-ssh.nix
    ./modules/k8s.nix
    ./modules/network.nix
    ../../modules/server
    ../../modules/common
  ];

  networking.hostName = "ovy";
  hardware.facter.reportPath = ./facter.json;
}
