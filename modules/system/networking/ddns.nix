{ config, lib, ... }:
let
  inherit (config.ddns) records;
in
{
  # Global register of public DNS records. Any module registers one with
  # `ddns.records.<subdomain> = "<host>";`; that host keeps the Cloudflare A
  # record pointed at its public IP.
  options.ddns.records = lib.mkOption {
    type = lib.types.attrsOf lib.types.str;
    default = { };
    description = "Public subdomain of `system.ddns.domain` -> name of the host serving it.";
  };

  config.flake.modules.nixos.base =
    { config, lib, ... }:
    let
      cfg = config.system.ddns;
      # If empty, this host is not publicly accessible
      subdomains = lib.attrNames (lib.filterAttrs (_: host: host == config.networking.hostName) records);
    in
    {
      options.system.ddns = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = false;
        };

        domain = lib.mkOption {
          default = "walawren.com";
          type = lib.types.str;
          description = "Domain to create a certificate for. If emtpy, a certificate will not be created.";
        };
      };

      config = lib.mkIf cfg.enable {
        # Explicitly create the cloudflare-ddns user/group so sops can set ownership
        # even when cloudflare-ddns service is not enabled (e.g. ACME-only, no subdomains).
        users.groups.${config.services.cloudflare-ddns.group} = { };
        users.users.${config.services.cloudflare-ddns.user} = {
          isSystemUser = true;
          inherit (config.services.cloudflare-ddns) group;
        };

        sops.secrets."cloudflare/api-token" = {
          owner = config.services.cloudflare-ddns.user or "root";
          group = "acme";
          mode = "0440";
        };
        sops.secrets."cloudflare/dns-api-token" = {
          owner = config.services.cloudflare-ddns.user or "root";
          group = "acme";
          mode = "0440";
        };
        sops.templates."cloudflare-ddns.env" = {
          owner = config.services.cloudflare-ddns.user or "root";
          group = "acme";
          mode = "0440";
          content = ''
            CLOUDFLARE_API_TOKEN=${config.sops.placeholder."cloudflare/api-token"}
            CLOUDFLARE_DNS_API_TOKEN=${config.sops.placeholder."cloudflare/dns-api-token"}
          '';
        };

        users.extraGroups.${config.services.cloudflare-ddns.group}.members = [ config.user.name ];

        services.cloudflare-ddns = lib.mkIf (subdomains != [ ]) {
          enable = true;

          domains = map (sd: "${sd}.${cfg.domain}") subdomains;
          credentialsFile = config.sops.templates."cloudflare-ddns.env".path;
        };

        security.acme = lib.mkIf (cfg.domain != "") {
          acceptTerms = true;
          defaults = {
            dnsProvider = "cloudflare";
            credentialFiles = {
              CLOUDFLARE_API_TOKEN_FILE = config.sops.secrets."cloudflare/api-token".path;
              CLOUDFLARE_DNS_API_TOKEN_FILE = config.sops.secrets."cloudflare/dns-api-token".path;
            };
            email = "${config.networking.hostName}@${cfg.domain}";
            dnsResolver = "100.64.0.6:53";
          };
          certs.${cfg.domain} = {
            domain = "*.${cfg.domain}";
            group = "nginx";
            extraLegoFlags = [ "--dns.propagation.wait=60s" ];
          };
        };
      };
    };
}
