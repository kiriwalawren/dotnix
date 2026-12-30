let
  subdomain = "auth";
in
{
  dns.records.${subdomain} = {
    host = "vps";
    visibility = "public";
  };

  flake.modules.nixos.vps =
    { config, lib, ... }:
    let
      domain = "${subdomain}.${config.system.ddns.domain}";
    in
    {
      options.system.auth = {
        issuer = lib.mkOption {
          type = lib.types.str;
          default = "https://${domain}";
          readOnly = true;
        };

        headscaleClientId = lib.mkOption {
          type = lib.types.str;
          default = "62a2d93a-4442-4e94-8d4d-2de1c61ade61";
          readOnly = true;
        };
      };

      config = {
        sops.secrets = {
          "pocket-id/encryption-key" = {
            owner = "pocket-id";
            group = "pocket-id";
          };

          "pocket-id/smtp-secret" = {
            owner = "pocket-id";
            group = "pocket-id";
          };
        };

        system.backup.paths = [ config.services.pocket-id.dataDir ];

        services.pocket-id = {
          enable = true;
          credentials = {
            ENCRYPTION_KEY = config.sops.secrets."pocket-id/encryption-key".path;
          };
          settings = {
            APP_URL = config.system.auth.issuer;
            TRUST_PROXY = true;
            PORT = 1411;
            UI_CONFIG_DISABLED = true;
            ALLOW_USER_SIGNUPS = "withToken";
            DISABLE_ANIMATIONS = true;
            SMTP_ENABLED = true;
            SMTP_HOST = "smtp.protonmail.ch";
            SMTP_PORT = 587;
            SMTP_USER = "kiri@airelas.com";
            SMTP_PASSWORD_FILE = config.sops.secrets."pocket-id/smtp-secret".path;
            SMTP_TLS = "starttls";
            SMTP_FROM = "kiri@airelas.com";
            EMAIL_VERIFICATION = "required";
          };
        };

        # single restart in the same switch phase as headscale, which waits for it
        systemd.services.pocket-id.stopIfChanged = false;

        # Major upgrades are one-way DB migrations; never let a flake update auto-deploy one
        assertions = [
          {
            assertion = lib.versions.major config.services.pocket-id.package.version == "3";
            message = "pocket-id major version changed to ${config.services.pocket-id.package.version}: follow its upgrade guide, back up ${config.services.pocket-id.dataDir}, then bump this pin";
          }
        ];

        services.nginx.virtualHosts.${domain} = {
          forceSSL = true;
          useACMEHost = config.system.ddns.domain;

          locations."/" = {
            proxyPass = "http://127.0.0.1:${toString config.services.pocket-id.settings.PORT}";
            recommendedProxySettings = true;
          };
        };
      };
    };
}
