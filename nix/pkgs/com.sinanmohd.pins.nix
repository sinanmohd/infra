# WARN: renovate bumps the versions here and nix-fix-hash then rewrites the
# hashes, see renovate.json5. For that to work every fetch needs its version
# in the derivation name, otherwise the old hash still resolves to the old
# store path and passes, and a hash must not appear twice in the repo
{
  pkgs,
  lib,
  fetchurl,
  fetchFromGitHub,
  fetchPnpmDeps,
  pnpm_12,
  runCommand,
  kubernetes-helm,
  ociImagePull,
  nix-kube-generators,
}:
let
  kubelib = nix-kube-generators.lib { inherit pkgs; };

  /**
    Read the first document of a yaml file, which may be the output of a
    derivation.

    # Inputs

    `file`

    : Path to the yaml

    # Type

    ```
    readYaml :: Path -> AttrSet
    ```
  */
  readYaml = file: lib.head (kubelib.fromYAML (builtins.readFile file));

  /**
    Pull an image the way the values of a chart describe it.

    # Inputs

    `image`

    : Image from the values, the `digest` is optional

    `hashes`

    : Hash of the pulled image per go architecture (`amd64`, `arm64`)

    # Type

    ```
    pullChartImage :: { repository :: String; tag :: String; digest :: String; } -> { [String] :: String } -> Derivation
    ```
  */
  pullChartImage =
    image: hashes:
    ociImagePull {
      name = image.repository;
      inherit (image) tag;
      digest = image.digest or null;
      inherit hashes;
    };
in
rec {
  ciliumChart = kubelib.downloadHelmChart {
    repo = "https://helm.cilium.io";
    chart = "cilium";
    # renovate: datasource=helm depName=cilium registryUrl=https://helm.cilium.io pin=ciliumChart
    version = "1.20.6";
    chartHash = "sha256-ZWLY1U7HEFKuehY6Gv8pfehaN0ZPhBX8Rqe+kCwfxKo=";
  };
  ciliumImages =
    let
      ciliumValues = readYaml "${ciliumChart}/values.yaml";
    in
    {
      cilium = pullChartImage ciliumValues.image {
        amd64 = "sha256-/gXMQsk4X+gl1dwb5i1taFVkTsYk9m2dq2tGU7Lg4I4=";
        arm64 = "sha256-c2H1vYw1MdYqYjkRLooB04MWh4mJTk6eMSOWGnNtH8Q=";
      };

      # NOTE: the chart adds the cloud to the name, generic is for no cloud
      operator =
        pullChartImage
          (
            ciliumValues.operator.image
            // {
              repository = "${ciliumValues.operator.image.repository}-generic";
              digest = ciliumValues.operator.image.genericDigest;
            }
          )
          {
            amd64 = "sha256-UXjGu3pM6hrgiUSK2jIoX9y/II4Ex1/IGbapQ9u6pjc=";
            arm64 = "sha256-AbF9c5HIIVEzN0Sx1diplxEsNp79LT/K4pYF4zuMnyA=";
          };

      hubbleRelay = pullChartImage ciliumValues.hubble.relay.image {
        amd64 = "sha256-yPy2gMTWeLu5iinNYXibcn1bEvRKU2AfY/Wf7Q0y7Gg=";
        arm64 = "sha256-chIqKvsOWIi6wfiEpuKEDAaboYaDE3bojY1UuaYC1Mo=";
      };

      hubbleUi = pullChartImage ciliumValues.hubble.ui.frontend.image {
        amd64 = "sha256-/OfNN4Am0ZkW+bMbcKz8mJCQQaoX9CWrxi/8EOoVsCg=";
        arm64 = "sha256-b8pPVqOv19bcGnCtpDF9cmt+IWQsLfGc0xP2/xXtfuw=";
      };

      hubbleUiBackend = pullChartImage ciliumValues.hubble.ui.backend.image {
        amd64 = "sha256-Ut+GV99ZThrBlCpyvl02JrMU6pA/IaYw/cjDz2oXhPE=";
        arm64 = "sha256-2Ngz7Sbo3NJSwWsEV8qYbUraU1JCC6QaSRQW5abbiu0=";
      };

      certgen = pullChartImage ciliumValues.certgen.image {
        amd64 = "sha256-mDjxS+cRLni7Ic5jqKPh7fkK/5DkO7OET/OwupIX/30=";
        arm64 = "sha256-J1x5B8bAVBQ1nDV+6mcRapS1qRWQu4lNnCc13wQZ6vg=";
      };

      envoy = pullChartImage ciliumValues.envoy.image {
        amd64 = "sha256-Rgs4pNVSprCXxY6PIf0ZLHGbw1tpXJjOxDKGKsLryos=";
        arm64 = "sha256-PKZRnm5ekEF4Ai7g7U2j9Q1e9bYxXmx9G7N7zpzkKyI=";
      };
    };

  kubeVipChart = kubelib.downloadHelmChart {
    repo = "https://kube-vip.github.io/helm-charts";
    chart = "kube-vip";
    # renovate: datasource=helm depName=kube-vip registryUrl=https://kube-vip.github.io/helm-charts pin=kubeVipChart
    version = "0.11.2";
    chartHash = "sha256-ZGRBTyhoRAzCUMABF/EB5Zuxwf7FNwoNGp+cFOxwrb0=";
  };
  kubeVipImages =
    let
      kubeVipValues = readYaml "${kubeVipChart}/values.yaml";
      kubeVipMeta = readYaml "${kubeVipChart}/Chart.yaml";
    in
    {
      kubeVip = pullChartImage (kubeVipValues.image // { tag = kubeVipMeta.appVersion; }) {
        amd64 = "sha256-THDoRl3Nc2qkDpQKMSGaS8SwxkJTffzAMl75YKV3qZg=";
        arm64 = "sha256-/YwpG36aQXK6kqZDVPO4yGafJ3HkEIyuonb92B+GE14=";
      };
    };

  piraeusOperatorChart = kubelib.downloadHelmChart {
    repo = "oci://ghcr.io/piraeusdatastore/piraeus-operator";
    chart = "piraeus";
    # renovate: datasource=docker depName=ghcr.io/piraeusdatastore/piraeus-operator/piraeus pin=piraeusOperatorChart
    version = "2.12.1";
    chartHash = "sha256-shZtaHyIOPKDeEKmVca1ONQBIk0VRUPjwM6DeYALOps=";
  };
  piraeusOperatorImages =
    let
      piraeusValues = readYaml "${piraeusOperatorChart}/values.yaml";
      piraeusMeta = readYaml "${piraeusOperatorChart}/Chart.yaml";

      # NOTE: images the operator deploys are kept in templates instead of vals
      imageConfig = readYaml (
        runCommand "piraeus-operator-image-config.yaml" { nativeBuildInputs = [ kubernetes-helm ]; } ''
          helm template piraeus ${piraeusOperatorChart} --show-only templates/config.yaml > $out
        ''
      );
      components = lib.pipe imageConfig.data [
        lib.attrValues
        (map (file: lib.head (kubelib.fromYAML file)))
        (map (
          registry:
          lib.mapAttrs (_: component: {
            repository = "${registry.base}/${component.image}";
            inherit (component) tag;
          }) registry.components
        ))
        lib.mergeAttrsList
      ];
    in
    {
      operator = pullChartImage (piraeusValues.operator.image // { tag = piraeusMeta.appVersion; }) {
        amd64 = "sha256-+AmPH3yPDI+I5lLctlSr6M0AwHVAEJjVkqQJCkmVE6w=";
        arm64 = "sha256-X2PD+Sbif+2fCMh7ngtdtKwvLPq4E6VVkhUpazmEMjc=";
      };

      linstor-controller = pullChartImage components.linstor-controller {
        amd64 = "sha256-tFcyYn27i6ms6TZ5FStb8cgivD2KxTs6VGq9oHoXp+Q=";
        arm64 = "sha256-zTQkb4j5ITPuthqvjgNyQDEyJStS1QMCWZHJYXv/tvA=";
      };

      linstor-csi = pullChartImage components.linstor-csi {
        amd64 = "sha256-s3QjFZrsJUqBXJVW9zO1Axapkl3vsoAMmYYqhbBStOE=";
        arm64 = "sha256-l7eog06kW9C6baRQ237PV/QCs21WXGgLiigdbcLyAJ0=";
      };

      nfs-server = pullChartImage components.nfs-server {
        amd64 = "sha256-vdFxqZfozv2vu+iyOr+ReVxEB+HSrAErdI17tU3GGVE=";
        arm64 = "sha256-jiYMl3amTi7reiY3s0wyrnTQfWWvulHjnB2HoP9eT+0=";
      };

      drbd-reactor = pullChartImage components.drbd-reactor {
        amd64 = "sha256-DJ1KH07k2P+zXASkMdNTVLjrABmhjFvO18yjm8fu4+U=";
        arm64 = "sha256-ZdjXy42EWfnQcDkDzbHBX6xt/Waul08JRTUgN973QQM=";
      };

      ha-controller = pullChartImage components.ha-controller {
        amd64 = "sha256-rLwRje182QuCA/euQmT5YnwbK6DV1fcomR/qUBiTha4=";
        arm64 = "sha256-48P1CLxz0KAS5PG39IAjw9mTWe1gOqOqDQLA37M5tNU=";
      };

      drbd-shutdown-guard = pullChartImage components.drbd-shutdown-guard {
        amd64 = "sha256-qstOGmNlaMt4euz4ZCVPeqlMeD3Zy0gLxMfEPmumcss=";
        arm64 = "sha256-GcYYt2x5T6b03+O4vCLMmdSVAbQKNSlRAOaWU6IJsIw=";
      };

      linstor-affinity-controller = pullChartImage components.linstor-affinity-controller {
        amd64 = "sha256-iBs+wAzDC7FiqMpK54t0tRZjmCoqh+nv/WhvauFgl7I=";
        arm64 = "sha256-dpFwqHSVsaeE7l7YtL4FrpaejKCiObFJY8AydIKT81M=";
      };

      csi-attacher = pullChartImage components.csi-attacher {
        amd64 = "sha256-Cl9Q85oaLaHn5qrwLwFG+KZE/xVYZr/B7ZZcSLXFt40=";
        arm64 = "sha256-8Tdl2OGMFleabcrjIeaev7s+bua5it+XqbUwQoolQxA=";
      };

      csi-livenessprobe = pullChartImage components.csi-livenessprobe {
        amd64 = "sha256-2MhW8hOLWdqE6o/hLxbaVlGSMIFi83LEOp/lae+rqVs=";
        arm64 = "sha256-pJyh3rWf42lZKN5FGPiN9t++iP1iOIOyirCWkzamOsk=";
      };

      csi-provisioner = pullChartImage components.csi-provisioner {
        amd64 = "sha256-Yc6ILPhfVEtTt0YqpnQ9rjkzQpow5E67/7IV+9OabYQ=";
        arm64 = "sha256-RMH8UQBi1h7Vjk7BJe8RNU/dDzhJ7Qx+KUtsINVupOU=";
      };

      csi-snapshotter = pullChartImage components.csi-snapshotter {
        amd64 = "sha256-+qJv7DzkpRtDqeTxJCZNsDNBsccBWfk+/j+Zw2NSuq0=";
        arm64 = "sha256-88XDBmPO0At5XDf7zJUfpOwsVwq216LMC/7cxTABfHM=";
      };

      csi-resizer = pullChartImage components.csi-resizer {
        amd64 = "sha256-MjgLKOg4Tw5v9eepko1Gkw7SuwgIW2lf4fYkV9zZo3k=";
        arm64 = "sha256-EXLI9DWaIF10DdVRkcxwhfXQXmxcmngKMrLwAyZki8o=";
      };

      csi-node-driver-registrar = pullChartImage components.csi-node-driver-registrar {
        amd64 = "sha256-3AJUQwa4Uqf9LyFS9OPnClKYc3lMaASZ/qbjYdk7N6Y=";
        arm64 = "sha256-s1+tM4ZyzqxXIOFKT7HbxtzoNHlKt8Tuluh35lgKEmM=";
      };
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

  helmSecretsPlugins =
    let
      # renovate: datasource=github-releases depName=jkroepke/helm-secrets extractVersion=^v(?<version>.+)$ pin=helmSecretsPlugins
      helmSecretsVersion = "4.7.12";
      release = "https://github.com/jkroepke/helm-secrets/releases/download/v${helmSecretsVersion}";
    in
    {
      secrets = fetchurl {
        url = "${release}/secrets-${helmSecretsVersion}.tgz";
        passthru.version = helmSecretsVersion;
        hash = "sha256-xiKOAGSh2vXdWoTINwz/vPl2i5OhSnnerT5ijw3cEeg=";
      };
      secrets-getter = fetchurl {
        url = "${release}/secrets-getter-${helmSecretsVersion}.tgz";
        hash = "sha256-IpJpWe5m7UZ7JWEVajtoctxZx9ENCeKcZiQU1aW6Hhc=";
      };
      secrets-post-renderer = fetchurl {
        url = "${release}/secrets-post-renderer-${helmSecretsVersion}.tgz";
        hash = "sha256-n8AdeosidmXXQjQVCcG/ScTsl4Te0MtFzUTdv2CRuUQ=";
      };
    };

  keycloakifyEditor =
    let
      # renovate: datasource=github-tags depName=Oussemasahbeni/keycloakify-editor extractVersion=^v(?<version>.+)$ pin=keycloakifyEditor
      keycloakifyEditorVersion = "250005.0.0";
    in
    rec {
      src = fetchFromGitHub {
        name = "keycloakify-editor-${keycloakifyEditorVersion}";
        owner = "Oussemasahbeni";
        repo = "keycloakify-editor";
        tag = "v${keycloakifyEditorVersion}";
        passthru.version = keycloakifyEditorVersion;
        hash = "sha256-x+TqOlAH25sYt3csImY8VJqxqcOG+MUzI2uyeJ2sj9E=";
      };
      pnpmDeps = fetchPnpmDeps {
        pname = src.name;
        inherit src;
        pnpm = pnpm_12;
        pnpmWorkspaces = [ "@keycloakify-editor/shadcn-theme" ];
        fetcherVersion = 5;
        hash = "sha256-BlYJPhocFUw9NBveJ9zta7h27RuOHgw+DXqFRNB3kbY=";
      };
    };

  keycloakify =
    let
      # renovate: datasource=npm depName=keycloakify pin=keycloakify
      keycloakifyVersion = "11.16.8";
    in
    fetchurl {
      url = "https://registry.npmjs.org/keycloakify/-/keycloakify-${keycloakifyVersion}.tgz";
      passthru.version = keycloakifyVersion;
      hash = "sha256-eFbe+UhLNTiIutfOhOzEtbPsO8NvXofTNLtzVygoLyQ=";
    };

  corednsImage = ociImagePull {
    name = "registry.k8s.io/coredns/coredns";
    # renovate: datasource=docker depName=registry.k8s.io/coredns/coredns pin=corednsImage
    tag = "v1.15.0";
    digest = "sha256:0a9d8c8ddf34347eb59aad9a8784f0710de88d6d112726d11d271f9bc6daca26";
    hashes = {
      amd64 = "sha256-TPyjaXXzqJrqsmcyvxBRvoW1s8prNlfpZeCR8tU9L3E=";
      arm64 = "sha256-JF15QfOtPHY3G/H2HQEjosKwP4IlU0MX4aO40WqZ8Ak=";
    };
  };
}
