{
  nixpkgs.config.allowUnfreePackages = [ "rpcs3" ];

  flake.modules.nixos.game-streaming =
    { config, pkgs, ... }:
    let
      base = pkgs.dockerTools.pullImage {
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

      # replaces ES-DE's startup-app.sh; Wolf apps pick the emulator with EMULATOR
      startup = pkgs.writeScript "startup-app.sh" ''
        #!/bin/bash
        set -e
        source /opt/gow/bash-lib/utils.sh
        source /opt/gow/launch-comp.sh

        case "''${EMULATOR:-es-de}" in
          pcsx2) launcher pcsx2-qt ;;
          rpcs3) launcher rpcs3 ;;
          *) launcher "/Applications/esde.AppImage --appimage-extract-and-run --no-update-check" ;;
        esac
      '';
    in
    {
      gameStreaming.images.emulation = pkgs.dockerTools.buildLayeredImage {
        # no tag: it defaults to the content hash, which wolf-load-images relies on
        name = "wolf-emulation";
        fromImage = base;
        # only Env is inherited from fromImage
        config = {
          Entrypoint = [ "/entrypoint.sh" ];
          WorkingDir = "/home/retro";
        };
        # symlinks, not `contents`: contents would replace the base image's /bin -> usr/bin link
        extraCommands = ''
          mkdir -p opt/gow usr/local/bin run
          install -m 755 ${startup} opt/gow/startup-app.sh
          ln -s ${pkgs.retroarch-free}/bin/retroarch usr/local/bin/retroarch
          ln -s ${pkgs.pcsx2}/bin/pcsx2-qt usr/local/bin/pcsx2-qt
          ln -s ${pkgs.rpcs3}/bin/rpcs3 usr/local/bin/rpcs3
          ln -s ${graphicsDrivers} run/opengl-driver
        '';
      };
    };
}
