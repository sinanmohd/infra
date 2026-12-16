{
  config,
  lib,
  pkgs,
  inputsSinan,
  ...
}:

let
  domain = config.global.userdata.domain;
in
{
  security.acme.certs.${domain}.postRun = "systemctl reload nginx.service";
  networking.firewall = {
    allowedTCPPorts = [
      80
      443
    ];
    allowedUDPPorts = [ 443 ];
  };

  services.nginx = {
    enable = true;
    enableQuicBPF = true;

    recommendedTlsSettings = true;
    recommendedOptimisation = true;
    recommendedGzipSettings = true;
    recommendedProxySettings = true;
    recommendedBrotliSettings = true;
    eventsConfig = "worker_connections 1024;";
    appendHttpConfig = ''
      quic_retry on;
      quic_gso on;
      add_header Alt-Svc 'h3=":443"; ma=2592000; persist=1';
    '';

    virtualHosts =
      let
        defaultOpts = {
          # reuseport = true;
          quic = true;
          http3 = true;
          forceSSL = true;
          useACMEHost = domain;
        };
      in
      {
        "${domain}" = defaultOpts // {
          default = true;
          globalRedirect = "www.${domain}";

          extraConfig = ''
            proxy_buffering off;
            proxy_request_buffering off;
            client_max_body_size 0;
          '';

          locations = {
            "/.well-known/matrix/server".return = ''
              200 '{ "m.server": "${domain}:443" }'
            '';

            "/.well-known/matrix/client".return = ''
              200 '${
                builtins.toJSON {
                  "m.homeserver".base_url = "https://${domain}";
                  "m.identity_server".base_url = "https://vector.im";
                }
              }'
            '';

            "/.well-known/".proxyPass = "http://127.0.0.1:8085";

            "~ ^(\\/_matrix|\\/_synapse\\/client)".proxyPass =
              "http://127.0.0.1:${toString config.services.dendrite.httpPort}";
          };
        };

        "headscale.${domain}" = defaultOpts // {
          locations = {
            "/" = {
              proxyWebsockets = true;
              proxyPass = "http://localhost:${toString config.services.headscale.port}";
            };
            "= /".return = "307 https://headscale.${domain}/admin";
            "/admin".proxyPass = "http://localhost:${toString config.services.headplane.settings.server.port}";
          };
        };

        "www.${domain}" = defaultOpts // {
          extraConfig = ''
            ssl_early_data on;
          '';

          root = inputsSinan.website.packages.${pkgs.stdenv.hostPlatform.system}.website + "/share/www";
        };

        "stalwart.${domain}" = defaultOpts // {
          locations."/" = {
            proxyWebsockets = true;
            proxyPass = "http://127.0.0.1:8085";
          };
        };

        "vaultwarden.${domain}" = defaultOpts // {
          locations."/" = {
            proxyWebsockets = true;
            proxyPass = "http://127.0.0.1:${toString config.services.vaultwarden.config.ROCKET_PORT}";
          };
        };

        "minio.${domain}" = defaultOpts // {
          extraConfig = ''
            # Allow special characters in headers
            ignore_invalid_headers off;
            # Allow any size file to be uploaded.
            # Set to a value such as 1000m; to restrict file size to a specific value
            client_max_body_size 0;
            # Disable buffering
            proxy_buffering off;
            proxy_request_buffering off;
          '';
          locations."/" = {
            proxyWebsockets = true;
            proxyPass = "http://127.0.0.1:9003";
            extraConfig = ''
              # This is necessary to pass the correct IP to be hashed
              real_ip_header X-Real-IP;
              proxy_connect_timeout 300;
              chunked_transfer_encoding off;
            '';
          };
        };

        "mta-sts.${domain}" = defaultOpts // {
          extraConfig = ''
            ssl_early_data on;
          '';
          locations."= /.well-known/mta-sts.txt".return = ''200 "${
            lib.strings.concatStringsSep "\\n" [
              "version: STSv1"
              "mode: enforce"
              "mx: mail.${domain}"
              "max_age: 86400"
            ]
          }"'';
        };

        "immich.${domain}" = defaultOpts // {
          locations."/" = {
            proxyWebsockets = true;
            proxyPass = "http://${config.services.immich.host}:${builtins.toString config.services.immich.port}";
          };

          extraConfig = ''
            proxy_buffering off;
            proxy_request_buffering off;
            client_max_body_size 0;
          '';
        };
      };
  };
}
