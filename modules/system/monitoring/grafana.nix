{ config, ... }:
let
  subdomain = "logs";
  inherit (config.monitoring) ports;
in
{
  dns.records.${subdomain}.host = "homelab";

  flake.modules.nixos.homelab =
    { config, ... }:
    let
      inherit (config.system) ddns;
      domain = "${subdomain}.${ddns.domain}";
      issuer = "https://auth.${ddns.domain}";
      port = 3030; # 3000 is adguardhome's web UI, 3001 is aurral (nixflix default)

      secret = name: "$__file{${config.sops.secrets."grafana/${name}".path}}";
    in
    {
      sops.secrets = {
        "grafana/secret-key".owner = "grafana";
        "grafana/oidc-client-id".owner = "grafana";
        "grafana/oidc-client-secret".owner = "grafana";
      };

      services.grafana = {
        enable = true;

        settings = {
          server = {
            http_addr = "127.0.0.1";
            http_port = port;
            inherit domain;
            root_url = "https://${domain}/";
          };

          security = {
            secret_key = secret "secret-key";
            disable_initial_admin_creation = true;
          };

          auth.disable_login_form = true;

          # Endpoints from pocket-id's backend/internal/oidc/discovery_handler.go
          "auth.generic_oauth" = {
            enabled = true;
            name = "Pocket ID";
            client_id = secret "oidc-client-id";
            client_secret = secret "oidc-client-secret";
            scopes = "openid email profile groups";
            auth_url = "${issuer}/authorize";
            token_url = "${issuer}/api/oidc/token";
            api_url = "${issuer}/api/oidc/userinfo";
            use_pkce = true;
            login_attribute_path = "preferred_username";
            role_attribute_path = "contains(groups[*], 'admins') && 'GrafanaAdmin' || 'Viewer'";
            allow_assign_grafana_admin = true;
            auto_login = true;
            allow_sign_up = true;
          };

          # Alerting > History and each rule's "Show state history" read from Loki in OSS
          # (grafana.com/docs/grafana/latest/alerting/set-up/configure-alert-state-history/); kept
          # for Loki's own retention (loki.nix)
          "unified_alerting.state_history" = {
            enabled = true;
            backend = "loki";
            loki_remote_url = "http://127.0.0.1:${toString config.services.loki.configuration.server.http_listen_port}";
          };

          analytics.reporting_enabled = false;
        };

        provision.datasources.settings = {
          apiVersion = 1;
          datasources = [
            {
              name = "Loki";
              uid = "loki";
              type = "loki";
              url = "http://127.0.0.1:${toString ports.loki}";
              isDefault = true;
            }
            {
              name = "Prometheus";
              uid = "prometheus";
              type = "prometheus";
              url = "http://127.0.0.1:${toString ports.prometheus}";
            }
          ];
        };
      };

      services.nginx.virtualHosts.${domain} = {
        forceSSL = true;
        useACMEHost = ddns.domain;

        locations."/" = {
          proxyPass = "http://127.0.0.1:${toString port}";
          recommendedProxySettings = true;
          proxyWebsockets = true;
        };
      };
    };
}
