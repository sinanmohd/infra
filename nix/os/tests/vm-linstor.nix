{
  lib,
  testers,
  self,
}:
let
  masters = [
    "master1"
    "master2"
    "master3"
  ];

  common =
    {
      config,
      nodes,
      pkgs,
      pkgsSinan,
      ...
    }:
    {
      key = "common.linstor.tests.infra.sinanmohd.com";
      imports = [ self.nixosModules.k8s ];

      # NOTE: the vms share one host disk, don't cortisol spike the disk
      services.etcd.extraConf.UNSAFE_NO_FSYNC = "true";

      sinan.k8s = {
        enable = true;
        firewall.nodeToNode.addresses = lib.concatMap (node: [
          node.networking.primaryIPAddress
          node.networking.primaryIPv6Address
        ]) (lib.filter (node: node.sinan.k8s.enable or false) (lib.attrValues nodes));
        linstor.enable = true;
        bootstrap.charts = {
          piraeus-operator = {
            path = pkgsSinan.pins.piraeusOperatorChart;
            namespace = "piraeus-datastore";
            valuesFiles = [ ../../../values/piraeus-operator/values.yaml ];
          };
          linstor-cluster = {
            path = pkgsSinan.pins.linstorClusterChart;
            namespace = "piraeus-datastore";
            dependsOn = [ "piraeus-operator" ];
            valuesFiles = [ ../../../values/linstor-cluster/values.yaml ];
          };
        };
      };
      sinan.certToolkit = {
        createCerts = true;
        clusterFrom = lib.mkIf (config.networking.hostName != "master1") nodes.master1.sinan.certToolkit;
      };
      services.kubernetes = {
        roles = [
          "master"
          "node"
        ];
        apiserver.advertiseAddress = config.networking.primaryIPAddress;
        kubelet = {
          nodeIp = config.networking.primaryIPAddress;
          seedDockerImages = [
            (pkgs.dockerTools.buildImage {
              name = "busybox";
              tag = "nix";
              copyToRoot = pkgs.buildEnv {
                name = "busybox-root";
                paths = [ pkgs.busybox ];
                pathsToLink = [ "/bin" ];
              };
            })
          ]
          ++ lib.attrValues pkgsSinan.pins.piraeusOperatorImages;
        };
      };

      virtualisation = {
        cores = 4;
        memorySize = lib.mkDefault (3 * 1024);
        diskSize = 12 * 1024;
        # NOTE: /dev/vdb, for linstor lvm
        emptyDiskImages = [ (4 * 1024) ];
      };

      disko.devices = {
        disk.disk1 = {
          type = "disk";
          device = "/dev/vdb";
          content = {
            type = "lvm_pv";
            vg = "vg1";
          };
        };
        lvm_vg.vg1 = {
          type = "lvm_vg";
          lvs.vg1_thinpool = {
            size = "50%";
            lvm_type = "thin-pool";
          };
        };
      };
      systemd.services.disko-format = {
        wantedBy = [ "multi-user.target" ];
        before = [ "kubelet.service" ];
        requires = [ "dev-vdb.device" ];
        after = [ "dev-vdb.device" ];
        # NOTE: the disko script expects blkid and modprobe
        path = [
          pkgs.util-linux
          pkgs.kmod
        ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = config.system.build.formatScript;
        };
      };
    };

  /**
    Build a vm test that brings up LINSTOR on a cluster of masters, each
    also a worker, then writes a file to a volume of every LINSTOR
    StorageClass from master1, reads it back and checks where LINSTOR
    placed it. The StorageClasses
    are read from the cluster, how many copies each places and whether
    DRBD replicates them come from their parameters. With a second node, a
    DRBD StorageClass and the NFS server it also shares a ReadWriteMany
    volume over NFS between two of them.

    # Inputs

    `args`

    : An attribute set containing:

      `name`

      : Name of the test

      `nodes`

      : The vms of the cluster, one of them named `master1`

    # Type

    ```
    mkTest :: { name :: String; nodes :: { [String] :: Module }; } -> Derivation
    ```
  */
  mkTest =
    {
      name,
      nodes,
    }:
    testers.runNixOSTest {
      inherit name nodes;

      interactive = {
        sshBackdoor.enable = true;
        defaults =
          { pkgs, ... }:
          {
            environment.systemPackages = with pkgs; [
              k9s
              btop
              neovim
              kubernetes-helm
              tmux
            ];
          };
      };

      testScript = ''
        import json

        NAMESPACE = "piraeus-datastore"
        LINSTOR = (
            f"kubectl --namespace {NAMESPACE} exec deploy/linstor-controller --"
            " linstor --machine-readable"
        )
        PROBE = "echo written > /data/probe && sync && cat /data/probe"

        start_all()

        others = [machine.name for machine in machines if machine.name != "master1"]
        for machine in machines:
            master1.wait_until_succeeds(f"kubectl wait --for=condition=Ready node/{machine.name} --timeout=10s")


        def retry_or_dump(check, timeout: int) -> None:
            """Retry the check, and print why the pods are not ready if it
            times out"""
            try:
                retry(check, timeout_seconds=timeout)
            except Exception:
                csi_logs = (
                    f"kubectl --namespace {NAMESPACE} logs deploy/linstor-csi-controller"
                    " --tail=40 --container"
                )
                for command in [
                    "kubectl get pods,persistentvolumeclaims,persistentvolumes --all-namespaces --output wide",
                    "kubectl get events --all-namespaces --field-selector type!=Normal",
                    "kubectl describe pods --namespace default",
                    f"{csi_logs} csi-provisioner",
                    f"{csi_logs} linstor-csi",
                ]:
                    print(f"$ {command}")
                    print(master1.execute(f"{command} 2>&1")[1])
                raise


        def storage_classes() -> dict[str, dict]:
            """The LINSTOR StorageClasses of the cluster, each with how many
            diskful copies it places, whether DRBD replicates them and its
            storage pool, with the defaults of linstor-csi for what is unset"""
            classes: dict[str, dict] = {}
            out = master1.wait_until_succeeds("kubectl get storageclasses --output json")
            for item in json.loads(out)["items"]:
                if item["provisioner"] != "linstor.csi.linbit.com":
                    continue
                params = {
                    key.lower().removeprefix("linstor.csi.linbit.com/"): value
                    for key, value in item.get("parameters", {}).items()
                }
                classes[item["metadata"]["name"]] = {
                    "replicas": int(params.get("autoplace", params.get("placementcount", "1"))),
                    "drbd": "drbd" in params.get("layerlist", "drbd storage").lower().split(),
                    "pool": params.get("storagepool"),
                }
            return classes


        def pools_ready(pools: list[str]) -> bool:
            """Whether every node has each of the pools, with no errors
            reported"""
            rc, out = master1.execute(f"{LINSTOR} storage-pool list --storage-pools {' '.join(pools)}")
            if rc != 0:
                return False
            healthy = [pool for pool in json.loads(out)[0] if not pool.get("reports")]
            return len(healthy) == len(pools) * len(machines)


        with subtest("every node joins the pools of the LINSTOR StorageClasses"):
            retry(lambda _: storage_classes() != {}, timeout_seconds=1200)
            classes = storage_classes()
            print("LINSTOR StorageClasses:", json.dumps(classes))
            pools = sorted({spec["pool"] for spec in classes.values() if spec["pool"]})
            retry_or_dump(lambda _: pools_ready(pools), 1200)


        def apply_claim(
            claim: str,
            storage_class: str,
            access_mode: str,
            size: str,
            jobs: dict[str, tuple[str, str]],
        ) -> None:
            """Create the claim and a one shot pod for each job, jobs maps its
            name to the node it runs on and its script, with the claim at
            /data"""
            labels = {"claim": claim}
            items: list[dict] = [
                {
                    "apiVersion": "v1",
                    "kind": "PersistentVolumeClaim",
                    "metadata": {"name": claim, "labels": labels},
                    "spec": {
                        "storageClassName": storage_class,
                        "accessModes": [access_mode],
                        "resources": {"requests": {"storage": size}},
                    },
                }
            ]
            for name, (node, script) in jobs.items():
                container = {
                    "name": name,
                    "image": "busybox:nix",
                    "imagePullPolicy": "Never",
                    "command": ["sh", "-ec", script],
                    "volumeMounts": [{"name": "data", "mountPath": "/data"}],
                }
                items.append(
                    {
                        "apiVersion": "batch/v1",
                        "kind": "Job",
                        "metadata": {"name": name, "labels": labels},
                        "spec": {
                            "backoffLimit": 0,
                            "template": {
                                "spec": {
                                    "restartPolicy": "Never",
                                    "nodeSelector": {"kubernetes.io/hostname": node},
                                    "containers": [container],
                                    "volumes": [{"name": "data", "persistentVolumeClaim": {"claimName": claim}}],
                                }
                            },
                        },
                    }
                )
            manifest = json.dumps({"apiVersion": "v1", "kind": "List", "items": items})
            master1.wait_until_succeeds(f"kubectl apply --namespace default --filename - <<'EOF'\n{manifest}\nEOF")


        def job_logs(name: str) -> str:
            """The logs of the job, once it has completed"""
            retry_or_dump(
                lambda _: master1.execute(f"kubectl wait --for=condition=Complete job/{name} --timeout=10s")[0] == 0,
                900,
            )
            return master1.succeed(f"kubectl logs job/{name}")


        def volume_of(claim: str) -> str:
            """The PersistentVolume bound to the claim"""
            return master1.succeed(
                f"kubectl get persistentvolumeclaim {claim} --output jsonpath='{{.spec.volumeName}}'"
            ).strip()


        def linstor_resources(volume: str) -> list:
            """The LINSTOR resources of the volume, one for each node it is on,
            retried while the controller restarts"""
            out = master1.wait_until_succeeds(f"{LINSTOR} resource list --resources {volume}", timeout=300)
            return json.loads(out)[0]


        def delete_claim(claim: str) -> None:
            """Delete the claim and its jobs, and wait for LINSTOR to free the
            volume, the next one needs the space"""
            volume = volume_of(claim)
            master1.succeed(f"kubectl delete jobs,persistentvolumeclaims --selector claim={claim} --wait")
            retry(lambda _: linstor_resources(volume) == [])


        replicated = [name for name, spec in classes.items() if spec["drbd"]]
        nfs_server = master1.execute(f"kubectl --namespace {NAMESPACE} get daemonset linstor-csi-nfs-server")[0] == 0
        if others and replicated and nfs_server:
            with subtest("a ReadWriteMany volume is shared over nfs"):
                # NOTE: each writer leaves a file named after itself, waits for
                # the files of the others and prints all of them
                writers = others[:2]
                files = " ".join(f"/data/{writer}" for writer in writers)
                all_written = " && ".join(f"[ -e /data/{writer} ]" for writer in writers)
                most_replicas = max(replicated, key=lambda name: (classes[name]["replicas"], name))
                apply_claim(
                    "rwx",
                    most_replicas,
                    "ReadWriteMany",
                    "256Mi",
                    {
                        f"rwx-{writer}": (
                            writer,
                            f"echo {writer} > /data/{writer} && until {all_written}; do sleep 1; done && cat {files}",
                        )
                        for writer in writers
                    },
                )
                for writer in writers:
                    out = job_logs(f"rwx-{writer}")
                    assert set(out.split()) == set(writers), out
                delete_claim("rwx")


        def assert_placement(claim: str, spec: dict) -> None:
            """Assert that LINSTOR placed the volume of the claim as its
            StorageClass asks: the right number of diskful copies with one on
            master1, DRBD only when replicated, and a local volume pinned to
            master1"""
            volume = volume_of(claim)
            resources = linstor_resources(volume)
            diskful = [
                resource["node_name"]
                for resource in resources
                if "DISKLESS" not in resource.get("flags", [])
            ]
            assert len(diskful) == spec["replicas"] and "master1" in diskful, resources
            layers = {resource["layer_object"]["type"] for resource in resources}
            assert layers == ({"DRBD"} if spec["drbd"] else {"STORAGE"}), resources
            if not spec["drbd"]:
                affinity = master1.succeed(
                    f"kubectl get persistentvolume {volume} --output jsonpath='{{.spec.nodeAffinity}}'"
                )
                assert "master1" in affinity and not any(other in affinity for other in others), affinity


        for storage_class, spec in classes.items():
            with subtest(f"a {storage_class} volume takes a write"):
                claim = f"probe-{storage_class}"
                apply_claim(claim, storage_class, "ReadWriteOnce", "256Mi", {claim: ("master1", PROBE)})
                out = job_logs(claim)
                assert out.strip() == "written", out
                assert_placement(claim, spec)
                delete_claim(claim)
      '';
    };
in
{
  # NOTE: single node, only the local StorageClasses
  vm-linstor-1 = mkTest {
    name = "vm-linstor-1";
    nodes.master1 = {
      imports = [ common ];
      sinan.k8s.bootstrap.charts.linstor-cluster.valuesFiles = lib.mkAfter [
        ../../../values/linstor-cluster/values.minimal.yaml
      ];
      virtualisation.memorySize = 4 * 1024;
    };
  };

  # NOTE: multi node, all StorageClasses tested
  vm-linstor-3 = mkTest {
    name = "vm-linstor-3";
    nodes = lib.genAttrs masters (_: {
      imports = [ common ];
      sinan.k8s.etcdMembers = masters;
    });
  };
}
