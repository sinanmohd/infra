{
  imports = [
    ./modules/addons-yaml.nix
    ./modules/bootstrap.nix
    ./modules/cert-toolkit
    ./modules/k8s.nix
    ./modules/kube-vip.nix
    ./modules/cilium.nix
  ];
}
