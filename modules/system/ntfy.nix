{ config, lib, ... }:
let
  subdomain = "ntfy";
  inherit (config.ntfy) publishTopics;
in
{
  config.dns.records.${subdomain}.host = "homelab";

  # Publishers (alerting.nix, nixflix/notif.nix) register the topics they send
  # to; the `homelab` user gets write-only access to exactly those.
  options.ntfy.publishTopics = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    description = "Topics the `homelab` ntfy user may publish to.";
  };

  config.flake.modules.nixos.homelab =
    { config, ... }:
    let
      inherit (config.system) ddns;
      domain = "${subdomain}.${ddns.domain}";
      placeholder = config.sops.placeholder;
    in
    {
      sops.secrets = {
        "ntfy/user-password-hash" = { };
        "ntfy/homelab-password-hash" = { };
        # Read by grafana's contact point and seerr's ntfy agent
        "ntfy/homelab-token" = {
          owner = "grafana";
          mode = "0440";
        };
      };

      # Declarative users/ACLs/tokens (ntfy cmd/serve.go auth-users/auth-access/auth-tokens).
      # `homelab` may only publish to the registered topics.
      sops.templates."ntfy.env".content = ''
        NTFY_AUTH_USERS=kiri:${placeholder."ntfy/user-password-hash"}:admin,homelab:${
          placeholder."ntfy/homelab-password-hash"
        }:user
        NTFY_AUTH_ACCESS=${
          lib.concatMapStringsSep "," (topic: "homelab:${topic}:wo") (
            lib.sort lib.lessThan (lib.unique publishTopics)
          )
        }
        NTFY_AUTH_TOKENS=homelab:${placeholder."ntfy/homelab-token"}:homelab
      '';

      services.ntfy-sh = {
        enable = true;
        environmentFile = config.sops.templates."ntfy.env".path;

        nginx = {
          enable = true;
          virtualHost = domain;
        };

        settings = {
          base-url = "https://${domain}";
          behind-proxy = true;
          auth-default-access = "deny-all";
        };
      };

      services.nginx.virtualHosts.${domain} = {
        useACMEHost = ddns.domain;

        # The module already sets the websocket upgrade headers and timeouts; add the rest of ntfy's
        # recommended proxy config (docs/config.md): forwarded Host/X-Forwarded-For, which
        # `behind-proxy` relies on, and no buffering so streamed subscriptions aren't held back.
        locations."/" = {
          recommendedProxySettings = true;
          extraConfig = ''
            proxy_buffering off;
            proxy_request_buffering off;
            proxy_redirect off;
          '';
        };
      };
    };
}
