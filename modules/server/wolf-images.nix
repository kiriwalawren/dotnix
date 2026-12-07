{
  nixpkgs.config.allowUnfreePackages = [
    "rpcs3"
    # ES-DE's default cores for snes and genesis/mastersystem/gamegear
    "libretro-snes9x"
    "libretro-genesis-plus-gx"
  ];

  flake.modules.nixos.game-streaming =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      esdeBase = pkgs.dockerTools.pullImage {
        imageName = "ghcr.io/games-on-whales/es-de";
        imageDigest = "sha256:9dec113cfd83e4ac71f477dab4387c8b2e0c6b7eaf123a275a458392454e7c7a";
        hash = "sha256-ncmPdYOWLMiLcYCvL10vSYZoLhlkq8skShYnNt8YT70=";
        finalImageName = "ghcr.io/games-on-whales/es-de";
        finalImageTag = "edge";
      };

      # same env NixOS links to /run/opengl-driver; Nix-built emulators look for drivers there
      graphicsDrivers = pkgs.buildEnv {
        name = "graphics-drivers";
        paths = [ config.hardware.graphics.package ] ++ config.hardware.graphics.extraPackages;
      };

      # retroarch-free plus the unfree cores ES-DE picks by default
      retroarch = pkgs.retroarch.withCores (
        cores:
        lib.filter (
          c: (c ? libretroCore) && (lib.meta.availableOn pkgs.stdenv.hostPlatform c) && !c.meta.unfree
        ) (lib.attrValues cores)
        ++ [
          cores.snes9x
          cores.genesis-plus-gx
        ]
      );

      # ES-DE launches a system's first command; its ps2 default (PCEE2) isn't packaged. Entries here
      # replace the bundled system of the same name
      ps2System = ''
        <system>
            <name>ps2</name>
            <fullname>Sony PlayStation 2</fullname>
            <path>%ROMPATH%/ps2</path>
            <extension>.bin .BIN .chd .CHD .ciso .CISO .cso .CSO .desktop .dump .DUMP .elf .ELF .gz .GZ .m3u .M3U .mdf .MDF .img .IMG .iso .ISO .isz .ISZ .ngr .NRG .zso .ZSO</extension>
            <command label="PCSX2 (Standalone)">%EMULATOR_PCSX2% -batch %ROM%</command>
            <command label="LRPS2">%EMULATOR_RETROARCH% -L %CORE_RETROARCH%/pcsx2_libretro.so %ROM%</command>
            <command label="Shortcut or script">%ENABLESHORTCUTS% %EMULATOR_OS-SHELL% %ROM%</command>
            <platform>ps2</platform>
            <theme>ps2</theme>
        </system>
      '';

      # ES-DE Admin's Custom Scripts: the emulators the games use, standalone, and a terminal. GoW's
      # own Custom Scripts (/Applications/launchers) start separate PCSX2 and RPCS3 AppImages
      adminScripts = pkgs.linkFarm "es-de-admin-scripts" [
        {
          name = "RetroArch.sh";
          path = pkgs.writeShellScript "retroarch" "exec retroarch";
        }
        {
          name = "PCSX2.sh";
          path = pkgs.writeShellScript "pcsx2" "exec pcsx2-qt";
        }
        {
          name = "RPCS3.sh";
          path = pkgs.writeShellScript "rpcs3" "exec rpcs3";
        }
        {
          name = "Terminal.sh";
          path = pkgs.writeShellScript "terminal" "exec kitty";
        }
      ];

      esdeSystems = pkgs.writeText "es_systems.xml" ''
        <?xml version="1.0"?>
        <systemList>
        ${ps2System}
        </systemList>
      '';

      esdeAdminSystems = pkgs.writeText "es_systems.xml" ''
        <?xml version="1.0"?>
        <systemList>
        ${ps2System}
            <system>
                <name>Custom Scripts</name>
                <fullname>Custom Scripts</fullname>
                <!-- after every game system, which sort by full name -->
                <systemsortname>zzz</systemsortname>
                <path>/cfg/admin-scripts</path>
                <extension>.sh</extension>
                <command label="Various">%ENABLESHORTCUTS% %EMULATOR_OS-SHELL% %ROM%</command>
                <platform>pc</platform>
                <theme>Custom Scripts</theme>
            </system>
        </systemList>
      '';

      # sourced as root by /entrypoint.sh after setup-de.sh, whose `cp -u` never replaces an existing
      # copy with a Nix-store file (mtime 1970)
      esdeDefaults = pkgs.writeText "zz-esde-defaults.sh" ''
        # ES-DE Admin (ESDE_ADMIN=1) also gets Custom Scripts
        install -D -m 644 -o "$UNAME" -g "$UNAME" \
          "$([ -n "''${ESDE_ADMIN:-}" ] && echo ${esdeAdminSystems} || echo ${esdeSystems})" \
          "$HOME/ES-DE/custom_systems/es_systems.xml"
        # no top bar; launch-comp.sh copies this over ~/.config/sway/config on every start
        sed -i '/^bar swaybar_command waybar$/d' /cfg/sway/config

        # es_settings.xml is one `<type name="…" value="…" />` per line; setup-de.sh has created it
        es_settings="$HOME/ES-DE/settings/es_settings.xml"
        es_get() { sed -n "s|^<$1 name=\"$2\" value=\"\(.*\)\" />$|\1|p" "$es_settings"; }
        es_set() {
          if grep -q "^<$1 name=\"$2\" " "$es_settings"; then
            sed -i "s|^<$1 name=\"$2\" .*|<$1 name=\"$2\" value=\"$3\" />|" "$es_settings"
          else
            echo "<$1 name=\"$2\" value=\"$3\" />" >>"$es_settings"
          fi
        }

        # GoW turns this on; with it ES-DE keeps reading the controller during a game, and the button
        # that quits RetroArch starts the selected game again. ES-DE's guide recommends it off
        es_set bool RunInBackground false

        # themes come from ES-DE Admin's theme downloader, shared by every ES-DE
        es_set string UserThemeDirectory /es-de-themes

        # defaults a player can change, as `type name value` lines on stdin: applied while the setting
        # still has the value last applied (recorded in $1), or has none recorded, or matches the
        # default again
        es_defaults() {
          local record=$1 record_new type name value current applied
          record_new=$(mktemp)
          while read -r type name value; do
            current=$(es_get "$type" "$name")
            applied=$(sed -n "s|^$name=||p" "$record" 2>/dev/null || true)
            if ! grep -q "^$name=" "$record" 2>/dev/null || [ "$current" = "$applied" ] ||
              [ "$current" = "$value" ]; then
              es_set "$type" "$name" "$value"
              echo "$name=$value" >>"$record_new"
            else
              echo "$name=$applied" >>"$record_new"
            fi
          done
          mv "$record_new" "$record"
          chown "$UNAME:$UNAME" "$record"
        }

        es_defaults "$HOME/ES-DE/settings/nix-defaults" <<'EOF'
        string CollectionSystemsAuto all
        string StartupSystem all
        string StartupView system
        EOF

        # players follow ES-DE Admin's theme until they pick their own
        admin_settings=/es-de-admin-settings/es_settings.xml
        if [ -z "''${ESDE_ADMIN:-}" ] && [ -f "$admin_settings" ]; then
          for name in Theme ThemeVariant ThemeColorScheme ThemeAspectRatio ThemeFontSize ThemeLanguage \
            ThemeTransitions; do
            value=$(sed -n "s|^<string name=\"$name\" value=\"\(.*\)\" />$|\1|p" "$admin_settings")
            if [ -n "$value" ]; then echo "string $name $value"; fi
          done | es_defaults "$HOME/ES-DE/settings/admin-theme"
        fi
        # sed -i leaves a root-owned file; ES-DE saves its settings as the container user
        chown "$UNAME:$UNAME" "$es_settings"
      '';

      # sourced as root by /entrypoint.sh after the image's own setup; ES-DE Admin is the one place
      # emulator settings change, and every player's ES-DE gets a copy on each start.
      # Saves, save states and memory cards are elsewhere and stay per app
      emulatorSettingsSync = pkgs.writeText "zz-emulator-settings.sh" ''
        if [ -d /emulator-settings ]; then
          for setting in retroarch/retroarch.cfg retroarch/config PCSX2/inis/PCSX2.ini \
            PCSX2/gamesettings PCSX2/inputprofiles rpcs3/config.yml rpcs3/input_configs \
            rpcs3/custom_configs; do
            [ -e "/emulator-settings/$setting" ] || continue
            dest="$HOME/.config/$setting"
            mkdir -p "$(dirname "$dest")"
            # replaced whole, so settings deleted at the source go here too
            rm -rf "$dest"
            cp -r "/emulator-settings/$setting" "$dest"
            # mkdir ran as root; GoW's startup and the emulators write here as the container user
            chown "$UNAME:$UNAME" "$HOME/.config"
            chown -R "$UNAME:$UNAME" "$HOME/.config/''${setting%%/*}"
          done
        fi
      '';

      # GoW's es-de image plus the Nix emulators and startup scripts
      emulationImage =
        {
          name,
          fromImage,
          defaults,
        }:
        pkgs.dockerTools.buildLayeredImage {
          # no tag: it defaults to the content hash, which wolf-load-images relies on
          inherit name fromImage;
          # only Env is inherited from fromImage
          config = {
            Entrypoint = [ "/entrypoint.sh" ];
            WorkingDir = "/home/retro";
          };
          # symlinks, not `contents`: contents would replace the base image's /bin -> usr/bin link
          extraCommands = ''
            mkdir -p usr/local/bin usr/games run/current-system/sw/lib/retroarch etc/cont-init.d
            # shadows the base image's PPA RetroArch, which /usr/games puts first on PATH and which
            # has no cores or joypad profiles; the Nix wrapper points RetroArch at both
            ln -s ${retroarch}/bin/retroarch usr/games/retroarch
            # one of ES-DE's RetroArch core search paths
            ln -s ${retroarch}/lib/retroarch/cores run/current-system/sw/lib/retroarch/cores
            ln -s ${pkgs.pcsx2}/bin/pcsx2-qt usr/local/bin/pcsx2-qt
            ln -s ${pkgs.rpcs3}/bin/rpcs3 usr/local/bin/rpcs3
            ln -s ${graphicsDrivers} run/opengl-driver
            ln -s ${defaults} etc/cont-init.d/${defaults.name}
            ln -s ${emulatorSettingsSync} etc/cont-init.d/${emulatorSettingsSync.name}
            mkdir -p cfg
            ln -s ${adminScripts} cfg/admin-scripts
          '';
        };

    in
    {
      gameStreaming.images = {
        emulation = emulationImage {
          name = "wolf-emulation";
          fromImage = esdeBase;
          defaults = esdeDefaults;
        };
      };
    };
}
