let
  subdomain = "tv";
in
{
  dns.records.${subdomain}.host = "homelab";

  flake.modules.nixos.homelab = { config, ... }: {
    sops.secrets = {
      "sonarr/api_key" = { };
      "sonarr/oidc-client-secret" = { };
    };

    system.backup.paths = [ config.nixflix.sonarr.dataDir ];

    nixflix.sonarr = {
      enable = true;
      inherit subdomain;
      anime.enable = true;

      config = {
        apiKey._secret = config.sops.secrets."sonarr/api_key".path;
        hostConfig = {
          authenticationMethod = "oidc";
          # nginx, whose forwarded HTTPS headers the app must accept
          trustedNetworks = "127.0.0.1";
          username = null;
          password = null;
          oidc = {
            authority = "https://auth.${config.system.ddns.domain}";
            clientId = "5cbf178d-0cf9-49fb-8f49-c0e82d829ddc";
            clientSecret._secret = config.sops.secrets."sonarr/oidc-client-secret".path;
            # the one user allowed; matched against the verified email claim
            userIdentifier = "kiri@airelas.com";
          };
        };
        delayProfiles = [
          {
            enableUsenet = true;
            enableTorrent = true;
            preferredProtocol = "usenet";
            usenetDelay = 0;
            torrentDelay = 0;
            bypassIfHighestQuality = true;
            bypassIfAboveCustomFormatScore = false;
            minimumCustomFormatScore = 0;
            order = 2147483647;
            tags = [ ];
            id = 1;
          }
        ];
      };
    };
  };
}
