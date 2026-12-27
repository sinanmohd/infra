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
  Build an image. CI pushes it to `registry.sinanmohd.com/public` with
  `nix run .#<name>.push`.

  `push` runs at the root of a checkout, with the registry login in
  `DOCKER_CONFIG_JSON`. By default it adds the time of the commit to the tag,
  so the newest tag is always the last build, and does nothing when the newest
  tag already is this image. Without the time a tag is only pushed once, so a
  change needs a new `version`. The pushed image goes to the files in
  `IMAGE_URL_PATH` and `IMAGE_DIGEST_PATH`.

  # Inputs

  `args`

  : An attribute set containing:

    `name`

    : Name of the image, without the registry

    `version`

    : Version of the content, the tag is `<commit time>-<version>`

    `tagCommitTime`

    : Whether the tag starts with the commit time, true by default. The tag is
      only `<version>` when false

    `root`

    : Derivation with the files, copied to the root of the image

    `config`

    : OCI image config, like the entrypoint and user, empty by default

  # Type

  ```
  mkOciImage :: { name :: String; version :: String; tagCommitTime :: Bool; root :: Derivation; config :: AttrSet; } -> Derivation
  ```
*/
{
  name,
  version,
  tagCommitTime ? true,
  root,
  config ? { },
}:
let
  image = nix2container.buildImage {
    name = "registry.sinanmohd.com/public/${name}";
    tag = version;
    copyToRoot = root;
    inherit config;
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
      ${
        if tagCommitTime then
          ''
            commit_time=$(
              TZ=UTC0 git show --no-patch --format=%cd \
                --date=format-local:%Y%m%d%H%M%S HEAD
            )
            tag=$commit_time-${image.imageTag}
            pushed_tags='^[0-9]{14}-'
          ''
        else
          ''
            tag=${image.imageTag}
            pushed_tags='^${lib.escapeRegex image.imageTag}$'
          ''
      }
      work=$(mktemp --directory)
      trap 'rm --recursive --force "$work"' EXIT
      printf '%s' "$DOCKER_CONFIG_JSON" > "$work/auth"

      ${lib.getExe image.copyTo} --digestfile "$work/digest" "oci:$work/oci"

      # NOTE: only push when the digest changes, most commits do not touch it
      # NOTE: an image that was never pushed has no tags to list
      newest_tag=$(
        { skopeo list-tags --authfile "$work/auth" "docker://$image" || true; } |
          jq --raw-output --arg pushed "$pushed_tags" \
            '[.Tags[] | select(test($pushed))] | max // empty'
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
        # NOTE: a deployment may pin the digest of this tag, and the registry
        # can drop an image that lost its tag, so never replace it
        if [ "$newest_tag" = "$tag" ]; then
          printf '%s:%s has other content, bump the version to push\n' \
            "$image" "$tag"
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
