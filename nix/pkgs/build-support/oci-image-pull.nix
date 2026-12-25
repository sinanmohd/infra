{
  lib,
  dockerTools,
  go,
}:

/**
  Pull an OCI image pinned by digest, for the architecture of the host
  it is built for. Meant for `sinan.k8s.seedImages`, so nodes never pull
  it and VM tests work offline.

  The result also carries `archs`, the same image for every architecture in
  `hashes`, so one machine can pull and refresh all of them.

  # Inputs

  `args`

  : An attribute set containing:

    `name`

    : Full image name, like `ghcr.io/kube-vip/kube-vip`

    `tag`

    : Image tag, the pods refer to the image by it

    `digest`

    : Digest of the multi architecture image index, or null to pull by tag,
      for charts that only give a tag. The hashes still pin the content, so a
      tag that was pushed again fails the build

    `hashes`

    : Hash of the pulled image per go architecture (`amd64`, `arm64`)

  # Type

  ```
  ociImagePull :: { name :: String; tag :: String; digest :: String | Null; hashes :: { [String] :: String }; } -> Derivation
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
  digest ? null,
  hashes,
}:
let
  pull =
    arch:
    (dockerTools.pullImage {
      imageName = name;
      imageDigest = digest;
      hash = hashes.${arch};
      finalImageName = name;
      finalImageTag = tag;
      os = "linux";
      inherit arch;
    }).overrideAttrs
      (
        lib.optionalAttrs (digest == null) {
          # WARN: pullImage only takes a digest on purpose, a tag can be pushed
          # again with other content:
          # https://nixos.org/manual/nixpkgs/stable/#ssec-pkgs-dockerTools-pullImage-inputs
          #
          # Some charts only give a tag, and a digest kept here would go stale
          # when renovate bumps the chart, so replace the url it hands to skopeo
          # with one by tag. The hash still pins the content: when a tag is
          # pushed again the pull fails until the hash is refreshed, but we
          # our own nix cache, that's better than writing a script to keep up
          sourceURL = "docker://${name}:${tag}";
        }
      );
in
pull go.GOARCH // { archs = lib.mapAttrs (arch: _: pull arch) hashes; }
