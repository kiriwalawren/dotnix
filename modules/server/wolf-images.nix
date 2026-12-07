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

      # sourced as root by /entrypoint.sh, before GoW's startup-app.sh copies /cfg into the profile
      pegasusDefaults = pkgs.writeText "zz-pegasus-defaults.sh" ''
        # no top bar; launch-comp.sh copies this over ~/.config/sway/config on every start
        sed -i '/^bar swaybar_command waybar$/d' /cfg/sway/config
        # GoW's PCSX2.ini wants /bioses/pcsx2/bios/scph39001.bin; auto-detect from the shared folder
        sed -i -e 's|^Bios = .*|Bios = /bioses|' -e 's|^BIOS = .*|BIOS = |' /cfg/PCSX2/PCSX2.ini
        # RetroArch reads BIOS files from system_directory, which GoW's retroarch.cfg leaves unset
        grep -q '^system_directory' /cfg/retroarch/retroarch.cfg ||
          echo 'system_directory = "/bioses"' >>/cfg/retroarch/retroarch.cfg
        # es-de-scrape's <system>.metadata.pegasus.txt files; Pegasus reads those in its game folders
        grep -qx /pegasus-metadata /cfg/app/game_dirs.txt ||
          echo /pegasus-metadata >>/cfg/app/game_dirs.txt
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
