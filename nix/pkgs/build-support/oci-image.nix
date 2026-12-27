{
  lib,
  writeShellApplication,
  nix2container,
  coreutils,
  git,
  jq,
  skopeo,
}:

/**
  Build an image that only holds files for a pod to mount, it is not meant to
  run. CI pushes it to `registry.sinanmohd.com/public` with
  `nix run .#<name>.push`.

  `push` runs at the root of a checkout, with the registry login in
  `DOCKER_CONFIG_JSON`. It adds the time of the commit to the tag, so the
  newest tag is always the last build, and does nothing when the newest tag
  already is this image. The pushed image goes to the files in
  `IMAGE_URL_PATH` and `IMAGE_DIGEST_PATH`.

  # Inputs

  `args`

  : An attribute set containing:

    `name`

    : Name of the image, without the registry

    `version`

    : Version of the content, the tag is `<commit time>-<version>`

    `root`

    : Derivation with the files, copied to the root of the image

  # Type

  ```
  mkOciImage :: { name :: String; version :: String; root :: Derivation; } -> Derivation
  ```
*/
{
  name,
  version,
  root,
}:
let
  image = nix2container.buildImage {
    name = "registry.sinanmohd.com/public/${name}";
    tag = version;
    copyToRoot = root;
  };
in
image
// {
  push = writeShellApplication {
    name = "push-${name}";
    runtimeInputs = [
      coreutils
      git
      jq
      skopeo
    ];
    text = ''
      image=${image.imageName}
      commit_time=$(
        TZ=UTC0 git show --no-patch --format=%cd \
          --date=format-local:%Y%m%d%H%M%S HEAD
      )
      tag=$commit_time-${image.imageTag}

      work=$(mktemp --directory)
      trap 'rm --recursive --force "$work"' EXIT
      printf '%s' "$DOCKER_CONFIG_JSON" > "$work/auth"

      ${lib.getExe image.copyTo} --digestfile "$work/digest" "oci:$work/oci"

      # NOTE: only push when the digest changes, most commits do not touch it
      # NOTE: an image that was never pushed has no tags to list
      newest_tag=$(
        { skopeo list-tags --authfile "$work/auth" "docker://$image" || true; } |
          jq --raw-output '[.Tags[] | select(test("^[0-9]{14}-"))] | max // empty'
      )
      if [ -n "$newest_tag" ]; then
        newest_digest=$(
          skopeo inspect --authfile "$work/auth" \
            "docker://$image:$newest_tag" | jq --raw-output .Digest
        )
        if [ "$newest_digest" = "$(cat "$work/digest")" ]; then
          printf '%s:%s is already this image\n' "$image" "$newest_tag"
          exit 0
        fi
      fi

      skopeo --insecure-policy copy \
        --dest-authfile "$work/auth" \
        --digestfile "$IMAGE_DIGEST_PATH" \
        "oci:$work/oci" "docker://$image:$tag"
      printf '%s' "$image:$tag" > "$IMAGE_URL_PATH"
    '';
  };
}
