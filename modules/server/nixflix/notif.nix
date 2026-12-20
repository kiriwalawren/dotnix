{
  flake.modules.nixos.homelab =
    {
      config,
      lib,
      options,
      ...
    }:
    let
      # Seerr only for new requests; "available" comes from the Starr apps below, since Seerr's
      # availability sync runs only once or twice a day
      seerrRequests = {
        enable = true;
        onMediaApproved = false;
        onMediaDeclined = false;
        onMediaAvailable = false;
        onMediaFailed = false;
        onIssueCreated = false;
        onIssueComment = false;
        onIssueResolved = false;
        onIssueReopened = false;
      };

      # Enable `service` on `connector` with every trigger off except `trigger`. Trigger names are
      # read from nixflix's option declarations, since each connector supports a different set.
      only =
        connector: service: trigger:
        let
          subOptions = opt: opt.type.getSubOptions [ ];
          serviceOptions = subOptions (subOptions (subOptions options.nixflix.notif).${connector}).${service};
          triggers = lib.filter (lib.hasPrefix "on") (lib.attrNames serviceOptions);
        in
        lib.genAttrs triggers (t: t == trigger) // { enable = true; };

      # Sonarr's onImportComplete fires once per download (one message for a season pack),
      # unlike onDownload ("On File Import"), which fires per episode file
      imported = connector: {
        radarr = only connector "radarr" "onDownload";
        sonarr = only connector "sonarr" "onImportComplete";
        sonarr-anime = only connector "sonarr-anime" "onImportComplete";
      };
    in
    {
      sops.secrets."notif/discord-webhook-url" = { };

      nixflix.notif = {
        discord = imported "discord" // {
          webHookUrl._secret = config.sops.secrets."notif/discord-webhook-url".path;
          seerr = seerrRequests;
        };

        ntfy = imported "ntfy" // {
          serverUrl = "http://[::1]:${toString config.services.ntfy-sh.nginx.port}";
          topics = [ "media" ];
          accessToken._secret = config.sops.secrets."ntfy/homelab-token".path;
          seerr = seerrRequests;
        };
      };
    };
}
