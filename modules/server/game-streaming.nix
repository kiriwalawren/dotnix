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
      # ES-DE system names; it only scans <ROMDirectory>/<system>
      systems = [
        "psx"
        "ps2"
        "ps3"
        "psp"
        "gc"
        "n64"
        "nds"
        "gba"
        "gb"
        "snes"
        "nes"
        "genesis"
        "mastersystem"
        "gamegear"
        "arcade"
        "virtualboy"
        "atari2600"
        "atari7800"
        "atarilynx"
        "wonderswan"
        "ngp"
        "pcengine"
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

      # shared by every profile; PCSX2 and RetroArch read ~/bioses and write .nvm/.mec there
      biosRoot = "${dirOf romRoot}/bioses";

      # launches RetroArch, PCSX2 and RPCS3 itself
      esde = dockerApp {
        title = "ES-DE";
        name = "WolfES-DE";
        image = with config.gameStreaming.images.emulation; "${imageName}:${imageTag}";
        icon = wildlifeIcon "es-de";
        env = [
          "RUN_SWAY=1"
          inputDevices
        ];
        mounts = [
          "${romRoot}:/ROMs:ro"
          "${biosRoot}:/home/retro/bioses:rw"
        ];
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
                "WOLF_SOCKET_PATH=${wolfSocket}"
                "WOLF_UI_AUTOUPDATE=False"
                "LOGLEVEL=INFO"
              ];
              mounts = [ "${wolfSocket}:${wolfSocket}" ];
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
                # Steam's SteamOS-style session; Sway's config (and its bar) is reset from the image each start
                "RUN_GAMESCOPE=1"
                inputDevices
              ];
              # the host's library; the fedora image keeps Steam in ~/.local/share/Steam
              mounts = [ "/home/${config.user.name}/.local/share/Steam/steamapps:${steamDir}/steamapps:rw" ];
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
            esde
          ];
        }
      ];

      wolfSocket = "/var/run/wolf/wolf.sock";

      steamDir = "/home/retro/.local/share/Steam";
      # Wolf bind-mounts profile-data/<profile>/<runner name> as the app's /home/retro
      steamHostHome = "/etc/wolf/profile-data/kiri/WolfSteam";

      # pairs a waiting Moonlight client through Wolf's API instead of the /pin/#<secret> page
      wolfPair = pkgs.writeShellApplication {
        name = "wolf-pair";
        runtimeInputs = [
          pkgs.curl
          pkgs.jq
        ];
        text = ''
          if [ $# -lt 1 ]; then
            echo "usage: wolf-pair <PIN> [client IP]" >&2
            exit 1
          fi
          # Wolf creates the socket root-owned 0755, and connecting needs write permission
          if [ ! -w ${wolfSocket} ]; then
            exec sudo "$0" "$@"
          fi
          pin=$1
          ip=''${2:-}
          api() { curl -s --unix-socket ${wolfSocket} "http://localhost/api/v1/$1" "''${@:2}"; }

          pending=$(api pair/pending | jq -c '.requests')
          if [ -n "$ip" ]; then
            pending=$(jq -c --arg ip "$ip" 'map(select(.client_ip == $ip))' <<< "$pending")
          fi

          case $(jq length <<< "$pending") in
            0)
              echo "No pending pair request''${ip:+ from $ip}; start pairing in Moonlight first" >&2
              exit 1
              ;;
            1) ;;
            *)
              echo "Several clients are waiting; pass the IP of the one to pair:" >&2
              jq -r '.[].client_ip' <<< "$pending" >&2
              exit 1
              ;;
          esac

          jq -c --arg pin "$pin" '.[0] | {pair_secret, pin: $pin}' <<< "$pending" \
            | api pair/client -X POST -d @- \
            | jq -e '.success' > /dev/null \
            && echo "Paired $(jq -r '.[0].client_ip' <<< "$pending")"
        '';
      };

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

        # Docker creates the steamapps mount point's parents as root, and Steam's startup (run as the
        # container user) dies creating ~/.local/share/Steam/ubuntu12_32 under them
        systemd.tmpfiles.settings."10-wolf-steam" =
          lib.genAttrs
            (map (d: "${steamHostHome}/${d}") [
              ".local"
              ".local/share"
              ".local/share/Steam"
            ])
            (_: {
              d = {
                user = "1000";
                group = "1000";
                mode = "0755";
              };
            });

        # owned by the container user so emulators can write .nvm/.mec next to the BIOS
        systemd.tmpfiles.settings."10-wolf-bioses".${biosRoot}.d = {
          user = "1000";
          group = "1000";
          mode = "0755";
        };

        # pairings (cfg) and every profile's app homes: saves, memory cards, Steam login
        system.backup.paths = [
          "/etc/wolf"
          biosRoot
        ];
        # binary Wolf copies in on every start
        system.backup.exclude = [ "/etc/wolf/fake-udev" ];

        # Wolf starts its app containers through the Docker API
        virtualisation.docker.enable = true;

        environment.systemPackages = [ wolfPair ];

        virtualisation.oci-containers = {
          backend = "docker";
          containers.wolf = {
            image = "ghcr.io/games-on-whales/wolf:sha-${builtins.substring 0 7 wolfCommit}";
            environment = {
              WOLF_STOP_CONTAINER_ON_EXIT = "TRUE";
              # puts the API socket on the host for wolf-pair and Wolf UI
              WOLF_SOCKET_PATH = wolfSocket;
            };
            volumes = [
              "/etc/wolf:/etc/wolf:rw"
              "${dirOf wolfSocket}:${dirOf wolfSocket}:rw"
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
            # earlier builds keep their tags, so docker-prune never treats them as dangling; an image
            # still used by a running session can't be removed and is left for the next run
            ${lib.getExe pkgs.docker} images --filter reference=${image.imageName} --format '{{.Repository}}:{{.Tag}}' \
              | grep -vxF ${image.imageName}:${image.imageTag} \
              | xargs -r ${lib.getExe pkgs.docker} rmi || true
          '') (lib.attrValues config.gameStreaming.images);
        };

        # drops images left untagged when Wolf UI pulls a newer Steam/Wolf UI; no --all, which would
        # also remove every image without a container, including wolf-emulation between sessions
        virtualisation.docker.autoPrune.enable = true;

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
