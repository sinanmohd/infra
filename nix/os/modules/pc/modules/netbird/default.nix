{ config, ... }:
let
  managementUrl = "https://netbird.${config.global.userdata.domain}";
in
{
  sops.secrets.netbird_setup_key = {
    sopsFile = ./secrets.yaml;
    key = "setup_key";
  };

  services.netbird = {
    enable = true;
    useRoutingFeatures = "client";

    clients.default = {
      environment = {
        NB_MANAGEMENT_URL = managementUrl;
        NB_ADMIN_URL = managementUrl;
      };
      login = {
        enable = true;
        setupKeyFile = config.sops.secrets.netbird_setup_key.path;
      };
    };
  };
}
