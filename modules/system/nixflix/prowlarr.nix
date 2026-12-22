let
  subdomain = "indexers";
in
{
  dns.records.${subdomain}.host = "homelab";

  flake.modules.nixos.homelab = { config, ... }: {
    sops.secrets = {
      "indexer-api-keys/DrunkenSlug" = { };
      "indexer-api-keys/NZBFinder" = { };
      "indexer-api-keys/nzblife" = { };
      "indexer-api-keys/NzbPlanet" = { };
      "indexer-api-keys/NZBgeek" = { };
      "indexer-api-keys/C411" = { };
      "prowlarr/api_key" = { };
      "prowlarr/password" = { };
    };

    system.backup.paths = [ config.nixflix.prowlarr.dataDir ];

    nixflix.flaresolverr.enable = false;

    nixflix.prowlarr = {
      enable = true;
      inherit subdomain;

      config = {
        apiKey._secret = config.sops.secrets."prowlarr/api_key".path;
        hostConfig.password._secret = config.sops.secrets."prowlarr/password".path;
        indexers = [
          # NZB Indexers
          {
            enable = true;
            name = "DrunkenSlug";
            apiKey._secret = config.sops.secrets."indexer-api-keys/DrunkenSlug".path;
          }
          {
            enable = true;
            name = "Nzb.life";
            apiKey._secret = config.sops.secrets."indexer-api-keys/nzblife".path;
          }
          {
            enable = true;
            name = "NZBFinder";
            apiKey._secret = config.sops.secrets."indexer-api-keys/NZBFinder".path;
          }
          {
            enable = true;
            name = "NzbPlanet";
            apiKey._secret = config.sops.secrets."indexer-api-keys/NzbPlanet".path;
          }
          {
            enable = true;
            name = "NZBgeek";
            apiKey._secret = config.sops.secrets."indexer-api-keys/NZBgeek".path;
          }

          # Torrent indexers
          {
            enable = true;
            name = "Nyaa.si";
            baseUrl = "https://nyaa.si/";
            radarr_compatibility = true;
            sonarr_compatibility = true;
          }
          {
            enable = true;
            name = "YTS";
            baseUrl = "https://yts.bz/";
          }
          {
            enable = true;
            name = "C411";
            apikey._secret = config.sops.secrets."indexer-api-keys/C411".path;
          }
          {
            enable = config.nixflix.flaresolverr.enable;
            name = "The Pirate Bay";
            baseUrl = "https://thepiratebay.org/";
            tags = [ "flaresolverr" ];
          }
          {
            enable = config.nixflix.flaresolverr.enable;
            name = "LimeTorrents";
            baseUrl = "https://www.limetorrents.fun/";
            tags = [ "flaresolverr" ];
          }
          {
            enable = config.nixflix.flaresolverr.enable;
            name = "TorrentDownload";
            baseUrl = "https://www.torrentdownload.info/";
            tags = [ "flaresolverr" ];
          }
        ];
      };
    };
  };
}
