let
  subdomain = "movies";
in
{
  dns.records.${subdomain}.host = "homelab";

  flake.modules.nixos.homelab = { config, ... }: {
    sops.secrets = {
      "radarr/api_key" = { };
      "radarr/oidc-client-secret" = { };
    };

    system.backup.paths = [ config.nixflix.radarr.dataDir ];

    nixflix.radarr = {
      enable = true;
      inherit subdomain;
      config = {
        apiKey._secret = config.sops.secrets."radarr/api_key".path;
        hostConfig = {
          authenticationMethod = "oidc";
          # nginx, whose forwarded HTTPS headers the app must accept
          trustedNetworks = "127.0.0.1";
          username = null;
          password = null;
          oidc = {
            authority = "https://auth.${config.system.ddns.domain}";
            clientId = "cd017888-bf6d-4f77-9a36-707776de02aa";
            clientSecret._secret = config.sops.secrets."radarr/oidc-client-secret".path;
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
