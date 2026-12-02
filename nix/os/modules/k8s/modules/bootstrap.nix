{
  config,
  lib,
  pkgs,
  inputsSinan,
  ...
}:
let
  cfg = config.sinan.k8s.bootstrap;
  k8sCfg = config.services.kubernetes;

  isMaster = lib.elem "master" k8sCfg.roles;
  hasWork = cfg.charts != { } || cfg.manifestFiles != [ ];
  kubelib = inputsSinan.nix-kube-generators.lib { inherit pkgs; };

  /**
    The calls of the `chart_apply` and `kubectl_apply` functions of the
    bootstrap script, one line per chart and manifest file. The charts come
    in the order of their `dependsOn`, a chart after the ones it depends on.

    # Inputs

    `charts`

    : Evaluated `sinan.k8s.bootstrap.charts`

    `manifestFiles`

    : Evaluated `sinan.k8s.bootstrap.manifestFiles`

    # Type

    ```
    mkSteps :: { [String] :: AttrSet } -> [Path] -> [String]
    ```

    # Examples
    :::{.example}
    ## `mkSteps` usage example

    ```nix
    mkSteps
      {
        cert-manager = {
          repo = "https://charts.jetstack.io";
          chart = "cert-manager";
          version = "v1.18.2";
          chartHash = "sha256-...";
          namespace = "cert-manager";
          dependsOn = [ ];
          valuesFiles = [
            ./values.yaml
            "/run/secrets/cert-manager-values"
          ];
        };
        argocd = {
          repo = "https://argoproj.github.io/argo-helm";
          chart = "argo-cd";
          version = "10.20.4";
          chartHash = "sha256-...";
          namespace = "argocd";
          dependsOn = [ "cert-manager" ];
          valuesFiles = [ ];
        };
      }
      [ ./bootstrap.yaml ]
    => [
      "chart_apply cert-manager cert-manager /nix/store/...-cert-manager-v1.18.2 /nix/store/...-values.yaml /run/secrets/cert-manager-values"
      "chart_apply argocd argocd /nix/store/...-argo-cd-10.20.4"
      "kubectl_apply --filename /nix/store/...-bootstrap.yaml"
    ]
    ```

    :::
  */
  mkSteps =
    charts: manifestFiles:
    let
      sortedReleaseNames = lib.toposort (
        releaseName: dependentReleaseName: lib.elem releaseName charts.${dependentReleaseName}.dependsOn
      ) (lib.attrNames charts);
    in
    map (
      releaseName:
      let
        chart = charts.${releaseName};
      in
      lib.escapeShellArgs (
        [
          "chart_apply"
          releaseName
          chart.namespace
          "${kubelib.downloadHelmChart {
            inherit (chart)
              repo
              chart
              version
              chartHash
              ;
          }}"
        ]
        ++ map (valuesFile: "${valuesFile}") chart.valuesFiles
      )
    ) (sortedReleaseNames.result or (throw "sinan.k8s.bootstrap.charts: dependsOn has a cycle"))
    ++ map (
      manifestFile:
      lib.escapeShellArgs [
        "kubectl_apply"
        "--filename"
        "${manifestFile}"
      ]
    ) manifestFiles;

  bootstrap = pkgs.writeShellApplication {
    name = "k8s-bootstrap";
    runtimeInputs = [
      k8sCfg.package
      pkgs.kubernetes-helm
      pkgs.yq-go
    ];
    text = ''
      marker_configmap_name="k8s-bootstrap"
      marker_configmap_namespace="kube-system"

      kubectl_apply() {
        kubectl apply --server-side --force-conflicts \
          --field-manager=k8s-bootstrap "$@"
      }

      bootstrap_is_pending() {
        until kubectl cluster-info > /dev/null 2>&1; do
          sleep 1
        done

        ! kubectl --namespace "$marker_configmap_namespace" \
          get configmap "$marker_configmap_name" > /dev/null 2>&1
      }

      # NOTE: chart_apply <release name> <namespace> <chart dir> [values file]...
      chart_apply() {
        release_name="$1"
        namespace="$2"
        chart_dir="$3"
        shift 3
        rendered_manifest="$RUNTIME_DIRECTORY/$release_name.yaml"
        crds_manifest="$RUNTIME_DIRECTORY/$release_name-crds.yaml"

        kubectl create namespace "$namespace" || true

        server_version="$(kubectl version --output json | yq eval '.serverVersion.gitVersion')"
        for values_file in "$@"; do
          set -- "$@" --values "$values_file"
          shift
        done
        helm template "$release_name" "$chart_dir" \
          --namespace "$namespace" --include-crds \
          --kube-version "$server_version" \
          "$@" > "$rendered_manifest"

        # NOTE: a chart shipping a crd together with objects of its kind is an
        # anti pattern, but argocd supports it, and this module is meant to
        # bootstrap argocd (with cert-manager, ingress, ...), which manages
        # itself afterwards. So the crds are applied first
        yq eval 'select(.kind == "CustomResourceDefinition")' \
          "$rendered_manifest" > "$crds_manifest"
        if [ -s "$crds_manifest" ]; then
          kubectl_apply --filename "$crds_manifest"
          kubectl wait --for=condition=Established --timeout=120s \
            --filename "$crds_manifest"
        fi

        kubectl_apply --namespace "$namespace" \
          --filename "$rendered_manifest"
        rm "$rendered_manifest" "$crds_manifest"
      }

      bootstrap_mark_done() {
        kubectl create configmap "$marker_configmap_name" \
          --namespace "$marker_configmap_namespace"
      }

      if ! bootstrap_is_pending; then
        echo "the cluster is already bootstrapped, leaving it alone"
        exit 0
      fi

      ${lib.concatStringsSep "\n" (mkSteps cfg.charts cfg.manifestFiles)}
      bootstrap_mark_done
    '';
  };

in
{
  options.sinan.k8s.bootstrap = {
    charts = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule (
          { name, ... }:
          {
            options = {
              repo = lib.mkOption {
                type = lib.types.str;
                example = "https://charts.jetstack.io";
                description = ''
                  Helm repository of the chart, or an `oci://` registry
                '';
              };

              chart = lib.mkOption {
                type = lib.types.str;
                default = name;
                example = "cert-manager";
                description = "Name of the chart in `repo`";
              };

              version = lib.mkOption {
                type = lib.types.str;
                example = "v1.18.2";
                description = "Version of the chart";
              };

              chartHash = lib.mkOption {
                type = lib.types.str;
                example = lib.literalExpression "lib.fakeHash";
                description = "Hash of the pulled chart";
              };

              namespace = lib.mkOption {
                type = lib.types.str;
                default = name;
                description = ''
                  Namespace the chart is applied to, created when missing
                '';
              };

              dependsOn = lib.mkOption {
                type = lib.types.listOf lib.types.str;
                default = [ ];
                example = [ "cert-manager" ];
                description = ''
                  Names of the charts in `sinan.k8s.bootstrap.charts` that
                  are applied before this one. It only orders the applies,
                  it does not wait for those charts to become ready.
                '';
              };

              valuesFiles = lib.mkOption {
                type = lib.types.listOf lib.types.path;
                default = [ ];
                example = lib.literalExpression ''
                  [
                    ./values.yaml
                    config.sops.secrets."cert-manager/values".path
                  ]
                '';
                description = ''
                  Helm values files for the chart, applied in order, so
                  later files win. A path of a file on the master, like a
                  sops secret, is read when the chart is applied and stays
                  out of the nix store.
                '';
              };
            };
          }
        )
      );
      default = { };
      example = lib.literalExpression ''
        {
          cert-manager = {
            repo = "https://charts.jetstack.io";
            version = "v1.18.2";
            chartHash = lib.fakeHash;
            valuesFiles = [ ./values.yaml ];
          };
        }
      '';
      description = ''
        Helm charts a master applies once and never reconciles, in the order
        of their `dependsOn`, each named after its Helm release. Meant for
        what takes the cluster over from there, like a gitops controller
        that then manages itself and everything else.

        Once a bootstrap went through, later changes here are not applied,
        until the `k8s-bootstrap` ConfigMap in `kube-system` is deleted.
      '';
    };

    manifestFiles = lib.mkOption {
      type = lib.types.listOf lib.types.path;
      default = [ ];
      example = lib.literalExpression "[ ./bootstrap.yaml ]";
      description = ''
        Kubernetes manifest files applied once, in order, after `charts`. A
        path of a file on the master is read when it is applied and stays
        out of the nix store.
      '';
    };
  };

  config = lib.mkIf (config.sinan.k8s.enable && isMaster && hasWork) {
    assertions = lib.mapAttrsToList (releaseName: chart: {
      assertion = lib.all (dependency: cfg.charts ? ${dependency}) chart.dependsOn;
      message = "sinan.k8s.bootstrap.charts.${releaseName}.dependsOn names a chart that is not in sinan.k8s.bootstrap.charts";
    }) cfg.charts;

    systemd.services.k8s-bootstrap = {
      description = "Apply the bootstrap charts and manifests of the cluster once";
      wantedBy = [ "multi-user.target" ];
      wants = [ "kube-apiserver.service" ];
      after = [ "kube-apiserver.service" ];
      environment = {
        KUBECONFIG = config.environment.variables.KUBECONFIG;
        HOME = "%t/%N";
      };
      serviceConfig = {
        Type = "oneshot";
        RuntimeDirectory = "%N";
        RuntimeDirectoryMode = "0700";
        RemainAfterExit = true;
        ExecStart = lib.getExe bootstrap;
        Restart = "on-failure";
        RestartSec = "10s";
      };
    };
  };
}
