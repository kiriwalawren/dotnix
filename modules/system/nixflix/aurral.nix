let
  subdomain = "music";
in
{
  dns.records.${subdomain}.host = "homelab";

  flake.modules.nixos.homelab = { config, ... }: {
    sops.secrets = {
      "aurral/api-key" = { };
      "aurral/admin-password" = { };
      "aurral/oidc-client-id" = { };
      "aurral/oidc-client-secret" = { };
    };

    system.backup.paths = [ config.nixflix.aurral.dataDir ];

    nixflix.aurral = {
      enable = true;
      inherit subdomain;
      apiKey._secret = config.sops.secrets."aurral/api-key".path;

      settings = {
        users.admin = {
          password._secret = config.sops.secrets."aurral/admin-password".path;
          role = "admin";

          permissions = {
            accessFlow = true;
            addArtist = true;
            addAlbum = true;
            changeMonitoring = true;
            deleteArtist = true;
            deleteAlbum = true;
            deleteTrack = true;
          };
        };

        lastfm = {
          apiKey._secret = config.sops.secrets."lastfm/api-key".path;
          apiSecret._secret = config.sops.secrets."lastfm/shared-secret".path;
        };
      };

      oidc = {
        enable = true;
        issuer = "https://auth.${config.system.ddns.domain}";
        clientId._secret = config.sops.secrets."aurral/oidc-client-id".path;
        clientSecret._secret = config.sops.secrets."aurral/oidc-client-secret".path;
        scopes = [
          "openid"
          "profile"
          "email"
          "groups"
        ];
        adminGroups = [ "admins" ];
      };
    };
  };
}
