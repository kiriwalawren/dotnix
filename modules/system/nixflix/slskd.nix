let
  subdomain = "slskd";
in
{
  dns.records.${subdomain}.host = "homelab";

  flake.modules.nixos.homelab =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      vpnNamespace = "slsk";
    in
    {
      sops.secrets = {
        "wireguard-confs/protonvpn-slskd" = { };
        "slskd/username" = { };
        "slskd/password" = { };
        "slskd/api-key" = { };
      };

      vpnNamespaces.${vpnNamespace} = {
        enable = config.nixflix.slskd.enable;
        wireguardConfigFile = config.sops.secrets."wireguard-confs/protonvpn-slskd".path;
        inherit (config.vpnNamespaces.wg) allowedIngress;

        # Must differ from the "wg" namespace's addresses (both default to
        # 192.168.15.1/192.168.15.5 in VPN-Confinement).
        namespaceAddress = "192.168.16.1";
        namespaceAddressIPv6 = "fd93:9701:1d00::1:2";
        bridgeAddress = "192.168.16.5";
        bridgeAddressIPv6 = "fd93:9701:1d00::1:1";
      };

      nixflix.slskd = {
        enable = true;
        inherit subdomain;
        # Must differ from the "slskd" service name itself: vpn-confinement
        # generates a systemd unit named after the namespace, which would
        # otherwise collide with systemd.services.slskd.
        vpn.namespace = vpnNamespace;

        # Swap in a patched Soulseek.dll so a failed disconnect can't leave slskd stuck in
        # "Disconnecting" without ever reconnecting. Remove once slskd ships a Soulseek.NET
        # release containing upstream commit fbf9f8f.
        package = pkgs.slskd.overrideAttrs (old: {
          postInstall = (old.postInstall or "") + ''
            install -m644 ${pkgs.callPackage ./_soulseek-net/package.nix { }}/lib/Soulseek.dll \
              $out/lib/slskd/Soulseek.dll
          '';
        });

        username._secret = config.sops.secrets."slskd/username".path;
        password._secret = config.sops.secrets."slskd/password".path;
        apiKey._secret = config.sops.secrets."slskd/api-key".path;

        settings.soulseek = {
          username._secret = config.sops.secrets."slskd/username".path;
          password._secret = config.sops.secrets."slskd/password".path;
        };
      };

      # Override nixpkgs' mkForce false (priority 50); the overlay PATCH is in-memory only.
      services.slskd.settings.remote_configuration = lib.mkOverride 40 true;

      systemd.services.slskd-protonvpn-port-forward =
        lib.mkIf (config.nixflix.vpn.enable && config.nixflix.slskd.enable)
          {
            description = "ProtonVPN port forwarding for slskd";
            after = [
              "${config.systemd.services.slskd.vpnConfinement.vpnNamespace}.service"
              "slskd.service"
            ];
            requires = [
              "${config.systemd.services.slskd.vpnConfinement.vpnNamespace}.service"
              "slskd.service"
            ];
            wantedBy = [ "multi-user.target" ];

            path = [
              pkgs.curl
              pkgs.jq
              pkgs.libnatpmp
              pkgs.iproute2
              pkgs.gawk
              # For capture_diagnostics / the restart below.
              pkgs.coreutils
              pkgs.tcpdump
              pkgs.conntrack-tools
              pkgs.iptables
              pkgs.dig
              pkgs.wireguard-tools
              pkgs.iputils
              pkgs.systemd
            ];

            serviceConfig = {
              Type = "simple";
              Restart = "on-failure";
              RestartSec = "5s";
              ExecStart =
                let
                  ns = config.systemd.services.slskd.vpnConfinement.vpnNamespace;
                  wgInterface = "${ns}0";
                  # slskd's web UI binds only to the namespace address, not loopback.
                  slskdHost = "http://${
                    config.vpnNamespaces.${vpnNamespace}.namespaceAddress
                  }:${toString config.services.slskd.settings.web.port}";
                  apiKeyFile = config.sops.secrets."slskd/api-key".path;
                in
                pkgs.writeShellScript "slskd-protonvpn-port-forward" ''
                  SLSKD_HOST="${slskdHost}"
                  API_KEY=$(cat ${apiKeyFile})

                  read_current_port() {
                    local response status body
                    response=$(printf 'X-API-Key: %s\n' "$API_KEY" | ip netns exec ${ns} curl -s -w '\n%{http_code}' \
                      -H @- "$SLSKD_HOST/api/v0/options")
                    status=$(echo "$response" | tail -n1)
                    body=$(echo "$response" | sed '$d')

                    if [ "$status" != "200" ]; then
                      echo "Failed to read slskd options (HTTP $status): $body" >&2
                      return 1
                    fi

                    echo "$body" | jq '.soulseek.listenPort'
                  }

                  update_port() {
                    local port response status body
                    port="$1"
                    response=$(printf 'X-API-Key: %s\n' "$API_KEY" | ip netns exec ${ns} curl -s -w '\n%{http_code}' \
                      -H @- -H "Content-Type: application/json" \
                      --request PATCH --data "{\"soulseek\":{\"listenPort\":$port}}" \
                      "$SLSKD_HOST/api/v0/options")
                    status=$(echo "$response" | tail -n1)
                    body=$(echo "$response" | sed '$d')

                    if [ "$status" != "200" ] && [ "$status" != "204" ]; then
                      echo "Failed to update slskd listen port to $port (HTTP $status): $body" >&2
                      return 1
                    fi

                    echo "Updated slskd listen port to $port (HTTP $status)"
                  }

                  # The tunnel can stay handshaking and pass ICMP to the gateway while UDP
                  # (NAT-PMP, DNS) gets no replies for ~1h. Inner packets are encrypted on
                  # the wire, so the drop is either at Proton or in this netns: capture on
                  # the decrypted interface to tell which, then restart to recover.
                  capture_diagnostics() {
                    echo "=== slsk diagnostics: gateway UDP silent for $(( $(date +%s) - FAIL_SINCE ))s ==="
                    ip netns exec ${ns} wg show ${wgInterface}
                    ip netns exec ${ns} iptables-save -c
                    ip netns exec ${ns} ip6tables-save -c
                    echo "--- conntrack (10.2.0.1)"
                    ip netns exec ${ns} conntrack -L -d 10.2.0.1 2>&1
                    ip netns exec ${ns} conntrack -L -s 10.2.0.1 2>&1
                    echo "--- tcpdump ${wgInterface} (UDP replies here but not in the app = dropped in netns; ICMP only = Proton)"
                    ip netns exec ${ns} timeout 20 tcpdump -ni ${wgInterface} -c 60 host 10.2.0.1 2>&1 &
                    local tcpdump_pid=$!
                    sleep 1
                    ip netns exec ${ns} ping -c3 -W2 10.2.0.1 2>&1
                    ip netns exec ${ns} dig @10.2.0.1 +time=2 +tries=1 vps.slsknet.org 2>&1
                    ip netns exec ${ns} natpmpc -g 10.2.0.1 2>&1 | tail -n3
                    wait "$tcpdump_pid"
                    echo "=== end slsk diagnostics ==="
                  }

                  CURRENT_PORT=$(read_current_port)
                  FAIL_SINCE=""

                  while true; do
                    UDP_OUT=$(ip netns exec ${ns} natpmpc -a 1 0 udp 60 -g 10.2.0.1)
                    ip netns exec ${ns} natpmpc -a 1 0 tcp 60 -g 10.2.0.1

                    PORT=$(echo "$UDP_OUT" | grep "Mapped public port" | awk '{print $4}')

                    if [ -z "$PORT" ]; then
                      echo "Failed to get port, is the tunnel up?"
                      FAIL_SINCE=''${FAIL_SINCE:-$(date +%s)}
                      if [ $(( $(date +%s) - FAIL_SINCE )) -ge 180 ]; then
                        capture_diagnostics
                        echo "Restarting ${ns}.service and slskd.service"
                        # --no-block: this unit Requires= both, so the restart stops it too.
                        systemctl restart --no-block ${ns}.service slskd.service
                        exit 0
                      fi
                      sleep 5
                      continue
                    fi
                    FAIL_SINCE=""

                    if [ "$PORT" != "$CURRENT_PORT" ]; then
                      echo "Port changed: $CURRENT_PORT -> $PORT, updating slskd..."
                      if update_port "$PORT"; then
                        CURRENT_PORT=$PORT
                      fi
                    fi

                    sleep 45
                  done
                '';
            };
          };
    };
}
