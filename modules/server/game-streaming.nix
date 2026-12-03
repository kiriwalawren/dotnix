{
  flake.modules.nixos.game-streaming =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      romRoot = "${config.nixflix.mediaDir}/games/emulation";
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

      # v2026.12; the image registry only carries commit tags
      wolfCommit = "1794ab4444981d4e03f71ab729f3a1d2cafcdf4b";
      wolfDefaultConfig = pkgs.fetchurl {
        url = "https://raw.githubusercontent.com/games-on-whales/wolf/${wolfCommit}/src/moonlight-server/state/default/config.v7.toml";
        hash = "sha256-+520O200pf0/LXDD0AAfh/TOSovaRaQTOcnMAAneD18=";
      };

      inputDevices = "GOW_REQUIRED_DEVICES=/dev/input/* /dev/dri/* /dev/nvidia*";
      hostConfig =
        extra:
        builtins.toJSON {
          HostConfig = {
            IpcMode = "host";
            Privileged = false;
            DeviceCgroupRules = [
              "c 13:* rmw"
              "c 244:* rmw"
            ];
          }
          // extra;
        };

      # app blocks follow Wolf's default config.v7.toml and gow's es-de wolf.config.toml
      dockerApp =
        {
          title,
          name,
          image,
          icon,
          env ? [ ],
          mounts ? [ ],
          extraHostConfig ? { },
        }:
        {
          inherit title;
          icon_png_path = icon;
          start_virtual_compositor = true;
          runner = {
            type = "docker";
            inherit
              name
              image
              mounts
              env
              ;
            devices = [ ];
            ports = [ ];
            base_create_json = hostConfig extraHostConfig;
          };
        };

      wildlifeIcon = app: "https://games-on-whales.github.io/wildlife/apps/${app}/assets/icon.png";
      emulationImage = with config.gameStreaming.images.emulation; "${imageName}:${imageTag}";
      roms = "${romRoot}:/ROMs:ro";
      emulatorApp =
        title: emulator:
        dockerApp {
          inherit title;
          name = "Wolf${title}";
          image = emulationImage;
          icon = wildlifeIcon "es-de";
          env = [
            "RUN_SWAY=1"
            inputDevices
            "EMULATOR=${emulator}"
          ];
          mounts = [ roms ];
          extraHostConfig.CapAdd = [
            "NET_RAW"
            "MKNOD"
            "NET_ADMIN"
            "SYS_ADMIN"
            "SYS_NICE"
          ];
        };

      profiles = [
        {
          id = "moonlight-profile-id";
          apps = [
            (dockerApp {
              title = "Wolf UI";
              name = "Wolf-UI";
              image = "ghcr.io/games-on-whales/wolf-ui:main";
              icon = "https://raw.githubusercontent.com/games-on-whales/wolf-ui/refs/heads/main/src/Icons/wolf_ui_icon.png";
              env = [
                "GOW_REQUIRED_DEVICES=/dev/input/event* /dev/dri/* /dev/nvidia*"
                "WOLF_SOCKET_PATH=/var/run/wolf/wolf.sock"
                "WOLF_UI_AUTOUPDATE=False"
                "LOGLEVEL=INFO"
              ];
              mounts = [ "/var/run/wolf/wolf.sock:/var/run/wolf/wolf.sock" ];
              extraHostConfig.CapAdd = [
                "NET_RAW"
                "MKNOD"
                "NET_ADMIN"
                "SYS_ADMIN"
                "SYS_NICE"
              ];
            })
          ];
        }
        {
          id = "kiri";
          name = "Kiri";
          apps = [
            (dockerApp {
              title = "Steam";
              name = "WolfSteam";
              image = "ghcr.io/games-on-whales/steam:fedora";
              icon = wildlifeIcon "steam";
              env = [
                "PROTON_LOG=1"
                "RUN_SWAY=true"
                inputDevices
              ];
              extraHostConfig = {
                CapAdd = [
                  "SYS_ADMIN"
                  "SYS_NICE"
                  "SYS_PTRACE"
                  "NET_RAW"
                  "MKNOD"
                  "NET_ADMIN"
                ];
                SecurityOpt = [
                  "seccomp=unconfined"
                  "apparmor=unconfined"
                ];
                Ulimits = [
                  {
                    Name = "nofile";
                    Hard = 10240;
                    Soft = 10240;
                  }
                ];
              };
            })
            (dockerApp {
              title = "RetroArch";
              name = "WolfRetroarch";
              image = "ghcr.io/games-on-whales/retroarch:fedora";
              icon = wildlifeIcon "retroarch";
              env = [
                "RUN_SWAY=true"
                inputDevices
              ];
              mounts = [ roms ];
              extraHostConfig.CapAdd = [
                "NET_RAW"
                "MKNOD"
                "NET_ADMIN"
                "SYS_ADMIN"
                "SYS_NICE"
              ];
            })
            (emulatorApp "ES-DE" "es-de")
            (emulatorApp "PCSX2" "pcsx2")
            (emulatorApp "RPCS3" "rpcs3")
          ];
        }
      ];

      profilesJson = pkgs.writeText "wolf-profiles.json" (builtins.toJSON profiles);

      # Wolf rewrites config.toml when clients pair or profiles change in Wolf UI, so Nix profiles
      # are 3-way merged in instead of owning the file (see wolf-merge.jq)
      mergeConfig = pkgs.writeShellApplication {
        name = "wolf-merge-config";
        runtimeInputs = [
          pkgs.jq
          pkgs.remarshal
        ];
        text = ''
          cfg=/etc/wolf/cfg/config.toml
          applied=/etc/wolf/cfg/nix-applied.json
          tmp=$(mktemp -d)
          trap 'rm -rf "$tmp"' EXIT
          mkdir -p "$(dirname "$cfg")"

          if [ -f "$cfg" ]; then
            toml2json "$cfg" > "$tmp/current.json"
          else
            # keep the default gstreamer encoders, drop the sample profiles
            toml2json ${wolfDefaultConfig} \
              | jq --arg host ${config.networking.hostName} '.hostname = $host | .profiles = []' \
              > "$tmp/current.json"
          fi
          if [ -f "$applied" ]; then cp "$applied" "$tmp/applied.json"; else echo '[]' > "$tmp/applied.json"; fi

          jq -n \
            --slurpfile F "$tmp/current.json" \
            --slurpfile B "$tmp/applied.json" \
            --slurpfile N ${profilesJson} \
            -f ${./wolf-merge.jq} \
            | json2toml > "$tmp/config.toml"

          mv "$tmp/config.toml" "$cfg"
          install -m 644 ${profilesJson} "$applied"
        '';
      };
    in
    {
      options.gameStreaming.images = lib.mkOption {
        type = lib.types.attrsOf lib.types.package;
        default = { };
        description = "Locally built images loaded into Docker for Wolf apps.";
      };

      config = {
        # ROM library shared by the streamed emulators
        systemd.tmpfiles.settings."10-games" =
          lib.genAttrs
            (
              [
                (dirOf romRoot)
                romRoot
              ]
              ++ map (s: "${romRoot}/${s}") systems
            )
            (_: {
              d = {
                inherit (config.nixflix.globals.libraryOwner) user group;
                mode = "0775";
              };
            });

        # Wolf starts its app containers through the Docker API
        virtualisation.docker.enable = true;

        virtualisation.oci-containers = {
          backend = "docker";
          containers.wolf = {
            image = "ghcr.io/games-on-whales/wolf:sha-${builtins.substring 0 7 wolfCommit}";
            environment.WOLF_STOP_CONTAINER_ON_EXIT = "TRUE";
            volumes = [
              "/etc/wolf:/etc/wolf:rw"
              "/var/run/docker.sock:/var/run/docker.sock:rw"
              "/dev:/dev:rw"
              "/run/udev:/run/udev:rw"
            ];
            extraOptions = [
              "--network=host"
              "--device=/dev/dri"
              "--device=/dev/uinput"
              "--device=/dev/uhid"
              "--device-cgroup-rule=c 13:* rmw"
            ];
          };
        };

        systemd.services.docker-wolf = {
          requires = [ "wolf-load-images.service" ];
          after = [ "wolf-load-images.service" ];
          preStart = lib.getExe mergeConfig;
        };

        # Wolf only pulls an image when Docker doesn't already have it
        systemd.services.wolf-load-images = {
          requires = [ "docker.service" ];
          after = [ "docker.service" ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
          };
          # tags are content hashes, so an image that's already present is unchanged
          script = lib.concatMapStrings (image: ''
            ${lib.getExe pkgs.docker} image inspect ${image.imageName}:${image.imageTag} > /dev/null 2>&1 \
              || ${lib.getExe pkgs.docker} load -i ${image}
          '') (lib.attrValues config.gameStreaming.images);
        };

        # uinput/uhid access, and keeps Wolf's virtual pads off the TV session's seat
        services.udev.extraRules = builtins.readFile ./wolf-udev.rules;

        # Wolf's PIN page for pairing Moonlight clients: /pin/#<PIN>
        services.nginx.virtualHosts."games.${config.system.ddns.domain}" = {
          forceSSL = true;
          useACMEHost = config.system.ddns.domain;
          locations."/" = {
            proxyPass = "http://127.0.0.1:47989";
            recommendedProxySettings = true;
          };
        };
      };
    };
}
