{
  dockerTools,
  go,
}:

/**
  Pull an OCI image pinned by digest, for the architecture of the host
  it is built for. Meant for `sinan.k8s.seedImages`, so nodes never pull
  it and VM tests work offline.

  # Inputs

  `args`

  : An attribute set containing:

    `name`

    : Full image name, like `ghcr.io/kube-vip/kube-vip`

    `tag`

    : Image tag, the pods refer to the image by it

    `digest`

    : Digest of the multi architecture image index

    `hashes`

    : Hash of the pulled image per go architecture (`amd64`, `arm64`)

  # Type

  ```
  ociImagePull :: { name :: String; tag :: String; digest :: String; hashes :: { [String] :: String }; } -> Derivation
  ```

  # Examples
  :::{.example}
  ## `ociImagePull` usage example

  ```nix
  ociImagePull {
    name = "ghcr.io/kube-vip/kube-vip";
    tag = "v1.2.4";
    digest = "sha256:dde4...";
    hashes = {
      amd64 = "sha256-THDo...";
      arm64 = "sha256-/Ywp...";
    };
  }
  ```

  :::
*/
{
  name,
  tag,
  digest,
  hashes,
}:
dockerTools.pullImage {
  imageName = name;
  imageDigest = digest;
  hash = hashes.${go.GOARCH};
  finalImageName = name;
  finalImageTag = tag;
  os = "linux";
  arch = go.GOARCH;
}
