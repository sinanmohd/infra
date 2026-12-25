# WARN: renovate bumps the versions here and nix-fix-hash then rewrites the
# hashes, see renovate.json5. For that to work every fetch needs its version
# in the derivation name, otherwise the old hash still resolves to the old
# store path and passes, and a hash must not appear twice in the repo
{
  pkgs,
  fetchurl,
  nix-kube-generators,
}:
let
  kubelib = nix-kube-generators.lib { inherit pkgs; };
in
{
  ciliumChart = kubelib.downloadHelmChart {
    repo = "https://helm.cilium.io";
    chart = "cilium";
    # renovate: datasource=helm depName=cilium registryUrl=https://helm.cilium.io pin=ciliumChart
    version = "1.20.6";
    chartHash = "sha256-ZWLY1U7HEFKuehY6Gv8pfehaN0ZPhBX8Rqe+kCwfxKo=";
  };

  kubeVipChart = kubelib.downloadHelmChart {
    repo = "https://kube-vip.github.io/helm-charts";
    chart = "kube-vip";
    # renovate: datasource=helm depName=kube-vip registryUrl=https://kube-vip.github.io/helm-charts pin=kubeVipChart
    version = "0.11.2";
    chartHash = "sha256-ZGRBTyhoRAzCUMABF/EB5Zuxwf7FNwoNGp+cFOxwrb0=";
  };

  # NOTE: the version is on the chart for the linstor test, which seeds the
  # operator image of the same version
  piraeusOperatorChart =
    let
      # renovate: datasource=docker depName=ghcr.io/piraeusdatastore/piraeus-operator/piraeus pin=piraeusOperatorChart
      piraeusOperatorVersion = "2.12.1";
    in
    (kubelib.downloadHelmChart {
      repo = "oci://ghcr.io/piraeusdatastore/piraeus-operator";
      chart = "piraeus";
      version = piraeusOperatorVersion;
      chartHash = "sha256-shZtaHyIOPKDeEKmVca1ONQBIk0VRUPjwM6DeYALOps=";
    })
    // {
      version = piraeusOperatorVersion;
    };
  linstorClusterChart = kubelib.downloadHelmChart {
    repo = "https://piraeus.io/helm-charts";
    chart = "linstor-cluster";
    # renovate: datasource=helm depName=linstor-cluster registryUrl=https://piraeus.io/helm-charts pin=linstorClusterChart
    version = "1.3.2";
    chartHash = "sha256-EoJ0xZYOcIeM9TU4g8plUwrvxP3aewfiynQ2/7djXco=";
  };

  gatewayApiCrds =
    let
      # renovate: datasource=github-releases depName=kubernetes-sigs/gateway-api pin=gatewayApiCrds
      gatewayApiVersion = "v1.7.1";
    in
    fetchurl {
      name = "gateway-api-crds-${gatewayApiVersion}.yaml";
      url = "https://github.com/kubernetes-sigs/gateway-api/releases/download/${gatewayApiVersion}/standard-install.yaml";
      hash = "sha256-z56iodU67Gi6zGzEeYXN2BQ7b7IX725pRGk1Vay2f1Q=";
    };
  prometheusOperatorCrds =
    let
      # renovate: datasource=github-releases depName=prometheus-operator/prometheus-operator pin=prometheusOperatorCrds
      prometheusOperatorVersion = "v0.96.0";
    in
    fetchurl {
      name = "prometheus-operator-crds-${prometheusOperatorVersion}.yaml";
      url = "https://github.com/prometheus-operator/prometheus-operator/releases/download/${prometheusOperatorVersion}/stripped-down-crds.yaml";
      hash = "sha256-QWL5MpVGk7F3FBCjxbyNzzTa37fw+pJ82OYfa6d6/To=";
    };
}
