{
  lib,
  writeShellApplication,
  writeText,
  cfssl,
  coreutils,
  findutils,
  gnugrep,
  git,
  jq,
  sops,
  nixosConfigurations,
}:
let
  inherit (import ./lib.nix { inherit lib; })
    mkRootCsrFile
    mkLeafCsrFile
    mkSigningConfigFile
    ;

  cas = lib.pipe nixosConfigurations [
    lib.attrValues
    (lib.filter (host: host.options ? sinan.certToolkit))
    (lib.concatMap (host: lib.attrValues host.config.sinan.certToolkit.cas))
  ];
  certs = lib.concatMap (ca: [ ca.root ] ++ lib.attrValues ca.leaves) cas;
  dirs = lib.unique (map (ca: dirOf (dirOf ca.root.relativeCertPath)) cas);

  roots = map (
    ca:
    lib.escapeShellArgs [
      "root"
      ca.root.relativeCertPath
      ca.root.relativeSopsKeyPath
      (mkRootCsrFile ca.root)
    ]
  ) cas;
  leaves = lib.concatMap (
    ca:
    map (
      leaf:
      lib.escapeShellArgs [
        "leaf"
        leaf.relativeCertPath
        leaf.relativeSopsKeyPath
        ca.root.relativeCertPath
        ca.root.relativeSopsKeyPath
        (mkSigningConfigFile leaf)
        (mkLeafCsrFile leaf)
      ]
    ) (lib.attrValues ca.leaves)
  ) cas;

  declared = writeText "certtoolkit-declared" (
    lib.concatLines (
      lib.concatMap (cert: [
        cert.relativeCertPath
        cert.relativeSopsKeyPath
      ]) certs
    )
  );
in
writeShellApplication {
  name = "certs-sync";
  runtimeInputs = [
    cfssl
    coreutils
    findutils
    gnugrep
    git
    jq
    sops
  ];
  text = ''
    # Write a cert and its sops encrypted key from the json cfssl printed. The
    # key's recipients come from the .sops.yaml rule matching its path.
    #
    # Usage: save <crt path> <key path> <cfssl json text>
    save() {
      crt=$1
      key=$2
      json=$3

      mkdir --parents "$(dirname "$crt")"
      printf '%s' "$json" |
        jq --join-output .key |
        sops encrypt --filename-override "$key" --output "$key" /dev/stdin
      printf '%s' "$json" | jq --join-output .cert >"$crt"
    }

    # Create a root cert when its cert or key is missing, else sync the
    # recipients of its key with .sops.yaml. A new root makes the old leaves
    # useless, so the leaf dir next to it goes and leaf creates them again.
    #
    # Usage: root <crt path> <key path> <csr json path>
    root() {
      crt=$1
      key=$2
      csr=$3

      echo "$crt"
      if [ -e "$crt" ] && [ -e "$key" ]; then
        sops updatekeys --yes "$key"
        return
      fi

      rm --recursive --force "$(dirname "$(dirname "$crt")")/leaf"
      save "$crt" "$key" "$(cfssl gencert -loglevel 2 -initca "$csr")"
    }

    # Create a leaf cert signed by its root when its cert or key is missing,
    # else sync the recipients of its key with .sops.yaml. A leaf whose hosts or
    # names changed has to be deleted to be created again. The root key goes to
    # cfssl through the environment, so it never touches the disk.
    #
    # Usage: leaf <crt path> <key path> <root crt path> <root key path>
    #   <signing config path> <csr json path>
    leaf() {
      crt=$1
      key=$2
      root_crt=$3
      root_key=$4
      config=$5
      csr=$6

      echo "$crt"
      if [ -e "$crt" ] && [ -e "$key" ]; then
        sops updatekeys --yes "$key"
        return
      fi

      ca_key=$(sops decrypt "$root_key")
      save "$crt" "$key" "$(
        CA_KEY="$ca_key" cfssl gencert -loglevel 2 \
          -ca "$root_crt" -ca-key env:CA_KEY -config "$config" "$csr"
      )"
    }

    # Delete every file in the cert dirs that is not listed in the declared
    # file, one path per line, and the dirs left empty by that.
    #
    # Usage: cleanup <declared file path> <cert dir path>...
    cleanup() {
      declared=$1
      shift

      find "$@" -type f |
        {
          grep --invert-match --line-regexp --fixed-strings \
            --file "$declared" || true
        } |
        xargs --no-run-if-empty --delimiter '\n' rm --verbose --
      find "$@" -mindepth 1 -type d -empty -delete
    }

    cd "$(git rev-parse --show-toplevel)"
    ${lib.concatLines (lib.unique roots)}
    ${lib.concatLines (lib.unique leaves)}
    cleanup ${declared} ${lib.escapeShellArgs dirs}
  '';
}
