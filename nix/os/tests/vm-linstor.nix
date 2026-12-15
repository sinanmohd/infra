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
      inputsSinan,
      ...
    }:
    let
      kubelib = inputsSinan.nix-kube-generators.lib { inherit pkgs; };
      libSinan = inputsSinan.self.lib { inherit pkgs; };

      # renovate: datasource=docker depName=ghcr.io/piraeusdatastore/piraeus-operator/piraeus
      operatorVersion = "2.12.1";
      operatorChart = kubelib.downloadHelmChart {
        repo = "oci://ghcr.io/piraeusdatastore/piraeus-operator";
        chart = "piraeus";
        version = operatorVersion;
        chartHash = "sha256-shZtaHyIOPKDeEKmVca1ONQBIk0VRUPjwM6DeYALOps=";
      };
      clusterChart = kubelib.downloadHelmChart {
        repo = "https://piraeus.io/helm-charts";
        chart = "linstor-cluster";
        # renovate: datasource=helm depName=linstor-cluster registryUrl=https://piraeus.io/helm-charts
        version = "1.3.2";
        chartHash = "sha256-EoJ0xZYOcIeM9TU4g8plUwrvxP3aewfiynQ2/7djXco=";
      };
      images = {
        operator = libSinan.ociImagePull {
          name = "quay.io/piraeusdatastore/piraeus-operator";
          tag = "v${operatorVersion}";
          digest = "sha256:1ee785f74e247928f36899e8e41b1af552a0ea3b2df5ec5d2adfa3941247535c";
          hashes = {
            amd64 = "sha256-+AmPH3yPDI+I5lLctlSr6M0AwHVAEJjVkqQJCkmVE6w=";
            arm64 = "sha256-X2PD+Sbif+2fCMh7ngtdtKwvLPq4E6VVkhUpazmEMjc=";
          };
        };
        server = libSinan.ociImagePull {
          name = "quay.io/piraeusdatastore/piraeus-server";
          tag = "v1.35.3";
          digest = "sha256:3afe7714b5a926cf40174d0336ebb1fb5805279d85fdaa0b5a82276c34560e94";
          hashes = {
            amd64 = "sha256-LopJqnPIsi03nMRW0/KsT6Kks1mS2Sz3dRBl1iAubqM=";
            arm64 = "sha256-sARCGvE/5jAr8CKqwwXlxjAasiw/D1A7XzBDHFttL9Y=";
          };
        };
        csi = libSinan.ociImagePull {
          name = "quay.io/piraeusdatastore/piraeus-csi";
          tag = "v1.13.2";
          digest = "sha256:95be1c68d34501c93c50235e99a6c692be6c03c509754bc11bcd4359049c7b35";
          hashes = {
            amd64 = "sha256-s3QjFZrsJUqBXJVW9zO1Axapkl3vsoAMmYYqhbBStOE=";
            arm64 = "sha256-l7eog06kW9C6baRQ237PV/QCs21WXGgLiigdbcLyAJ0=";
          };
        };
        nfsServer = libSinan.ociImagePull {
          name = "quay.io/piraeusdatastore/piraeus-csi-nfs-server";
          tag = "v1.13.2";
          digest = "sha256:cbd7cd57b487c258b8032ee8f0ef0faeb1e1a349b18a9767d54458e7a0d47887";
          hashes = {
            amd64 = "sha256-vdFxqZfozv2vu+iyOr+ReVxEB+HSrAErdI17tU3GGVE=";
            arm64 = "sha256-jiYMl3amTi7reiY3s0wyrnTQfWWvulHjnB2HoP9eT+0=";
          };
        };
        drbdReactor = libSinan.ociImagePull {
          name = "quay.io/piraeusdatastore/drbd-reactor";
          tag = "v1.12.0";
          digest = "sha256:45d03b2643f888f261a670629856a566962bd61c73f79ea7bf638f8cacae8f4e";
          hashes = {
            amd64 = "sha256-hGDaZkq7qI5N6TT/MJkWdEjKA04VXDH32arVTt8u4H4=";
            arm64 = "sha256-NyPFG8ArxJmPHjBRYSVYmE0CrHHPh1IoOjhEAdADrJ8=";
          };
        };
        haController = libSinan.ociImagePull {
          name = "quay.io/piraeusdatastore/piraeus-ha-controller";
          tag = "v1.3.4";
          digest = "sha256:ac13aebcbc161792373e181234d9660bbb54ac5425024d5d871992a7eb448b65";
          hashes = {
            amd64 = "sha256-rLwRje182QuCA/euQmT5YnwbK6DV1fcomR/qUBiTha4=";
            arm64 = "sha256-48P1CLxz0KAS5PG39IAjw9mTWe1gOqOqDQLA37M5tNU=";
          };
        };
        drbdShutdownGuard = libSinan.ociImagePull {
          name = "quay.io/piraeusdatastore/drbd-shutdown-guard";
          tag = "v1.1.2";
          digest = "sha256:a4adba73d07f6ba2605d0594676df47ab143e004991caadea3b7b556ead2db6e";
          hashes = {
            amd64 = "sha256-qstOGmNlaMt4euz4ZCVPeqlMeD3Zy0gLxMfEPmumcss=";
            arm64 = "sha256-GcYYt2x5T6b03+O4vCLMmdSVAbQKNSlRAOaWU6IJsIw=";
          };
        };
        affinityController = libSinan.ociImagePull {
          name = "quay.io/piraeusdatastore/linstor-affinity-controller";
          tag = "v1.5.0";
          digest = "sha256:27797e5c97d42d7b75af7a45877c6840cdc1be8c6e6d1624dc4a1a46aa79ecbf";
          hashes = {
            amd64 = "sha256-iBs+wAzDC7FiqMpK54t0tRZjmCoqh+nv/WhvauFgl7I=";
            arm64 = "sha256-dpFwqHSVsaeE7l7YtL4FrpaejKCiObFJY8AydIKT81M=";
          };
        };
        csiAttacher = libSinan.ociImagePull {
          name = "registry.k8s.io/sig-storage/csi-attacher";
          tag = "v4.13.0";
          digest = "sha256:d1a26170efed45491074ca4545c81844eee2b9043fb885ac01fb4aed6f8b72d2";
          hashes = {
            amd64 = "sha256-Cl9Q85oaLaHn5qrwLwFG+KZE/xVYZr/B7ZZcSLXFt40=";
            arm64 = "sha256-8Tdl2OGMFleabcrjIeaev7s+bua5it+XqbUwQoolQxA=";
          };
        };
        csiLivenessProbe = libSinan.ociImagePull {
          name = "registry.k8s.io/sig-storage/livenessprobe";
          tag = "v2.20.0";
          digest = "sha256:19f2cf2f40e1987c7943945deca5f65cd4e4bf5cc0657fc78a5df131861578e8";
          hashes = {
            amd64 = "sha256-2MhW8hOLWdqE6o/hLxbaVlGSMIFi83LEOp/lae+rqVs=";
            arm64 = "sha256-pJyh3rWf42lZKN5FGPiN9t++iP1iOIOyirCWkzamOsk=";
          };
        };
        csiProvisioner = libSinan.ociImagePull {
          name = "registry.k8s.io/sig-storage/csi-provisioner";
          tag = "v6.4.0";
          digest = "sha256:6ebe60fd8ed67a7f8a90d34402e9e706b274e53612d6fa5fbb8285728db622e2";
          hashes = {
            amd64 = "sha256-Yc6ILPhfVEtTt0YqpnQ9rjkzQpow5E67/7IV+9OabYQ=";
            arm64 = "sha256-RMH8UQBi1h7Vjk7BJe8RNU/dDzhJ7Qx+KUtsINVupOU=";
          };
        };
        csiSnapshotter = libSinan.ociImagePull {
          name = "registry.k8s.io/sig-storage/csi-snapshotter";
          tag = "v8.7.0";
          digest = "sha256:b03d3334f8035fa42660b166f6eb819a659a14774da020eb1b6c52cd422eaadb";
          hashes = {
            amd64 = "sha256-+qJv7DzkpRtDqeTxJCZNsDNBsccBWfk+/j+Zw2NSuq0=";
            arm64 = "sha256-88XDBmPO0At5XDf7zJUfpOwsVwq216LMC/7cxTABfHM=";
          };
        };
        csiResizer = libSinan.ociImagePull {
          name = "registry.k8s.io/sig-storage/csi-resizer";
          tag = "v2.3.0";
          digest = "sha256:48fb3deb93cd848e3c8998b6368f4322c93bb5ce4a90d1307b6dda0dbefb9a0e";
          hashes = {
            amd64 = "sha256-MjgLKOg4Tw5v9eepko1Gkw7SuwgIW2lf4fYkV9zZo3k=";
            arm64 = "sha256-EXLI9DWaIF10DdVRkcxwhfXQXmxcmngKMrLwAyZki8o=";
          };
        };
        csiNodeDriverRegistrar = libSinan.ociImagePull {
          name = "registry.k8s.io/sig-storage/csi-node-driver-registrar";
          tag = "v2.18.0";
          digest = "sha256:b7fefd08651f00ac4df1a196ed4c621c2451fbb899297fe9fad9e36c667af0c0";
          hashes = {
            amd64 = "sha256-3AJUQwa4Uqf9LyFS9OPnClKYc3lMaASZ/qbjYdk7N6Y=";
            arm64 = "sha256-s1+tM4ZyzqxXIOFKT7HbxtzoNHlKt8Tuluh35lgKEmM=";
          };
        };
      };

    in
    {
      key = "common.linstor.tests.infra.sinanmohd.com";
      imports = [ self.nixosModules.k8s ];

      # NOTE: the vms share one host disk, don't cortisol spike the disk
      services.etcd.extraConf.UNSAFE_NO_FSYNC = "true";

      sinan.k8s = {
        enable = true;
        openFirewall = true;
        linstor.enable = true;
        bootstrap.charts = {
          piraeus-operator = {
            path = operatorChart;
            namespace = "piraeus-datastore";
            valuesFiles = [ ../../../values/piraeus-operator/values.yaml ];
          };
          linstor-cluster = {
            path = clusterChart;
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
              name = "fio";
              tag = "nix";
              copyToRoot = pkgs.buildEnv {
                name = "fio-root";
                paths = [
                  pkgs.fio
                  pkgs.busybox
                ];
                pathsToLink = [ "/bin" ];
              };
            })
          ]
          ++ lib.attrValues images;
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
    also a worker, then runs fio on a volume of every LINSTOR StorageClass
    from master1 and checks where LINSTOR placed it. The StorageClasses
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
        FIO = " ".join(
            [
                "fio --filename=/data/fio.dat --size=768M",
                "--direct=1 --ioengine=libaio --runtime=20 --time_based",
                "--ramp_time=2 --output-format=json --output=/data/fio.json",
                "--name=randread --rw=randread --bs=4k --iodepth=32",
                "--name=randwrite --stonewall --rw=randwrite --bs=4k --iodepth=32",
                "--name=read --stonewall --rw=read --bs=1M --iodepth=8",
                "--name=write --stonewall --rw=write --bs=1M --iodepth=8",
                "--name=fsync --stonewall --rw=randwrite --bs=4k --iodepth=1 --fsync=1",
                "&& cat /data/fio.json",
            ]
        )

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
                    "image": "fio:nix",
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


        def fio_summary(log: str) -> dict[str, dict]:
            """The iops, bandwidth and mean latency of each fio job, from the
            side it moved the most bytes on"""
            summary: dict[str, dict] = {}
            for job in json.loads(log[log.index("{") :])["jobs"]:
                side = max(job["read"], job["write"], key=lambda side: side["io_bytes"])
                summary[job["jobname"]] = {
                    "iops": round(side["iops"]),
                    "mib_s": round(side["bw_bytes"] / 1024 / 1024, 1),
                    "lat_us": round(side["lat_ns"]["mean"] / 1000),
                }
            return summary


        def print_results(results: dict[str, dict]) -> None:
            """A table of the fio results, grouped by job"""
            print(f"{'job':<10} {'class':<20} {'iops':>8} {'MiB/s':>8} {'lat us':>8}")
            for job in next(iter(results.values())):
                for storage_class, jobs in results.items():
                    row = jobs[job]
                    print(f"{job:<10} {storage_class:<20} {row['iops']:>8} {row['mib_s']:>8} {row['lat_us']:>8}")


        results: dict[str, dict] = {}
        for storage_class, spec in classes.items():
            with subtest(f"fio on a {storage_class} volume"):
                claim = f"fio-{storage_class}"
                apply_claim(claim, storage_class, "ReadWriteOnce", "1Gi", {claim: ("master1", FIO)})
                fio_log = job_logs(claim)
                assert_placement(claim, spec)
                delete_claim(claim)
                results[storage_class] = fio_summary(fio_log)

        print_results(results)
        with open(f"{driver.out_dir}/fio.json", "w") as file:
            json.dump(results, file, indent=2)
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
