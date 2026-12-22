let
  subdomain = "streamgames";
in
{
  dns.records.${subdomain}.host = "homelab";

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

      # posters etc. from es-de-scrape; GoW's es_settings.xml already sets MediaDirectory to /media
      esdeMedia = "${dirOf romRoot}/es-de-media";

      # every ES-DE home (players' and the admin's); each keeps its own game lists
      esdeHomes = lib.concatMap (
        p:
        map (a: appHome p.id a.runner.name) (
          lib.filter (
            a:
            lib.elem a.runner.name [
              "WolfES-DE"
              "WolfES-DE-Admin"
            ]
          ) p.apps
        )
      ) profiles;

      esdeScrape = pkgs.writeShellApplication {
        name = "es-de-scrape";
        runtimeInputs = [
          pkgs.skyscraper
          pkgs.findutils
          pkgs.coreutils
          pkgs.yq
        ];
        text = ''
          # <ES-DE system> <Skyscraper platform>
          scrape() {
            local roms=${romRoot}/$1 media=${esdeMedia}/$1
            # nothing to scrape, and it saves requests
            [ -n "$(find "$roms" -mindepth 1 -print -quit)" ] || return 0
            echo "== $1"
            # TheGamesDB (1000 requests/IP/month without a key) only gets what ScreenScraper missed
            Skyscraper -p "$2" -i "$roms" -s screenscraper --flags onlymissing,unattend &&
              Skyscraper -p "$2" -i "$roms" -s thegamesdb --flags onlymissing,unattend &&
              Skyscraper -p "$2" -i "$roms" -f esde -o "$media" -g "$STATE_DIRECTORY/gamelists/$1" --flags unattend ||
              return 1

            # descriptions etc. only come from game lists, which are per profile; Skyscraper keeps what
            # ES-DE stores there (favourites, play counts, emulator choice). Relative paths, because ES-DE
            # sees the ROMs at /ROMs
            local profile_gamelists=(${lib.escapeShellArgs (map (home: "${home}/ES-DE/gamelists") esdeHomes)})
            for gamelists in "''${profile_gamelists[@]}"; do
              # a profile that hasn't started ES-DE yet gets picked up on the run after it does
              [ -d "$gamelists" ] || continue
              local gamelist="$gamelists/$1/gamelist.xml"
              Skyscraper -p "$2" -i "$roms" -f esde -o "$media" -g "$gamelists/$1" \
                --flags relative,unattend,skipexistingcovers,skipexistingscreenshots,skipexistingmarquees &&
                xq -x -f ${./es-de-folder-games.jq} "$gamelist" >"$gamelist.tmp" &&
                mv "$gamelist.tmp" "$gamelist" ||
                return 1
            done

            # directories interpreted as files (a folder named like the file inside it, e.g.
            # Game.m3u/Game.m3u): ES-DE expects media named after the folder (covers/Game.m3u.png),
            # Skyscraper nests it (covers/Game.m3u/Game.png)
            find "$media" -mindepth 2 -maxdepth 2 -type d -print0 |
              while IFS= read -r -d "" dir; do
                name=$(basename "$dir")
                [ -e "$roms/$name/$name" ] || continue
                for f in "$dir/''${name%.*}".*; do
                  if [ -e "$f" ]; then ln -sfn "$name/$(basename "$f")" "$dir.''${f##*.}"; fi
                done
              done
          }

          # the watch fires as soon as a copy starts; wait until nothing in the library has changed
          # for 2 minutes, so a half-copied file isn't scraped (and cached) by the wrong checksum
          while [ -n "$(find ${romRoot} -cmin -2 -print -quit)" ]; do
            sleep 30
          done

          failed=()
          ${lib.concatMapStrings (s: ''
            scrape ${s} ${if s == "genesis" then "megadrive" else s} ||
              failed+=(${s})
          '') systems}
          if [ ''${#failed[@]} -gt 0 ]; then
            echo "failed: ''${failed[*]}" >&2
            exit 1
          fi
        '';
      };

      # Wolf bind-mounts profile-data/<profile>/<runner name> as the app's /home/retro
      appHome = profile: app: "/etc/wolf/profile-data/${profile}/${app}";

      # Kiri's ES-DE Admin: its emulator settings are copied into every player's ES-DE
      # (zz-emulator-settings.sh) and its theme is their default (zz-esde-defaults.sh)
      esdeAdminHome = appHome "kiri" "WolfES-DE-Admin";

      # themes from ES-DE Admin's theme downloader, for every ES-DE (UserThemeDirectory)
      esdeThemes = "${dirOf romRoot}/es-de-themes";

      # launches RetroArch, PCSX2 and RPCS3 itself
      esdeApp =
        {
          title,
          name,
          env ? [ ],
          mounts,
        }:
        dockerApp {
          inherit title name;
          image = with config.gameStreaming.images.emulation; "${imageName}:${imageTag}";
          icon = wildlifeIcon "es-de";
          env = [
            "RUN_SWAY=1"
            inputDevices
          ]
          ++ env;
          # not under ~/ES-DE: setup-de.sh chowns that recursively, which fails on a read-only mount
          mounts = [
            "${romRoot}:/ROMs:ro"
            "${biosRoot}:/home/retro/bioses:rw"
            "${esdeMedia}:/media:ro"
          ]
          ++ mounts;
          extraHostConfig.CapAdd = [
            "NET_RAW"
            "MKNOD"
            "NET_ADMIN"
            "SYS_ADMIN"
            "SYS_NICE"
          ];
        };

      esdeFor =
        _id:
        esdeApp {
          title = "ES-DE";
          name = "WolfES-DE";
          mounts = [
            "${esdeThemes}:/es-de-themes:ro"
            "${esdeAdminHome}/.config:/emulator-settings:ro"
            "${esdeAdminHome}/ES-DE/settings:/es-de-admin-settings:ro"
          ];
        };

      # the player ES-DE plus Custom Scripts (standalone emulators, a terminal) and the theme
      # downloader's write access; the source of everyone's emulator settings and default theme
      esdeAdminFor =
        _id:
        esdeApp {
          title = "ES-DE Admin";
          name = "WolfES-DE-Admin";
          env = [ "ESDE_ADMIN=1" ];
          mounts = [ "${esdeThemes}:/es-de-themes:rw" ];
        };

      steamDir = "/home/retro/.local/share/Steam";

      steam = dockerApp {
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
        # the host's library; the fedora image keeps Steam in ~/.local/share/Steam. Shared by every
        # profile, so don't run two Steam sessions at once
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
      };

      # one Wolf profile per person
      players = [
        # the admin; PIN-locked (wolf/kiri-pin, applied in mergeConfig)
        {
          id = "kiri";
          name = "Kiri";
          admin = true;
        }
        {
          id = "moofe";
          name = "Moofe";
        }
      ];

      player = p: {
        inherit (p) id name;
        apps = [
          steam
          (esdeFor p.id)
        ]
        ++ lib.optional (p.admin or false) (esdeAdminFor p.id);
      };

      # ids of the profiles that have the app with this runner name
      profilesWith =
        name: map (p: p.id) (lib.filter (p: lib.any (a: a.runner.name == name) p.apps) profiles);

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
      ]
      ++ map player players;

      wolfSocket = "/var/run/wolf/wolf.sock";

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
            | jq --rawfile pin ${config.sops.secrets."wolf/kiri-pin".path} \
              '.profiles |= map(if .id == "kiri" then .pin = ($pin | gsub("\\s"; "") | split("") | map(tonumber)) else . end)' \
            | jq --arg uuid "$(cat /proc/sys/kernel/random/uuid)" \
              'if (.uuid // "") == "" then .uuid = $uuid else . end' \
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
            (lib.concatMap (
              id:
              map (d: "${appHome id "WolfSteam"}/${d}") [
                ".local"
                ".local/share"
                ".local/share/Steam"
              ]
            ) (profilesWith "WolfSteam"))
            (_: {
              d = {
                user = "1000";
                group = "1000";
                mode = "0755";
              };
            });

        # ES-DE Admin's folders mounted into players' ES-DE; made here as the container user, or
        # Docker creates them as root and ES-DE Admin can't write there
        # every ES-DE's game-list folder, so es-de-scrape fills a new profile's game info before its
        # first start; as the container user, which ES-DE runs as
        systemd.tmpfiles.settings."10-wolf-esde-gamelists" =
          lib.genAttrs
            (lib.concatMap (home: [
              home
              "${home}/ES-DE"
              "${home}/ES-DE/gamelists"
            ]) esdeHomes)
            (_: {
              d = {
                user = "1000";
                group = "1000";
                mode = "0755";
              };
            });

        systemd.tmpfiles.settings."10-wolf-esde-admin" =
          lib.genAttrs
            [
              esdeAdminHome
              "${esdeAdminHome}/.config"
              "${esdeAdminHome}/ES-DE"
              "${esdeAdminHome}/ES-DE/settings"
              esdeThemes
            ]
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
        system.backup = {
          paths = [
            "/etc/wolf"
            biosRoot
          ];

          exclude = [
            # binary Wolf copies in on every start
            "/etc/wolf/fake-udev"
            # Skyscraper's cache; re-scrapable
            "/var/lib/es-de-scrape"
          ];
        };

        # Z: earlier runs wrote it as a separate es-de-scraper user
        systemd.tmpfiles.settings."10-es-de-media".${esdeMedia} = {
          d = {
            user = "1000";
            group = "1000";
            mode = "0755";
          };
          Z = {
            user = "1000";
            group = "1000";
          };
        };

        # shared by every profile's ES-DE, so new games get posters without scraping in each one
        systemd.services.es-de-scrape = {
          description = "Scrape ES-DE game media with Skyscraper";
          wants = [ "network-online.target" ];
          after = [ "network-online.target" ];
          # Skyscraper keeps its cache and config in ~/.skyscraper
          environment.HOME = "/var/lib/es-de-scrape";
          serviceConfig = {
            Type = "oneshot";
            # the container user (uid 1000), which owns every profile's ES-DE game lists
            User = config.user.name;
            SupplementaryGroups = [ config.nixflix.globals.libraryOwner.group ];
            StateDirectory = "es-de-scrape";
            ExecStart = lib.getExe esdeScrape;
          };
        };

        # scrape when a game is added or removed; inotify isn't recursive, so this sees entries
        # directly in a system folder (a game file or a folder game), not changes inside them
        systemd.paths.es-de-scrape = {
          wantedBy = [ "multi-user.target" ];
          pathConfig.PathChanged = map (s: "${romRoot}/${s}") systems;
        };

        # catches what the watch misses: changes inside folder games, or while a scrape is running
        systemd.timers.es-de-scrape = {
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnCalendar = "daily";
            Persistent = true;
            RandomizedDelaySec = "1h";
          };
        };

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

        # the Kiri profile's PIN digits, e.g. "1234"; kept out of the public repo and cache
        sops.secrets."wolf/kiri-pin".restartUnits = [ "docker-wolf.service" ];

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
        services.nginx.virtualHosts."${subdomain}.${config.system.ddns.domain}" = {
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
