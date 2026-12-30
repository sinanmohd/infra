{
  config,
  lib,
  pkgs,
  ...
}:
let
  domain = config.global.userdata.domain;

  niks3OidcToken = pkgs.writeShellScript "niks3-oidc-token" ''
    set -e

    credential=$(
      ${lib.getExe pkgs.kubelogin-oidc} get-token \
        --oidc-issuer-url "https://auth.${domain}/realms/core" \
        --oidc-client-id niks3 \
        --grant-type device-code
    )

    printf '%s' "$credential" |
      ${lib.getExe pkgs.jq} '{
        token: .status.token,
        expires_at: .status.expirationTimestamp
      }'
  '';

  niks3-sinan = pkgs.writeShellScriptBin "niks3-sinan" ''
    export NIKS3_SERVER_URL="https://cache.${domain}"

    for arg in "$@"; do
      case "$arg" in
        --auth-token* | -auth-token*)
          exec ${lib.getExe pkgs.niks3} "$@"
          ;;
      esac
    done

    case "$1" in
      push | gc)
        command=$1
        shift
        exec ${lib.getExe pkgs.niks3} "$command" \
          --auth-token-script ${niks3OidcToken} "$@"
        ;;
      pins)
        if [ "$#" -ge 2 ]; then
          subcommand=$2
          shift 2
          exec ${lib.getExe pkgs.niks3} pins "$subcommand" \
            --auth-token-script ${niks3OidcToken} "$@"
        fi
        ;;
    esac

    exec ${lib.getExe pkgs.niks3} "$@"
  '';
in
{
  programs = {
    gh = {
      enable = true;
      settings.git_protocol = "ssh";
      gitCredentialHelper.enable = false;
    };

    direnv = {
      enable = true;
      nix-direnv.enable = true;
      silent = true;
    };
  };

  home.packages = [
    niks3-sinan
  ]
  ++ (with pkgs; [
    sops
    niks3

    linux-manual
    man-pages
    man-pages-posix

    nil
    bash-language-server
  ]);
}
