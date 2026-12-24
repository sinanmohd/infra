{ config, ... }:
let
  domain = config.global.userdata.domain;
in
{
  nix.settings = {
    extra-substituters = [
      "https://cache.${domain}"
    ];
    extra-trusted-public-keys = [
      "cache.${domain}-1:MYLIatH24Fwo5Z8tbA7Rd1hBWmw9UsQ0bk8/33Q1NYM="
    ];
  };
}
