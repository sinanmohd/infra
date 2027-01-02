{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.sinan.k8s.bootstrap;
  k8sCfg = config.services.kubernetes;

  isMaster = lib.elem "master" k8sCfg.roles;
  hasWork = cfg.charts != { } || cfg.manifestFiles != [ ];

  /**
    The steps of the bootstrap script, one `bootstrap_step` call per chart
    and manifest file, each with the name it is marked done under and the
    `helm_install` or `kubectl_apply` call it runs. The charts come in the
    order of their `dependsOn`, a chart after the ones it depends on.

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
          namespace = "argocd";
          dependsOn = [ "cert-manager" ];
          valuesFiles = [ ];
        };
      }
      [ ./bootstrap.yaml ]
    => [
      ''
        bootstrap_step chart-cert-manager \
          helm_install cert-manager cert-manager \
          --repo https://charts.jetstack.io \
          --version v1.18.2 \
          --namespace cert-manager \
          --values /nix/store/...-values.yaml \
          --values /run/secrets/cert-manager-values
      ''
      ''
        bootstrap_step chart-argocd \
          helm_install argocd argo-cd \
          --repo https://argoproj.github.io/argo-helm \
          --version 10.20.4 \
          --namespace argocd
      ''
      ''
        bootstrap_step manifest-3f9a1c0b7d2e \
          kubectl_apply --filename /nix/store/...-bootstrap.yaml
      ''
    ]
    ```

    The steps are wrapped here to fit, each one is a single line.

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
          "bootstrap_step"
          "chart-${releaseName}"
          "helm_install"
          releaseName
        ]
        ++ (
          if chart.path != null then
            [ "${chart.path}" ]
          else if lib.hasPrefix "oci://" chart.repo then
            [
              "${chart.repo}/${chart.chart}"
              "--version"
              chart.version
            ]
          else
            [
              chart.chart
              "--repo"
              chart.repo
              "--version"
              chart.version
            ]
        )
        ++ [
          "--namespace"
          chart.namespace
        ]
        ++ lib.concatMap (valuesFile: [
          "--values"
          "${valuesFile}"
        ]) chart.valuesFiles
      )
    ) (sortedReleaseNames.result or (throw "sinan.k8s.bootstrap.charts: dependsOn has a cycle"))
    ++ map (
      manifestFile:
      lib.escapeShellArgs [
        "bootstrap_step"
        "manifest-${lib.substring 0 12 (builtins.hashString "sha256" "${manifestFile}")}"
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
    ];
    text = ''
      marker_configmap_namespace="kube-system"

      kubectl_apply() {
        kubectl apply --server-side --force-conflicts \
          --field-manager=k8s-bootstrap "$@"
      }

      # NOTE: helm_install <release name> <chart> [helm flags]...
      helm_install() {
        helm upgrade --install --create-namespace \
          --wait --timeout 15m "$@"
      }

      # NOTE: kubectl_wait_all <resource> <condition> [kubectl flags]...
      kubectl_wait_all() {
        resource="$1"
        condition="$2"
        shift 2

        echo "waiting for all $resource to be $condition"
        until [ -n "$(kubectl get "$resource" "$@" --output name)" ]; do
          sleep 5
        done
        until kubectl wait "$resource" "$@" --all \
          --for="condition=$condition" --timeout=60s; do
          sleep 5
        done
      }

      cluster_wait_ready() {
        kubectl_wait_all nodes Ready
        kubectl_wait_all deployments Available --all-namespaces
        kubectl_wait_all pods Ready --all-namespaces \
          --field-selector=status.phase!=Succeeded
      }

      # NOTE: step_is_done <marker configmap name>
      step_is_done() {
        kubectl --namespace "$marker_configmap_namespace" \
          get configmap "$1" > /dev/null 2>&1
      }

      # NOTE: only let one master runs this script, no functional diff, just
      # pollutes the log with the systemd bootsreap service failure
      is_leader() {
        leader="$(kubectl --namespace kube-system get lease \
          kube-controller-manager --output jsonpath='{.spec.holderIdentity}')"
        # NOTE: the identity is <hostname>_<uuid>
        [ "''${leader%_*}" = "$HOSTNAME" ]
      }

      # NOTE: bootstrap_step <step name> <command>...
      bootstrap_step() {
        marker_configmap_name="k8s-bootstrap-$1"
        shift

        if step_is_done "$marker_configmap_name"; then
          echo "$marker_configmap_name is already done, leaving it alone"
          return
        fi

        cluster_wait_ready
        until step_is_done "$marker_configmap_name"; do
          if is_leader; then
            "$@"
            kubectl create configmap "$marker_configmap_name" \
              --namespace "$marker_configmap_namespace" \
              --from-literal=command="$*"
          else
            sleep 5
          fi
        done
      }

      until kubectl cluster-info > /dev/null 2>&1; do
        sleep 1
      done

      ${lib.concatStringsSep "\n" (mkSteps cfg.charts cfg.manifestFiles)}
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
                type = lib.types.nullOr lib.types.str;
                default = null;
                example = "https://charts.jetstack.io";
                description = ''
                  Helm repository of the chart, or an `oci://` registry.
                  Required unless `path` is set.
                '';
              };

              path = lib.mkOption {
                type = lib.types.nullOr lib.types.path;
                default = null;
                example = lib.literalExpression "./charts/gateway-system";
                description = ''
                  Local path to a chart directory or `.tgz` archive,
                  mutually exclusive with `repo` and `version`.
                '';
              };

              chart = lib.mkOption {
                type = lib.types.str;
                default = name;
                example = "cert-manager";
                description = "Name of the chart in `repo`";
              };

              version = lib.mkOption {
                type = lib.types.nullOr lib.types.str;
                default = null;
                example = "v1.18.2";
                description = ''
                  Version of the chart, required when `repo` is set and
                  unused with `path`.
                '';
              };

              namespace = lib.mkOption {
                type = lib.types.str;
                default = name;
                description = ''
                  Namespace the chart is installed into, created when missing
                '';
              };

              dependsOn = lib.mkOption {
                type = lib.types.listOf lib.types.str;
                default = [ ];
                example = [ "cert-manager" ];
                description = ''
                  Names of the charts in `sinan.k8s.bootstrap.charts` that
                  are installed and ready before this one.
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
                  sops secret, is read when the chart is installed and stays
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
            valuesFiles = [ ./values.yaml ];
          };
        }
      '';
      description = ''
        Helm charts a master installs once and never reconciles, in the order
        of their `dependsOn`, each named after its Helm release. Helm pulls
        them from their `repo` when they are installed, so the master needs
        to reach it. Meant for what takes the cluster over from there, like
        a gitops controller that then manages itself and everything else.

        Once a chart is installed, later changes to it here are not applied,
        until its `k8s-bootstrap-chart-<name>` ConfigMap in `kube-system` is
        deleted. A chart added later is installed on the next start.
      '';
    };

    manifestFiles = lib.mkOption {
      type = lib.types.listOf lib.types.path;
      default = [ ];
      example = lib.literalExpression "[ ./bootstrap.yaml ]";
      description = ''
        Kubernetes manifest files applied once, in order, after `charts`. A
        path of a file on the master is read when it is applied and stays
        out of the nix store. A file in the nix store is applied again when
        its content changes.
      '';
    };
  };

  config = lib.mkIf (config.sinan.k8s.enable && isMaster && hasWork) {
    assertions = lib.concatLists (
      lib.mapAttrsToList (releaseName: chart: [
        {
          assertion = lib.all (dependency: cfg.charts ? ${dependency}) chart.dependsOn;
          message = "sinan.k8s.bootstrap.charts.${releaseName}.dependsOn names a chart that is not in sinan.k8s.bootstrap.charts";
        }
        {
          assertion =
            (chart.path != null && chart.repo == null && chart.version == null)
            || (chart.path == null && chart.repo != null && chart.version != null);
          message = "sinan.k8s.bootstrap.charts.${releaseName} must set either `path` or both `repo` and `version`";
        }
      ]) cfg.charts
    );

    systemd.services.k8s-bootstrap = {
      description = "Install the bootstrap charts and manifests once";
      wantedBy = [ "multi-user.target" ];
      wants = [ "kube-apiserver.service" ];
      after = [
        "kube-apiserver.service"
        "kube-addon-manager.service"
      ];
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
