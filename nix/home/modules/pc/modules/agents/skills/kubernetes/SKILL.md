---
name: kubernetes
description: >-
  What the agent may do on Kubernetes clusters and how to work within it.
  Use before running kubectl, helm, k9s or any other tool against a
  cluster, when creating a dev environment on a cluster, or when a
  cluster request is forbidden or denied by an admission policy.
metadata:
  author: sinanmohd
---

# Kubernetes

## Your identity

You do not use the user's credentials. The sandbox launcher derives your
kubeconfig from the user's: the same clusters and contexts, but every
user is replaced with a token for your own agent identity. Check who you
are with:

    kubectl auth whoami

It is one of:

- `system:serviceaccount:kube-system:<owner>-agent`, a service account
  of the user who launched you. Its roles are named `<owner>-agent-*`.
- `oidc:<owner>` in the group `oidc:agent`, a person whose Keycloak
  account has the `agent` role of the `kubernetes` client. Its roles are
  named `agent-*`.

`<owner>` is the user's name, it decides which namespaces are yours (see
below).

The token is minted in the background when the sandbox starts and
expires after some hours. Until minting is done, `$KUBECONFIG` has
no clusters, and it is replaced as soon as the tokens are there,
usually within seconds. A context the launcher could not set up (cluster
unreachable, login skipped) is left out, and `$KUBECONFIG.log` says
why. When a context is still missing or the token has expired once
minting is done, ask the user to restart you. Never look for other
credentials, like the user's `~/.kube/config`, a token in a file or
a secret, and never ask the user for theirs.

## What you can do

Everywhere in the cluster you can read, but not change:

- every namespaced resource, through the built-in `view` role, except
  secrets
- nodes, persistent volumes, storage classes, CSI objects, CRDs, API
  services, admission policies, RBAC objects, ingress classes, priority and
  runtime classes
- custom resources of `gateway.networking.k8s.io`, `cilium.io`,
  `cert-manager.io`, `acme.cert-manager.io`, `postgresql.cnpg.io`,
  `velero.io`, `snapshot.storage.k8s.io`, `monitoring.coreos.com` and
  `argoproj.io`

You cannot read secrets outside your own namespaces, not even their
names: a `list` returns their contents, so it is not granted at all.
Find which secrets exist from what refers to them, like `secretKeyRef`,
`envFrom`, volumes and the secret references in custom resources. You
also cannot `exec` into pods, `port-forward`, or read the custom
resources of other API groups (some hold credentials inline).

List what you may do with:

    kubectl auth can-i --list
    kubectl auth can-i --list --namespace <namespace>

## Personal dev environments

You have full access, secrets included, to your personal dev environment
(pde) namespaces: `pde-<owner>` and `pde-<owner>-*`, like `pde-sinan` or
`pde-sinan-api`. You can create and delete them, but nothing outside
them. A new namespace does not give you access by itself; bind your pde
admin role in it first:

    kubectl create namespace pde-<owner>-<name>
    kubectl create rolebinding agent \
      --namespace pde-<owner>-<name> \
      --clusterrole <owner>-agent-pde-admin \
      --serviceaccount kube-system:<owner>-agent

With an `oidc:<owner>` identity the role is `agent-pde-admin` and the
subject is `--user oidc:<owner>`.

A namespace you create is labelled `sinanmohd.com/pde-owner=<owner>`,
and you can only manage namespaces carrying your owner: the name alone
does not decide it, since `pde-foo-bar` could belong to `foo` or to
`foo-bar`. You cannot change or remove the label. When a namespace with
one of your names denies you for the label, it was made by someone else;
ask the user to label it if it should be yours.

Every `pde-*` namespace has these limits, whoever created it:

- pod security `baseline` is enforced, `restricted` warns: no privileged
  containers, host namespaces, host ports or `hostPath` volumes. The
  labels and their versions are put back on every update, changing or
  removing them does nothing.
- services cannot be `LoadBalancer` or `NodePort`, or set `externalIPs`.
  Use `ClusterIP`.
- routes may only attach to the private gateway,
  `gateway-system/gateway-system-private`, and only to a `Gateway`.
- a rolebinding may only bind you or a service account of the same
  namespace, never other users, groups or namespaces.

Clean up a dev environment by deleting its namespace when it is no
longer needed.
