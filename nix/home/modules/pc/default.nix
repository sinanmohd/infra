{ pkgs, ... }:
{
  imports = [
    ./modules/vaultwarden.nix
    ./modules/podman.nix
    ./modules/keyring.nix
    ./modules/k8s
    ./modules/agents
    ../../../global/modules/common
  ];

  home.packages = with pkgs; [
    ffmpeg
    mosh
    deploy-rs
  ];
}
