{ inputs, self, ... }: {
  # Swaps between tailscale and ziti and reports the active one
  perSystem = { pkgs, self', ... }: {
    packages.vpn-toggle = pkgs.writeShellApplication {
      name = "vpn-toggle";
      runtimeInputs = [
        pkgs.systemd
        self'.packages.notify-replace
      ];
      text = ''
        # notify-replace is a no-op outside a graphical session, so also print for headless use
        notify() {
          echo "$1"
          notify-replace vpn-toggle --app-name=VPN "VPN" "$1"
        }

        if ! systemctl cat ziti-edge-tunnel.service >/dev/null 2>&1; then
          notify "Ziti not installed"
          exit 0
        fi

        if systemctl is-active --quiet ziti-edge-tunnel.service; then
          from=ziti-edge-tunnel.service to=tailscaled.service name=Tailscale
        else
          from=tailscaled.service to=ziti-edge-tunnel.service name=Ziti
        fi

        if systemctl --no-ask-password stop "$from" && systemctl --no-ask-password start "$to"; then
          notify "$name"
        else
          notify "Failed to switch to $name"
          exit 1
        fi
      '';
    };
  };

  flake.modules.nixos.ziti-edge-tunnel =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      isFramework13 = config.networking.hostName == "framework13";
    in
    {
      imports = [ inputs.ziti-edge-tunnel.nixosModules.default ];

      environment.systemPackages = [ self.packages.${pkgs.stdenv.hostPlatform.system}.vpn-toggle ];

      sops.secrets."ziti-identities-jwts/framework13/freewave-production" = lib.mkIf isFramework13 { };
      sops.secrets."ziti-identities-jwts/framework13/freewave-dev-staging" = lib.mkIf isFramework13 { };
      sops.secrets."ziti-identities-jwts/framework13/freewave-qt9" = lib.mkIf isFramework13 { };

      services.ziti-edge-tunnel = {
        enable = true;
        extraUsers = [ config.user.name ];

        enrollment.identities = {
          kcarlson-personal-lt-framework13-production = lib.mkIf isFramework13 {
            jwtFile = config.sops.secrets."ziti-identities-jwts/framework13/freewave-production".path;
          };
          kcarlson-personal-lt-framework13-dev-staging = lib.mkIf isFramework13 {
            jwtFile = config.sops.secrets."ziti-identities-jwts/framework13/freewave-dev-staging".path;
          };
          kcarlson-personal-lt-framework13-qt9 = lib.mkIf isFramework13 {
            jwtFile = config.sops.secrets."ziti-identities-jwts/framework13/freewave-qt9".path;
          };
        };
      };

      # Ziti's DNS range defaults to 100.64.0.0/10, which collides with tailscale, so only one runs
      # at a time; tailscale at boot, `vpn-toggle` (Hyper+V) swaps them
      systemd.services.ziti-edge-tunnel.wantedBy = lib.mkForce [ ];

      # Let the user start/stop both VPNs without a password
      security.polkit.extraConfig = ''
        polkit.addRule(function(action, subject) {
          if (action.id == "org.freedesktop.systemd1.manage-units" &&
              ["ziti-edge-tunnel.service", "tailscaled.service"].indexOf(action.lookup("unit")) >= 0 &&
              ["start", "stop"].indexOf(action.lookup("verb")) >= 0 &&
              subject.user == "${config.user.name}") {
            return polkit.Result.YES;
          }
        });
      '';
    };

  flake.wrappers.niri = { pkgs, lib, ... }: {
    settings.binds."Mod+Ctrl+Alt+Shift+V" =
      import ../interfaces/gui/desktop/niri/_bind.nix "Toggle Tailscale/Ziti"
        { spawn = [ (lib.getExe self.packages.${pkgs.stdenv.hostPlatform.system}.vpn-toggle) ]; };
  };

  flake.wrappers.umbriel = { pkgs, lib, ... }: {
    binds."Mod+Ctrl+Alt+Shift+V" =
      import ../interfaces/gui/desktop/umbriel/_bind.nix "Toggle Tailscale/Ziti"
        "spawn ${lib.getExe self.packages.${pkgs.stdenv.hostPlatform.system}.vpn-toggle}";
  };
}
