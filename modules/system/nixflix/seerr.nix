let
  subdomain = "request";
in
{
  dns.records.${subdomain}.host = "homelab";

  flake.modules.nixos.homelab = { config, ... }: {
    sops.secrets."seerr/api_key" = { };

    system.backup.paths = [ config.nixflix.seerr.dataDir ];

    nixflix.seerr = {
      enable = true;
      inherit subdomain;
      apiKey._secret = config.sops.secrets."seerr/api_key".path;
      settings.users.defaultPermissions = 160;
    };
  };
}
