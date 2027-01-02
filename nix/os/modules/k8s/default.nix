{
  imports = [
    ./modules/bootstrap.nix
    ./modules/cert-toolkit
    ./modules/k8s.nix
    ./modules/kube-vip.nix
    ./modules/cilium.nix
    ./modules/linstor.nix
    ./modules/firewall.nix
    ./modules/agent.nix
  ];
}
