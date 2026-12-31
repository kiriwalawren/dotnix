{ inputs, ... }:
let
  subdomain = "niks3";
in
{
  config.dns.records.${subdomain}.host = "homelab";

  config.flake.modules.nixos.homelab =
    { config, ... }:
    let
      inherit (config.system) ddns;
      domain = "${subdomain}.${ddns.domain}";
      secret = name: config.sops.secrets.${name}.path;
    in
    {
      imports = [ inputs.niks3.nixosModules.default ];

      sops.secrets = {
        "backblaze/kiriwalawrencache/key-id".owner = "niks3";
        "backblaze/kiriwalawrencache/application-key".owner = "niks3";
        "niks3/api-token".owner = "niks3";
        "niks3/signing-key".owner = "niks3";
      };

      services.niks3 = {
        enable = true;

        s3 = {
          endpoint = "s3.us-east-005.backblazeb2.com";
          bucket = "kiriwalawrencache";
          region = "us-east-005";
          accessKeyFile = secret "backblaze/kiriwalawrencache/key-id";
          secretKeyFile = secret "backblaze/kiriwalawrencache/application-key";
        };

        apiTokenFile = secret "niks3/api-token";
        signKeyFiles = [ (secret "niks3/signing-key") ];

        # Reads go straight to B2 through Cloudflare, which adds Content-Encoding: zstd
        cacheUrl = "https://cache.${ddns.domain}";
        serverUrl = "https://${domain}";

        oidc.providers.github = {
          issuer = "https://token.actions.githubusercontent.com";
          audience = "https://${domain}";
          boundClaims.repository = [ "kiriwalawren/dotnix" ];
        };

        nginx = {
          enable = true;
          inherit domain;
          enableACME = false;
        };
      };

      services.nginx.virtualHosts.${domain}.useACMEHost = ddns.domain;
    };
}
