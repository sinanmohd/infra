{
  lib,
  runCommand,
  nix2container,
  age,
  curl,
  kubectl,
  kustomize-sops,
  sops,
  vals,
  pins,
}:
let
  root = runCommand "argocd-tools-root" { } ''
    tools=$out/gitops-tools
    mkdir -p $tools/helm-plugins $tools/sbin

    ${lib.concatMapStrings (plugin: ''
      tar --extract --file ${plugin} --directory $tools/helm-plugins
    '') (lib.attrValues pins.helmSecretsPlugins)}
    ln -s /gitops-tools/helm-plugins/secrets/scripts/wrapper/helm.sh $tools/sbin/helm
    ln -s ${lib.getExe' kustomize-sops "ksops"} $tools/sbin/ksops

    ln -s ${lib.getExe age} $tools/age
    ln -s ${lib.getExe curl} $tools/curl
    ln -s ${lib.getExe kubectl} $tools/kubectl
    ln -s ${lib.getExe sops} $tools/sops
    ln -s ${lib.getExe vals} $tools/vals
  '';
in
# NOTE: holds only files for the argocd repo server to mount, not meant to run
nix2container.buildImage {
  name = "registry.sinanmohd.com/public/argocd-tools";
  # NOTE: ci adds the commit time as prefix
  tag = "${pins.helmSecretsPlugins.secrets.version}-${kustomize-sops.version}";
  copyToRoot = root;
}
