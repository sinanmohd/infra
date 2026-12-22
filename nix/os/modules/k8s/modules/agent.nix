{
  config,
  lib,
  pkgs,
  inputsSinan,
  ...
}:
let
  cfg = config.sinan.k8s.agent;
  libSinan = inputsSinan.self.lib { inherit pkgs; };
  prefixLength = toString (lib.stringLength cfg.usernamePrefix);

  objects = libSinan.mkKubeAgentAccess {
    namePrefix = "agent";
    rbacSubject = {
      apiGroup = "rbac.authorization.k8s.io";
      kind = "Group";
      name = cfg.group;
    };
    isAgentRequestCel = ''
      has(request.userInfo.groups) && "${cfg.group}" in request.userInfo.groups
    '';
    requestOwnerCel = ''
      request.userInfo.username.startsWith("${cfg.usernamePrefix}")
        ? request.userInfo.username.substring(${prefixLength})
        : ""
    '';
  };
in
{
  options.sinan.k8s.agent = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Whether to give coding agents of the members of an OIDC group read
        only access, secrets excluded, plus full access to their own
        pde-<username> and pde-<username>-* namespaces.
      '';
    };
    group = lib.mkOption {
      type = lib.types.str;
      default = "oidc:agent";
      description = ''
        Kubernetes group of the agent users, with the group prefix of the
        OIDC claim mapping.
      '';
    };
    usernamePrefix = lib.mkOption {
      type = lib.types.str;
      default = "oidc:";
      description = ''
        Username prefix of the OIDC claim mapping, stripped to get the owner
        of the pde-<owner> and pde-<owner>-* namespaces.
      '';
    };
  };

  config = lib.mkIf (config.sinan.k8s.enable && cfg.enable) {
    services.kubernetes.addonManager.bootstrapAddons = lib.listToAttrs (
      map (object: {
        name = lib.toLower "agent-${object.kind}-${object.metadata.name}";
        value = object;
      }) objects
    );
  };
}
