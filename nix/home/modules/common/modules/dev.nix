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

  tkn-sinan = pkgs.writeShellScriptBin "tkn-sinan" ''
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
  home.packages = [
    tkn-sinan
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

  home.sessionVariables.NIKS3_SERVER_URL = "https://cache.${domain}";
}
