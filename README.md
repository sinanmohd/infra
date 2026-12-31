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

## about

the k8s clusters here are single node to optimize cost for personal use, so
services without HA are expected. the stack itself, everything in this repo
from nixos to helm charts and tekton, is also used to serve multi node HA
production k8s workloads. data on the clusters still has off site backups.

it's mostly just me maintaining this, for my own use, and things change
constantly, so there are no docs beyond this readme. feel free to lurk
around and take inspiration.
