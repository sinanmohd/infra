# WARN: renovate bumps the versions here and nix-fix-hash then rewrites the
# hashes, see renovate.json5. For that to work every fetch needs its version
# in the derivation name, otherwise the old hash still resolves to the old
# store path and passes, and a hash must not appear twice in the repo
{
  pkgs,
  fetchurl,
  ociImagePull,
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

  # NOTE: the image tags and digests below are the ones this chart release
  # pins, bump them together
  ciliumImages = {
    cilium = ociImagePull {
      name = "quay.io/cilium/cilium";
      tag = "v1.20.6";
      digest = "sha256:1c74d06a0214bb81b427a4b1f975834664348aad8519b0a1b070b90a0db6fee7";
      hashes = {
        amd64 = "sha256-/gXMQsk4X+gl1dwb5i1taFVkTsYk9m2dq2tGU7Lg4I4=";
        arm64 = "sha256-c2H1vYw1MdYqYjkRLooB04MWh4mJTk6eMSOWGnNtH8Q=";
      };
    };

    operator = ociImagePull {
      name = "quay.io/cilium/operator-generic";
      tag = "v1.20.6";
      digest = "sha256:f921e4fa5085f5b9f4d58778e41abe523c67ddc06903968c28554506fb37ad6c";
      hashes = {
        amd64 = "sha256-UXjGu3pM6hrgiUSK2jIoX9y/II4Ex1/IGbapQ9u6pjc=";
        arm64 = "sha256-AbF9c5HIIVEzN0Sx1diplxEsNp79LT/K4pYF4zuMnyA=";
      };
    };

    hubbleRelay = ociImagePull {
      name = "quay.io/cilium/hubble-relay";
      tag = "v1.20.6";
      digest = "sha256:7fbe96cdbc3662a598a8dfb3e547f877822402a108b617d757041d0f1a0166b6";
      hashes = {
        amd64 = "sha256-yPy2gMTWeLu5iinNYXibcn1bEvRKU2AfY/Wf7Q0y7Gg=";
        arm64 = "sha256-chIqKvsOWIi6wfiEpuKEDAaboYaDE3bojY1UuaYC1Mo=";
      };
    };

    hubbleUi = ociImagePull {
      name = "quay.io/cilium/hubble-ui";
      tag = "v0.13.7";
      digest = "sha256:1773bca237e3fc3d922b50f6d0e40ef17f8eca3fe5cd1abc6620eef88a640346";
      hashes = {
        amd64 = "sha256-/OfNN4Am0ZkW+bMbcKz8mJCQQaoX9CWrxi/8EOoVsCg=";
        arm64 = "sha256-b8pPVqOv19bcGnCtpDF9cmt+IWQsLfGc0xP2/xXtfuw=";
      };
    };

    hubbleUiBackend = ociImagePull {
      name = "quay.io/cilium/hubble-ui-backend";
      tag = "v0.13.7";
      digest = "sha256:e47a10fb74ee01ac6230895dafb2f180558fbfc4ff3cc0409e767ee995525b0f";
      hashes = {
        amd64 = "sha256-Ut+GV99ZThrBlCpyvl02JrMU6pA/IaYw/cjDz2oXhPE=";
        arm64 = "sha256-2Ngz7Sbo3NJSwWsEV8qYbUraU1JCC6QaSRQW5abbiu0=";
      };
    };

    certgen = ociImagePull {
      name = "quay.io/cilium/certgen";
      tag = "v0.4.15";
      digest = "sha256:2f3b4dc1b2e16e57622a600922bb21d04f17448b68bae494c0c427f6b38fabf4";
      hashes = {
        amd64 = "sha256-mDjxS+cRLni7Ic5jqKPh7fkK/5DkO7OET/OwupIX/30=";
        arm64 = "sha256-J1x5B8bAVBQ1nDV+6mcRapS1qRWQu4lNnCc13wQZ6vg=";
      };
    };

    envoy = ociImagePull {
      name = "quay.io/cilium/cilium-envoy";
      tag = "v1.39.6-1797429936-be3ad306cce229ce1db92133f22896ce20ebaae8";
      digest = "sha256:1e8c95f83ea8b4837790e8277d0cacf585e8dfca29bcb0807967bc1a2c6e8411";
      hashes = {
        amd64 = "sha256-Rgs4pNVSprCXxY6PIf0ZLHGbw1tpXJjOxDKGKsLryos=";
        arm64 = "sha256-PKZRnm5ekEF4Ai7g7U2j9Q1e9bYxXmx9G7N7zpzkKyI=";
      };
    };
  };

  kubeVipChart = kubelib.downloadHelmChart {
    repo = "https://kube-vip.github.io/helm-charts";
    chart = "kube-vip";
    # renovate: datasource=helm depName=kube-vip registryUrl=https://kube-vip.github.io/helm-charts pin=kubeVipChart
    version = "0.11.2";
    chartHash = "sha256-ZGRBTyhoRAzCUMABF/EB5Zuxwf7FNwoNGp+cFOxwrb0=";
  };

  # NOTE: the appVersion of the chart release above
  kubeVipImages = {
    kubeVip = ociImagePull {
      name = "ghcr.io/kube-vip/kube-vip";
      tag = "v1.2.4";
      digest = "sha256:dde4c0669d9058c74c69c0bc2f0122e26900e1e4b913c03577cb6e4e28083079";
      hashes = {
        amd64 = "sha256-THDoRl3Nc2qkDpQKMSGaS8SwxkJTffzAMl75YKV3qZg=";
        arm64 = "sha256-/YwpG36aQXK6kqZDVPO4yGafJ3HkEIyuonb92B+GE14=";
      };
    };
  };

  piraeusOperatorChart = kubelib.downloadHelmChart {
    repo = "oci://ghcr.io/piraeusdatastore/piraeus-operator";
    chart = "piraeus";
    # renovate: datasource=docker depName=ghcr.io/piraeusdatastore/piraeus-operator/piraeus pin=piraeusOperatorChart
    version = "2.12.1";
    chartHash = "sha256-shZtaHyIOPKDeEKmVca1ONQBIk0VRUPjwM6DeYALOps=";
  };

  # NOTE: the images the operator release above deploys by default
  piraeusOperatorImages = {
    operator = ociImagePull {
      name = "quay.io/piraeusdatastore/piraeus-operator";
      tag = "v2.12.1";
      digest = "sha256:1ee785f74e247928f36899e8e41b1af552a0ea3b2df5ec5d2adfa3941247535c";
      hashes = {
        amd64 = "sha256-+AmPH3yPDI+I5lLctlSr6M0AwHVAEJjVkqQJCkmVE6w=";
        arm64 = "sha256-X2PD+Sbif+2fCMh7ngtdtKwvLPq4E6VVkhUpazmEMjc=";
      };
    };

    linstor-controller = ociImagePull {
      name = "quay.io/piraeusdatastore/piraeus-server";
      tag = "v1.35.3";
      digest = "sha256:3afe7714b5a926cf40174d0336ebb1fb5805279d85fdaa0b5a82276c34560e94";
      hashes = {
        amd64 = "sha256-LopJqnPIsi03nMRW0/KsT6Kks1mS2Sz3dRBl1iAubqM=";
        arm64 = "sha256-sARCGvE/5jAr8CKqwwXlxjAasiw/D1A7XzBDHFttL9Y=";
      };
    };

    linstor-csi = ociImagePull {
      name = "quay.io/piraeusdatastore/piraeus-csi";
      tag = "v1.13.2";
      digest = "sha256:95be1c68d34501c93c50235e99a6c692be6c03c509754bc11bcd4359049c7b35";
      hashes = {
        amd64 = "sha256-s3QjFZrsJUqBXJVW9zO1Axapkl3vsoAMmYYqhbBStOE=";
        arm64 = "sha256-l7eog06kW9C6baRQ237PV/QCs21WXGgLiigdbcLyAJ0=";
      };
    };

    nfs-server = ociImagePull {
      name = "quay.io/piraeusdatastore/piraeus-csi-nfs-server";
      tag = "v1.13.2";
      digest = "sha256:cbd7cd57b487c258b8032ee8f0ef0faeb1e1a349b18a9767d54458e7a0d47887";
      hashes = {
        amd64 = "sha256-vdFxqZfozv2vu+iyOr+ReVxEB+HSrAErdI17tU3GGVE=";
        arm64 = "sha256-jiYMl3amTi7reiY3s0wyrnTQfWWvulHjnB2HoP9eT+0=";
      };
    };

    drbd-reactor = ociImagePull {
      name = "quay.io/piraeusdatastore/drbd-reactor";
      tag = "v1.12.0";
      digest = "sha256:45d03b2643f888f261a670629856a566962bd61c73f79ea7bf638f8cacae8f4e";
      hashes = {
        amd64 = "sha256-hGDaZkq7qI5N6TT/MJkWdEjKA04VXDH32arVTt8u4H4=";
        arm64 = "sha256-NyPFG8ArxJmPHjBRYSVYmE0CrHHPh1IoOjhEAdADrJ8=";
      };
    };

    ha-controller = ociImagePull {
      name = "quay.io/piraeusdatastore/piraeus-ha-controller";
      tag = "v1.3.4";
      digest = "sha256:ac13aebcbc161792373e181234d9660bbb54ac5425024d5d871992a7eb448b65";
      hashes = {
        amd64 = "sha256-rLwRje182QuCA/euQmT5YnwbK6DV1fcomR/qUBiTha4=";
        arm64 = "sha256-48P1CLxz0KAS5PG39IAjw9mTWe1gOqOqDQLA37M5tNU=";
      };
    };

    drbd-shutdown-guard = ociImagePull {
      name = "quay.io/piraeusdatastore/drbd-shutdown-guard";
      tag = "v1.1.2";
      digest = "sha256:a4adba73d07f6ba2605d0594676df47ab143e004991caadea3b7b556ead2db6e";
      hashes = {
        amd64 = "sha256-qstOGmNlaMt4euz4ZCVPeqlMeD3Zy0gLxMfEPmumcss=";
        arm64 = "sha256-GcYYt2x5T6b03+O4vCLMmdSVAbQKNSlRAOaWU6IJsIw=";
      };
    };

    linstor-affinity-controller = ociImagePull {
      name = "quay.io/piraeusdatastore/linstor-affinity-controller";
      tag = "v1.5.0";
      digest = "sha256:27797e5c97d42d7b75af7a45877c6840cdc1be8c6e6d1624dc4a1a46aa79ecbf";
      hashes = {
        amd64 = "sha256-iBs+wAzDC7FiqMpK54t0tRZjmCoqh+nv/WhvauFgl7I=";
        arm64 = "sha256-dpFwqHSVsaeE7l7YtL4FrpaejKCiObFJY8AydIKT81M=";
      };
    };

    csi-attacher = ociImagePull {
      name = "registry.k8s.io/sig-storage/csi-attacher";
      tag = "v4.13.0";
      digest = "sha256:d1a26170efed45491074ca4545c81844eee2b9043fb885ac01fb4aed6f8b72d2";
      hashes = {
        amd64 = "sha256-Cl9Q85oaLaHn5qrwLwFG+KZE/xVYZr/B7ZZcSLXFt40=";
        arm64 = "sha256-8Tdl2OGMFleabcrjIeaev7s+bua5it+XqbUwQoolQxA=";
      };
    };

    csi-livenessprobe = ociImagePull {
      name = "registry.k8s.io/sig-storage/livenessprobe";
      tag = "v2.20.0";
      digest = "sha256:19f2cf2f40e1987c7943945deca5f65cd4e4bf5cc0657fc78a5df131861578e8";
      hashes = {
        amd64 = "sha256-2MhW8hOLWdqE6o/hLxbaVlGSMIFi83LEOp/lae+rqVs=";
        arm64 = "sha256-pJyh3rWf42lZKN5FGPiN9t++iP1iOIOyirCWkzamOsk=";
      };
    };

    csi-provisioner = ociImagePull {
      name = "registry.k8s.io/sig-storage/csi-provisioner";
      tag = "v6.4.0";
      digest = "sha256:6ebe60fd8ed67a7f8a90d34402e9e706b274e53612d6fa5fbb8285728db622e2";
      hashes = {
        amd64 = "sha256-Yc6ILPhfVEtTt0YqpnQ9rjkzQpow5E67/7IV+9OabYQ=";
        arm64 = "sha256-RMH8UQBi1h7Vjk7BJe8RNU/dDzhJ7Qx+KUtsINVupOU=";
      };
    };

    csi-snapshotter = ociImagePull {
      name = "registry.k8s.io/sig-storage/csi-snapshotter";
      tag = "v8.7.0";
      digest = "sha256:b03d3334f8035fa42660b166f6eb819a659a14774da020eb1b6c52cd422eaadb";
      hashes = {
        amd64 = "sha256-+qJv7DzkpRtDqeTxJCZNsDNBsccBWfk+/j+Zw2NSuq0=";
        arm64 = "sha256-88XDBmPO0At5XDf7zJUfpOwsVwq216LMC/7cxTABfHM=";
      };
    };

    csi-resizer = ociImagePull {
      name = "registry.k8s.io/sig-storage/csi-resizer";
      tag = "v2.3.0";
      digest = "sha256:48fb3deb93cd848e3c8998b6368f4322c93bb5ce4a90d1307b6dda0dbefb9a0e";
      hashes = {
        amd64 = "sha256-MjgLKOg4Tw5v9eepko1Gkw7SuwgIW2lf4fYkV9zZo3k=";
        arm64 = "sha256-EXLI9DWaIF10DdVRkcxwhfXQXmxcmngKMrLwAyZki8o=";
      };
    };

    csi-node-driver-registrar = ociImagePull {
      name = "registry.k8s.io/sig-storage/csi-node-driver-registrar";
      tag = "v2.18.0";
      digest = "sha256:b7fefd08651f00ac4df1a196ed4c621c2451fbb899297fe9fad9e36c667af0c0";
      hashes = {
        amd64 = "sha256-3AJUQwa4Uqf9LyFS9OPnClKYc3lMaASZ/qbjYdk7N6Y=";
        arm64 = "sha256-s1+tM4ZyzqxXIOFKT7HbxtzoNHlKt8Tuluh35lgKEmM=";
      };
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

  corednsImage = ociImagePull {
    name = "registry.k8s.io/coredns/coredns";
    # renovate: datasource=docker depName=registry.k8s.io/coredns/coredns
    tag = "v1.15.0";
    digest = "sha256:0a9d8c8ddf34347eb59aad9a8784f0710de88d6d112726d11d271f9bc6daca26";
    hashes = {
      amd64 = "sha256-TPyjaXXzqJrqsmcyvxBRvoW1s8prNlfpZeCR8tU9L3E=";
      arm64 = "sha256-JF15QfOtPHY3G/H2HQEjosKwP4IlU0MX4aO40WqZ8Ak=";
    };
  };
}
