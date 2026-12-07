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

      # same base-emu image as es-de underneath (GoW's auto-build.yml, job "emus")
      pegasusBase = pkgs.dockerTools.pullImage {
        imageName = "ghcr.io/games-on-whales/pegasus";
        imageDigest = "sha256:e02e81b769beb5309f7a902ece982d45efd8d8ce3ec23ea1c4501ccfc87443ff";
        hash = "sha256-RZcnCOESXC934UfuoSTVX2k/Gqp0xkMrRkxrqP2u/aw=";
        finalImageName = "ghcr.io/games-on-whales/pegasus";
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
      # replace the bundled system of the same name. Custom Scripts is GoW's own /cfg/es/es_systems.xml.
      esdeSystems = pkgs.writeText "es_systems.xml" ''
        <?xml version="1.0"?>
        <systemList>
            <system>
                <name>Custom Scripts</name>
                <fullname>Custom Scripts</fullname>
                <path>/Applications/launchers</path>
                <extension>.desktop .sh</extension>
                <command label="Various">%ENABLESHORTCUTS% %EMULATOR_OS-SHELL% %ROM%</command>
                <platform>pc, pcwindows</platform>
                <theme>Custom Scripts</theme>
            </system>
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
        </systemList>
      '';

      # sourced as root by /entrypoint.sh after setup-de.sh, whose `cp -u` never replaces an existing
      # copy with a Nix-store file (mtime 1970)
      esdeDefaults = pkgs.writeText "zz-esde-defaults.sh" ''
        install -D -m 644 -o "$UNAME" -g "$UNAME" ${esdeSystems} "$HOME/ES-DE/custom_systems/es_systems.xml"
        # no top bar; launch-comp.sh copies this over ~/.config/sway/config on every start
        sed -i '/^bar swaybar_command waybar$/d' /cfg/sway/config
      '';

      # Pegasus's bundled SDL mapping turns Wolf's DualSense face buttons a quarter counterclockwise.
      # Written by Pegasus's own layout editor, with the face buttons put in the evdev order Wolf's pad
      # reports (Cross, Circle, Triangle, Square)
      pegasusPad = pkgs.writeText "sdl_controllers.txt" ''
        0500a8394c050000e60c000011810000,PS5 Controller,a:b0,b:b1,back:b8,dpdown:h0.4,dpleft:h0.8,dpright:h0.2,dpup:h0.1,guide:b12,leftshoulder:b4,leftstick:b10,lefttrigger:a3,leftx:a0,lefty:a1,rightshoulder:b5,rightstick:b11,righttrigger:a4,rightx:a2,righty:a5,start:b9,touchpad:b13,x:b3,y:b2,platform:Linux,
      '';

      # sourced as root by /entrypoint.sh, before GoW's startup-app.sh copies /cfg into the profile
      pegasusDefaults = pkgs.writeText "zz-pegasus-defaults.sh" ''
        # takes precedence over the bundled mapping; replaced on every start, so the layout comes from
        # here, not from a remap in Pegasus. Directories made as the container user: root-owned ones
        # break GoW's startup
        pegasus_home_cfg="$HOME/.config/pegasus-frontend"
        install -d -o "$UNAME" -g "$UNAME" "$HOME/.config" "$pegasus_home_cfg"
        install -m 644 -o "$UNAME" -g "$UNAME" ${pegasusPad} "$pegasus_home_cfg/sdl_controllers.txt"
        # game folders: es-de-scrape's <system>.metadata.pegasus.txt files unless the app sets
        # PEGASUS_GAME_DIRS (':'-separated); not GoW's /cfg/app ("Applications") or its /ROMs list.
        # Written before startup-app.sh's `cp -u`, which then leaves the newer copy alone
        tr ':' '\n' <<<"''${PEGASUS_GAME_DIRS:-/pegasus-metadata}" >"$pegasus_home_cfg/game_dirs.txt"
        chown "$UNAME:$UNAME" "$pegasus_home_cfg/game_dirs.txt"
        # no top bar; launch-comp.sh copies this over ~/.config/sway/config on every start
        sed -i '/^bar swaybar_command waybar$/d' /cfg/sway/config
        # Pegasus goes fullscreen and covers everything it launches; GoW does the same for ES-DE
        grep -qF 'class="pegasus-frontend"' /cfg/sway/config ||
          echo 'for_window [class="pegasus-frontend"] fullscreen disabled' >>/cfg/sway/config
        # startup-app.sh copies the files below with `cp -u`; they keep their dates, or every start
        # would replace the profile's copy and the settings saved in it
        pegasus_cfgs=(/cfg/PCSX2/PCSX2.ini /cfg/retroarch/retroarch.cfg)
        for f in "''${pegasus_cfgs[@]}"; do touch -r "$f" "/tmp/$(basename "$f").date"; done
        # GoW's PCSX2.ini wants /bioses/pcsx2/bios/scph39001.bin; auto-detect from the shared folder,
        # at ~/bioses (relative to ~/.config/PCSX2) like ES-DE, so copied settings work in both
        # and the PS button opens its pause menu too (as in GoW's ES-DE PCSX2.ini), next to Escape;
        # repeated keys are a list of bindings
        sed -i -e 's|^Bios = .*|Bios = ../../bioses|' -e 's|^BIOS = .*|BIOS = |' \
          -e 's|^OpenPauseMenu = .*|OpenPauseMenu = Keyboard/Escape\nOpenPauseMenu = SDL-0/Guide|' \
          /cfg/PCSX2/PCSX2.ini
        # RetroArch reads BIOS files from system_directory, which GoW's retroarch.cfg leaves unset;
        # ~/bioses, as in ES-DE
        grep -q '^system_directory' /cfg/retroarch/retroarch.cfg ||
          echo 'system_directory = "~/bioses"' >>/cfg/retroarch/retroarch.cfg
        # Start+Select opens RetroArch's menu in a game, as in GoW's ES-DE retroarch.cfg
        grep -q '^input_menu_toggle_gamepad_combo' /cfg/retroarch/retroarch.cfg ||
          echo 'input_menu_toggle_gamepad_combo = "4"' >>/cfg/retroarch/retroarch.cfg
        for f in "''${pegasus_cfgs[@]}"; do touch -r "/tmp/$(basename "$f").date" "$f"; done
      '';

      # the Emulator Settings app's Pegasus menu: the emulators the frontends launch, standalone. GoW's
      # own launchers for PCSX2 and RPCS3 start separate AppImages
      emulatorSettingsMenu = pkgs.writeTextDir "metadata.pegasus.txt" ''
        collection: Emulator Settings
        launch: {file.path}

        game: RetroArch
        file: ${pkgs.writeShellScript "retroarch" "exec retroarch"}

        game: PCSX2
        file: ${pkgs.writeShellScript "pcsx2" "exec pcsx2-qt"}

        game: RPCS3
        file: ${pkgs.writeShellScript "rpcs3" "exec rpcs3"}

        game: Terminal
        file: /usr/bin/kitty
      '';

      # sourced as root by /entrypoint.sh after the image's own setup; Kiri's Emulator Settings app is
      # the one place emulator settings change, and every ES-DE and Pegasus gets a copy on each start.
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

      # GoW's es-de and pegasus images plus the Nix emulators and a startup script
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
            ln -s ${emulatorSettingsMenu} cfg/emulator-settings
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
        pegasus = emulationImage {
          name = "wolf-pegasus";
          fromImage = pegasusBase;
          defaults = pegasusDefaults;
        };
      };
    };
}
