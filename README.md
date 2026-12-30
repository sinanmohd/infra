# infra

everything i run, as code. if it's not in here, it doesn't exist.
secrets are encrypted using sops in repo. no, the keys are not in here.

## layout

- .tekton:    ci pipelines and tasks
- apps:       argocd root application, syncs appsets
- appsets:    argocd applicationsets, applied by apps/bootstrap.yaml
- charts:     helm charts for the k8s cluster
- kustomize:  plain manifests for the k8s cluster
- nix/global: stuff shared between os and home
- nix/home:   home-manager, hosts and modules
- nix/lib:    nix library functions
- nix/os:     nixos, same idea
- nix/pkgs:   my own and wrapped packages
- tofu:       opentofu modules
- values:     per chart values and sops secrets

## usage

deploy to a local machine

    nixos-rebuild switch --flake .#cez

deploy to a remote server

    deploy .#kay
