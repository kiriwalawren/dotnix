{
  flake.modules.nixos.homelab = { config, ... }: {
    sops.secrets = {
      "sonarr-anime/api_key" = { };
      "sonarr-anime/oidc-client-secret" = { };
    };

    system.backup.paths = [ config.nixflix.sonarr-anime.dataDir ];

    nixflix.sonarr-anime = {
      enable = true;
      subdomain = "anime";

      config = {
        apiKey._secret = config.sops.secrets."sonarr-anime/api_key".path;
        hostConfig = {
          authenticationMethod = "oidc";
          # nginx, whose forwarded HTTPS headers the app must accept
          trustedNetworks = "127.0.0.1";
          username = null;
          password = null;
          oidc = {
            authority = "https://auth.${config.system.ddns.domain}";
            clientId = "96d097f0-581b-4829-94c6-9c8d8105bf7f";
            clientSecret._secret = config.sops.secrets."sonarr-anime/oidc-client-secret".path;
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
