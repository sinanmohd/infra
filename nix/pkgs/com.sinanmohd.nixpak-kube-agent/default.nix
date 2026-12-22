{
  lib,
  writeText,
  writers,
  kubectl,
  libSinan,
}:
let
  # NOTE: @USER@ is replaced with $USER at runtime
  agent = {
    name = "@USER@-agent";
    namespace = "kube-system";
  };
  manifests = writeText "kube-agent.json" (
    builtins.toJSON {
      apiVersion = "v1";
      kind = "List";
      items = [
        {
          apiVersion = "v1";
          kind = "ServiceAccount";
          metadata = agent;
        }
      ]
      ++ libSinan.mkKubeAgentAccess {
        namePrefix = agent.name;
        rbacSubject = {
          kind = "ServiceAccount";
          inherit (agent) name namespace;
        };
        isAgentRequestCel = ''request.userInfo.username == "system:serviceaccount:${agent.namespace}:${agent.name}"'';
        requestOwnerCel = ''"@USER@"'';
      };
    }
  );
in
lib.addMetaAttrs
  {
    description = "Derive the kubeconfig of a sandboxed agent from the user's, with every user swapped for a short lived agent token";
  }
  (
    writers.writePython3Bin "nixpak-kube-agent" {
      makeWrapperArgs = [
        "--prefix"
        "PATH"
        ":"
        (lib.makeBinPath [ kubectl ])
        "--add-flags"
        "--manifests=${manifests}"
      ];
    } (builtins.readFile ./nixpak-kube-agent.py)
  )
