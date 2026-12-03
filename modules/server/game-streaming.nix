{
  flake.modules.nixos.game-streaming =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      # ROM library shared by the streamed emulators
      systemd.tmpfiles.settings."10-games" =
        let
          root = "${config.nixflix.mediaDir}/games/emulation";
          systems = [
            "PSX"
            "PS2"
            "PS3"
            "PSP"
            "GameCube"
            "N64"
            "NDS"
            "GBA"
            "GB"
            "SNES"
            "NES"
            "Genesis"
            "Master System"
            "Game Gear"
            "Arcade"
            "Virtual Boy"
            "Atari 2600"
            "Atari 7800"
            "Lynx"
            "WonderSwan"
            "Neo Geo Pocket"
            "PC Engine"
          ];
        in
        lib.genAttrs
          (
            [
              (dirOf root)
              root
            ]
            ++ map (s: "${root}/${s}") systems
          )
          (_: {
            d = {
              inherit (config.nixflix.globals.libraryOwner) user group;
              mode = "0775";
            };
          });

      services.sunshine = {
        enable = true;
        autoStart = true;
        capSysAdmin = true;
        # Sunshine 2026.906+ maps a connector to its last plane, which is gamescope's overlay
        # (LizardByte/Sunshine#5839); keep the first plane's index instead
        package = pkgs.sunshine.overrideAttrs (old: {
          patches = (old.patches or [ ]) ++ [ ./sunshine-kms-first-plane.patch ];
        });

        settings = {
          sunshine_name = config.networking.hostName;
          csrf_allowed_origins = "https://games.${config.system.ddns.domain}";
          # KMS capture with the vulkan encoder streams black on homelab; VA-API reads the same plane fine
          encoder = "vaapi";
        };
      };

      services.nginx.virtualHosts."games.${config.system.ddns.domain}" = {
        forceSSL = true;
        useACMEHost = config.system.ddns.domain;

        # web UI (port + 1) is https-only with a self-signed cert
        locations."/" = {
          proxyPass = "https://127.0.0.1:${toString (config.services.sunshine.settings.port + 1)}";
          recommendedProxySettings = true;
        };
      };
    };
}
