{
  lib,
  stdenv,
  git-hooks,
  formats,
  writeShellApplication,
  writeShellScriptBin,
  check-jsonschema,
  kubernetes-helm,
  kustomize,
  python3Packages,
  sops,
  tflint,
  yq-go,
}:
let
  # NOTE: written by sops, so formatters and linters should leave them alone
  sopsFiles = "(^|/)secrets[^/]*\\.yaml$|\\.sops(\\.yaml)?$";
  # NOTE: go templates, not yaml until helm renders them
  helmTemplates = "^charts/[^/]+/templates/";

  helmLint = writeShellApplication {
    name = "helm-lint";
    runtimeInputs = [
      kubernetes-helm
      yq-go
    ];
    text = ''
      for chart in charts/*/; do
        helm lint --quiet --strict "$chart"
      done

      yq --output-format json --indent 0 '
        .spec.generators[].list.elements[].sources[]
        | select(.path | test("^charts/"))
      ' appsets/addons.yaml | while read -r source; do
        chart=$(printf '%s' "$source" | yq --input-format json '.path')
        set -- "$chart"
        while read -r file; do
          case "$file" in
          "") ;;
          /*) set -- "$@" --values ".$file" ;;
          *) set -- "$@" --values "$chart/$file" ;;
          esac
        done <<< "$(printf '%s' "$source" | yq --input-format json '.helm.valueFiles[]')"
        helm lint --quiet --strict "$@"
      done
    '';
  };

  ksopsStub = writeShellScriptBin "ksops" ''
    cat << 'YAML'
    apiVersion: config.kubernetes.io/v1
    kind: ResourceList
    items: []
    YAML
  '';
  kustomizeBuild = writeShellApplication {
    name = "kustomize-build";
    runtimeInputs = [
      kustomize
      ksopsStub
    ];
    text = ''
      for file in kustomize/*/kustomization.yaml; do
        kustomize build --enable-alpha-plugins --enable-exec \
          "$(dirname "$file")" > /dev/null
      done
    '';
  };

  sopsStatus = writeShellApplication {
    name = "sops-status";
    runtimeInputs = [
      sops
      yq-go
    ];
    text = ''
      status=0
      for file; do
        encrypted=$(sops filestatus "$file" | yq --input-format json '.encrypted')
        if [ "$encrypted" != true ]; then
          echo "$file: not encrypted with sops" >&2
          status=1
        fi
      done
      exit "$status"
    '';
  };
in
git-hooks.lib.${stdenv.hostPlatform.system}.run {
  src = ../../.;

  excludes = [
    "\\.patch$"
    "(^|/)facter\\.json$"
  ];

  hooks = {
    nixfmt.enable = true;
    statix.enable = true;
    deadnix.enable = true;

    helm-lint = {
      enable = true;
      entry = lib.getExe helmLint;
      files = "^(charts|values|appsets)/";
      pass_filenames = false;
      formatter = false;
    };
    kustomize-build = {
      enable = true;
      entry = lib.getExe kustomizeBuild;
      files = "^kustomize/";
      pass_filenames = false;
      formatter = false;
    };
    check-yaml = {
      enable = true;
      excludes = [ helmTemplates ];
    };
    yamlfmt = {
      enable = true;
      excludes = [
        sopsFiles
        helmTemplates
      ];
      settings.lint-only = false;
      settings.configPath = toString (
        (formats.yaml { }).generate "yamlfmt.yaml" {
          formatter = {
            include_document_start = true;
            retain_line_breaks_single = true;
            scan_folded_as_literal = true;
          };
        }
      );
    };
    yamllint = {
      enable = true;
      excludes = [
        sopsFiles
        helmTemplates
      ];
    };

    # NOTE: only for the kustomize secrets, which ensure-sops below has to skip.
    # Without it nothing stops one from being committed in plaintext
    sops-status = {
      enable = true;
      entry = lib.getExe sopsStatus;
      files = "^kustomize/.*\\.sops\\.yaml$";
      formatter = false;
    };
    pre-commit-hook-ensure-sops = {
      enable = true;
      files = sopsFiles;
      # NOTE: wants every value encrypted, kustomize secrets only encrypt data
      excludes = [
        "^\\.sops\\.yaml$"
        "^kustomize/"
      ];
    };
    detect-private-keys.enable = true;

    terraform-format.enable = true;
    tflint = {
      enable = true;
      # NOTE: the command of git-hooks.nix only checks the first file it is given
      entry = "${lib.getExe tflint} --recursive";
      pass_filenames = false;
      formatter = false;
    };

    shellcheck.enable = true;
    shfmt.enable = true;
    stylua.enable = true;
    ruff.enable = true;
    ruff-format = {
      enable = true;
      args = [ "--line-length=80" ];
    };
    mypy = {
      enable = true;
      args = [
        "--strict"
        "--cache-dir=/dev/null"
      ];
    };

    check-json.enable = true;
    check-toml.enable = true;
    taplo.enable = true;
    renovate-config = {
      enable = true;
      entry = "${
        lib.getExe (
          check-jsonschema.overridePythonAttrs (old: {
            dependencies = old.dependencies ++ [ python3Packages.json5 ];
          })
        )
      } --builtin-schema vendor.renovate";
      files = "^renovate\\.json5$";
      formatter = false;
    };

    check-merge-conflicts.enable = true;
    check-symlinks.enable = true;
    end-of-file-fixer.enable = true;
    trim-trailing-whitespace.enable = true;
  };
}
