{ config, pkgs, ... }:
{
  home.packages = with pkgs; [
    sops
    niks3

    linux-manual
    man-pages
    man-pages-posix

    nil
    bash-language-server
  ];

  home.sessionVariables.NIKS3_SERVER_URL = "https://cache.${config.global.userdata.domain}";
}
