/**
  RBAC and admission policies that let a coding agent read everything
  but Secrets, and give it full access to its own `pde-<owner>` and
  `pde-<owner>-*` namespaces. RBAC cannot match a namespace prefix, so
  the namespace and rolebinding writes are granted cluster wide and
  admission policies narrow them down. Every `pde-*` namespace, whoever
  made it, gets pod security and exposure limits.

  # Inputs

  `args`

  : An attribute set containing:

    `namePrefix`

    : Prefix of every object name, like `agent` or `@USER@-agent`

    `rbacSubject`

    : RBAC subject the roles are bound to, a group or service account

    `isAgentRequestCel`

    : CEL bool, true when the admission request comes from the agent

    `requestOwnerCel`

    : CEL string, the owner of the request, which its pde namespaces are
      named after

    `allowedGateways`

    : Gateways the routes in pde namespaces may attach to, a list of
      `{ name; namespace; }`, `gateway-system/gateway-system-private` by
      default

  # Type

  ```
  mkKubeAgentAccess :: { namePrefix :: String; rbacSubject :: AttrSet; isAgentRequestCel :: String; requestOwnerCel :: String; allowedGateways :: [AttrSet]; } -> [AttrSet]
  ```

  # Examples
  :::{.example}
  ## `mkKubeAgentAccess` usage example

  ```nix
  # every member of an OIDC group, owner being the username
  mkKubeAgentAccess {
    namePrefix = "agent";
    rbacSubject = {
      kind = "Group";
      name = "oidc:agent";
    };
    isAgentRequestCel = ''has(request.userInfo.groups) && "oidc:agent" in request.userInfo.groups'';
    requestOwnerCel = ''request.userInfo.username.substring(5)'';
  }
  => [ { kind = "ClusterRoleBinding"; ... } ... ]
  ```

  :::
*/
{
  namePrefix,
  rbacSubject,
  isAgentRequestCel,
  requestOwnerCel,
  allowedGateways ? [
    {
      name = "gateway-system-private";
      namespace = "gateway-system";
    }
  ],
}:
let
  allowedGatewayRefs = map (gateway: "${gateway.namespace}/${gateway.name}") allowedGateways;
  allowedGatewayRefsCel = builtins.toJSON allowedGatewayRefs;

  pdeAdmin = "${namePrefix}-pde-admin";
  aggregateLabel = "sinanmohd.com/aggregate-to-${pdeAdmin}";

  readVerbs = [
    "get"
    "list"
    "watch"
  ];
  writeVerbs = [
    "create"
    "update"
    "patch"
    "delete"
  ];
  mkClusterRoleBinding = bindingName: role: {
    apiVersion = "rbac.authorization.k8s.io/v1";
    kind = "ClusterRoleBinding";
    metadata.name = bindingName;
    roleRef = {
      apiGroup = "rbac.authorization.k8s.io";
      kind = "ClusterRole";
      name = role;
    };
    subjects = [ rbacSubject ];
  };
  mkPolicyBinding = kind: policyName: {
    apiVersion = "admissionregistration.k8s.io/v1";
    kind = "${kind}Binding";
    metadata.name = policyName;
    spec = {
      inherit policyName;
    }
    // (if kind == "ValidatingAdmissionPolicy" then { validationActions = [ "Deny" ]; } else { });
  };
in
[
  # NOTE: view already leaves out secrets, rbac, exec and port-forward, but only
  # covers namespaced resources
  (mkClusterRoleBinding "${namePrefix}-view" "view")

  {
    apiVersion = "rbac.authorization.k8s.io/v1";
    kind = "ClusterRole";
    metadata.name = "${namePrefix}-cluster-read";
    rules = [
      {
        apiGroups = [ "" ];
        resources = [
          "nodes"
          "persistentvolumes"
        ];
        verbs = readVerbs;
      }
      {
        apiGroups = [ "metrics.k8s.io" ];
        resources = [ "nodes" ];
        verbs = readVerbs;
      }
      {
        apiGroups = [ "storage.k8s.io" ];
        resources = [
          "storageclasses"
          "csidrivers"
          "csinodes"
          "volumeattachments"
        ];
        verbs = readVerbs;
      }
      {
        apiGroups = [ "apiextensions.k8s.io" ];
        resources = [ "customresourcedefinitions" ];
        verbs = readVerbs;
      }
      {
        apiGroups = [ "apiregistration.k8s.io" ];
        resources = [ "apiservices" ];
        verbs = readVerbs;
      }
      {
        apiGroups = [ "admissionregistration.k8s.io" ];
        resources = [ "*" ];
        verbs = readVerbs;
      }
      {
        apiGroups = [ "rbac.authorization.k8s.io" ];
        resources = [ "*" ];
        verbs = readVerbs;
      }
      {
        apiGroups = [
          "networking.k8s.io"
          "scheduling.k8s.io"
          "node.k8s.io"
        ];
        resources = [
          "ingressclasses"
          "priorityclasses"
          "runtimeclasses"
        ];
        verbs = readVerbs;
      }
      # WARN: whole groups, only add a group whose custom resources never hold
      # credentials inline.
      {
        apiGroups = [
          "gateway.networking.k8s.io"
          "cilium.io"
          "cert-manager.io"
          "acme.cert-manager.io"
          "postgresql.cnpg.io"
          "velero.io"
          "snapshot.storage.k8s.io"
          "monitoring.coreos.com"
          "argoproj.io"
        ];
        resources = [ "*" ];
        verbs = readVerbs;
      }
    ];
  }
  (mkClusterRoleBinding "${namePrefix}-cluster-read" "${namePrefix}-cluster-read")

  # NOTE: admin plus what admin lacks for a dev env, the agent binds it to
  # itself in each pde-<owner>[-*] namespace it creates
  {
    apiVersion = "rbac.authorization.k8s.io/v1";
    kind = "ClusterRole";
    metadata.name = pdeAdmin;
    aggregationRule.clusterRoleSelectors = [
      { matchLabels."rbac.authorization.k8s.io/aggregate-to-admin" = "true"; }
      { matchLabels.${aggregateLabel} = "true"; }
    ];
  }
  {
    apiVersion = "rbac.authorization.k8s.io/v1";
    kind = "ClusterRole";
    metadata = {
      name = "${pdeAdmin}-extra";
      labels.${aggregateLabel} = "true";
    };
    rules = [
      {
        apiGroups = [ "gateway.networking.k8s.io" ];
        resources = [
          "httproutes"
          "grpcroutes"
        ];
        verbs = readVerbs ++ writeVerbs;
      }
      {
        apiGroups = [ "cilium.io" ];
        resources = [ "ciliumnetworkpolicies" ];
        verbs = readVerbs ++ writeVerbs;
      }
    ];
  }

  # WARN: cluster wide on its own, ${namePrefix}-pde-scope is what keeps it to
  # pde-<owner>[-*]. Never apply this without that policy and its binding
  {
    apiVersion = "rbac.authorization.k8s.io/v1";
    kind = "ClusterRole";
    metadata.name = "${namePrefix}-pde-manager";
    rules = [
      {
        apiGroups = [ "" ];
        resources = [ "namespaces" ];
        verbs = writeVerbs;
      }
      {
        apiGroups = [ "rbac.authorization.k8s.io" ];
        resources = [ "rolebindings" ];
        verbs = writeVerbs;
      }
      {
        apiGroups = [ "rbac.authorization.k8s.io" ];
        resources = [ "clusterroles" ];
        resourceNames = [ pdeAdmin ];
        verbs = [ "bind" ];
      }
    ];
  }
  (mkClusterRoleBinding "${namePrefix}-pde-manager" "${namePrefix}-pde-manager")

  {
    apiVersion = "admissionregistration.k8s.io/v1";
    kind = "ValidatingAdmissionPolicy";
    metadata.name = "${namePrefix}-pde-scope";
    spec = {
      failurePolicy = "Fail";
      matchConstraints.resourceRules = [
        {
          apiGroups = [ "" ];
          apiVersions = [ "*" ];
          operations = [
            "CREATE"
            "UPDATE"
            "DELETE"
          ];
          resources = [ "namespaces" ];
        }
        {
          apiGroups = [ "rbac.authorization.k8s.io" ];
          apiVersions = [ "*" ];
          operations = [
            "CREATE"
            "UPDATE"
            "DELETE"
          ];
          resources = [ "rolebindings" ];
        }
      ];
      matchConditions = [
        {
          name = "is-agent";
          expression = isAgentRequestCel;
        }
      ];
      variables = [
        {
          name = "owner";
          expression = requestOwnerCel;
        }
        {
          name = "base";
          expression = ''"pde-" + variables.owner'';
        }
        {
          name = "prefix";
          expression = ''variables.base + "-"'';
        }
        {
          name = "current";
          expression = "request.operation == 'DELETE' ? oldObject : object";
        }
      ];
      validations = [
        {
          expression = ''variables.owner != ""'';
          message = "the agent has no owner to scope its pde namespaces to";
        }
        {
          expression = ''
            request.resource.resource != "namespaces"
              || variables.current.metadata.name == variables.base
              || variables.current.metadata.name.startsWith(variables.prefix)
          '';
          messageExpression = ''"the agent may only manage namespaces named " + variables.base + " or " + variables.prefix + "*"'';
        }
        {
          expression = ''
            request.resource.resource != "rolebindings"
              || request.namespace == variables.base
              || request.namespace.startsWith(variables.prefix)
          '';
          messageExpression = ''"the agent may only manage rolebindings in the " + variables.base + " or " + variables.prefix + "* namespaces"'';
        }
        {
          # NOTE: itself or service accounts of the same namespace
          expression = ''
            request.resource.resource != "rolebindings"
              || request.operation == "DELETE"
              || !has(object.subjects)
              || object.subjects.all(s,
                (s.kind == "User" && s.name == request.userInfo.username)
                  || (s.kind == "ServiceAccount" && has(s.namespace) && (
                    s.namespace == request.namespace
                      || "system:serviceaccount:" + s.namespace + ":" + s.name
                        == request.userInfo.username
                  ))
              )
          '';
          message = "the agent may only bind itself or service accounts of the same namespace";
        }
      ];
    };
  }
  (mkPolicyBinding "ValidatingAdmissionPolicy" "${namePrefix}-pde-scope")

  # NOTE: full access to a namespace allows privileged or hostPath pods, which
  # is root on the node. Pinned on every write, so removing the labels does not
  # stick
  {
    apiVersion = "admissionregistration.k8s.io/v1";
    kind = "MutatingAdmissionPolicy";
    metadata.name = "${namePrefix}-pde-pod-security";
    spec = {
      failurePolicy = "Fail";
      reinvocationPolicy = "Never";
      matchConstraints.resourceRules = [
        {
          apiGroups = [ "" ];
          apiVersions = [ "v1" ];
          operations = [
            "CREATE"
            "UPDATE"
          ];
          resources = [ "namespaces" ];
        }
      ];
      matchConditions = [
        {
          name = "is-pde";
          expression = ''object.metadata.name.startsWith("pde-")'';
        }
      ];
      mutations = [
        {
          patchType = "ApplyConfiguration";
          applyConfiguration.expression = ''
            Object{
              metadata: Object.metadata{
                labels: {
                  "pod-security.kubernetes.io/enforce": "baseline",
                  "pod-security.kubernetes.io/warn": "restricted"
                }
              }
            }
          '';
        }
      ];
    };
  }
  (mkPolicyBinding "MutatingAdmissionPolicy" "${namePrefix}-pde-pod-security")

  # NOTE: keeps pde-* off the public gateway, the LoadBalancer pools and node
  # ports. externalIPs lets a service intercept traffic to any address
  # (CVE-2020-8554)
  {
    apiVersion = "admissionregistration.k8s.io/v1";
    kind = "ValidatingAdmissionPolicy";
    metadata.name = "${namePrefix}-pde-exposure";
    spec = {
      failurePolicy = "Fail";
      matchConstraints.resourceRules = [
        {
          apiGroups = [ "" ];
          apiVersions = [ "*" ];
          operations = [
            "CREATE"
            "UPDATE"
          ];
          resources = [ "services" ];
        }
        {
          apiGroups = [ "gateway.networking.k8s.io" ];
          apiVersions = [ "*" ];
          operations = [
            "CREATE"
            "UPDATE"
          ];
          resources = [
            "httproutes"
            "grpcroutes"
          ];
        }
      ];
      matchConditions = [
        {
          name = "is-pde";
          expression = ''request.namespace.startsWith("pde-")'';
        }
      ];
      validations = [
        {
          expression = ''
            request.resource.resource != "services"
              || !has(object.spec.type)
              || !(object.spec.type in ["LoadBalancer", "NodePort"])
          '';
          message = "pde-* services cannot be LoadBalancer or NodePort";
        }
        {
          expression = ''
            request.resource.resource != "services"
              || !has(object.spec.externalIPs)
              || size(object.spec.externalIPs) == 0
          '';
          message = "pde-* services cannot set externalIPs";
        }
        {
          expression = ''
            request.resource.resource == "services"
              || !has(object.spec.parentRefs)
              || object.spec.parentRefs.all(p,
                has(p.namespace)
                  && (p.namespace + "/" + p.name) in ${allowedGatewayRefsCel}
              )
          '';
          message = "pde-* routes may only attach to ${builtins.concatStringsSep ", " allowedGatewayRefs}";
        }
      ];
    };
  }
  (mkPolicyBinding "ValidatingAdmissionPolicy" "${namePrefix}-pde-exposure")
]
