{ config, ... }:
let
  managementUrl = "https://netbird.${config.global.userdata.domain}";
in
{
  services.netbird = {
    enable = true;
    useRoutingFeatures = "client";

    clients.default.environment = {
      NB_MANAGEMENT_URL = managementUrl;
      NB_ADMIN_URL = managementUrl;
    };
  };
}
