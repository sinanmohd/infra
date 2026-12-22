{
  lib,
  pkgs,
  nix-kube-generators,
}:
let
  kubelib = nix-kube-generators.lib { inherit pkgs; };
in

/**
  Render a Helm chart and key its resources by chart, kind and name, the
  shape `services.kubernetes.addonManager.bootstrapAddons` takes. The
  chart is rendered while evaluating (import from derivation).

  # Inputs

  `helmArgs`

  : Arguments of `kubelib.buildHelmChart`

  # Type

  ```
  mkChartAddons :: AttrSet -> AttrSet
  ```

  # Examples
  :::{.example}
  ## `mkChartAddons` usage example

  ```nix
  mkChartAddons { name = "kube-vip"; chart = ...; values = ...; }
  => {
    kube-vip-daemonset-kube-vip = { kind = "DaemonSet"; ... };
    kube-vip-clusterrole-kube-vip = { kind = "ClusterRole"; ... };
    ...
  }
  ```

  :::
*/
helmArgs:
lib.pipe helmArgs [
  kubelib.fromHelm
  (map (resource: {
    name = lib.toLower "${helmArgs.name}-${resource.kind}-${resource.metadata.name}";
    value = resource;
  }))
  lib.listToAttrs
]
