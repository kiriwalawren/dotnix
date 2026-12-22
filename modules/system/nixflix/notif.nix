let
  topic = "media";
in
{
  ntfy.publishTopics = [ topic ];

  flake.modules.nixos.homelab =
    { config, ... }:
    let
      # Only notify when something is requested and when it becomes available. "Available" comes
      # from Seerr's Jellyfin recently-added scan, which runs every 5 minutes.
      seerrEvents = {
        enable = true;
        onMediaApproved = false;
        onMediaDeclined = false;
        onMediaFailed = false;
        onIssueCreated = false;
        onIssueComment = false;
        onIssueResolved = false;
        onIssueReopened = false;
      };
    in
    {
      sops.secrets."notif/discord-webhook-url" = { };

      nixflix.notif = {
        discord = {
          webHookUrl._secret = config.sops.secrets."notif/discord-webhook-url".path;
          seerr = seerrEvents;
        };

        ntfy = {
          serverUrl = "http://[::1]:${toString config.services.ntfy-sh.nginx.port}";
          topics = [ topic ];
          accessToken._secret = config.sops.secrets."ntfy/homelab-token".path;
          seerr = seerrEvents;
        };
      };
    };
}
