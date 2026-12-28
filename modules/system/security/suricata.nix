{ config, ... }:
let
  inherit (config.monitoring) ports;
in
{
  # Suricata network IDS on every server, in passive af-packet mode. Alerts and protocol metadata go
  # to eve.json, which Alloy ships to Loki; on the VPS CrowdSec also bans on it (crowdsec.nix)
  flake.modules.nixos.base-server =
    {
      config,
      lib,
      options,
      pkgs,
      ...
    }:
    let
      logDir = config.services.suricata.settings."default-log-dir";
    in
    {
      services.suricata = {
        enable = true;
        reloadOnRulesetUpdate = true;

        # Like the module's default dnp3 SIDs: modbus detection is off, so Suricata's own modbus
        # decoder-event rules fail to parse and the startup config test (-T) exits 1
        disabledRules = options.services.suricata.disabledRules.default ++ [
          "2250001"
          "2250002"
          "2250003"
          "2250005"
          "2250006"
          "2250007"
          "2250008"
          "2250009"

          # DNS exfiltration: matches GitHub Actions artifact hosts
          "3321447"

          # Free hosting "phishing": matches any Wix/Weebly/etc. site
          "re:free hosting service observed"

          # D-Link SSDP: matches any M-SEARCH, e.g. tailscaled's UPnP probe
          "2064797"
        ];

        settings = {
          # suricatasc (used by reloadOnRulesetUpdate) talks to this socket
          unix-command.enabled = true;

          # Without a rule-level priority, an alert's severity is its classtype's priority. Upstream
          # rates policy-violation ("Potential Corporate Privacy Violation") 1, the same as exploits,
          # which paged on LAN mDNS/LLMNR and the netns web UIs, and would make CrowdSec ban clients
          # on the VPS; 3 keeps them in Loki without either
          classification-file = toString (
            pkgs.runCommand "suricata-classification.config" { } ''
              substitute ${config.services.suricata.package}/etc/suricata/classification.config $out \
                --replace-fail "policy-violation,Potential Corporate Privacy Violation,1" \
                               "policy-violation,Potential Corporate Privacy Violation,3"
            ''
          );

          # https://docs.suricata.io/en/latest/output/eve/eve-json-output.html; flow and stats are left
          # out for volume
          outputs = [
            {
              eve-log = {
                enabled = true;
                filetype = "regular";
                filename = "eve.json";
                community-id = true;
                types = [
                  "alert"
                  "anomaly"
                  "dns"
                  # A bare "tls" logs an empty object in 8.0.7 (replaying a curl to example.com gave
                  # tls: {}); with a config block, as upstream's suricata.yaml has it, the same packets
                  # log sni, version, ja4 and ALPNs
                  { tls.extended = true; }
                  "http"
                  "ssh"
                ];
              };
            }
          ];
        };
      };

      # Suricata only reopens its logs on SIGHUP (docs.suricata.io/en/latest/output/log-rotation.html);
      # the module writes no pidfile, so signal through systemd
      services.logrotate.settings.suricata = {
        files = [
          "${logDir}/*.json"
          "${logDir}/*.log"
        ];
        frequency = "daily";
        rotate = 7;
        compress = true;
        delaycompress = true;
        missingok = true;
        notifempty = true;
        sharedscripts = true;
        postrotate = "${pkgs.systemd}/bin/systemctl kill -s HUP suricata.service";
      };

      # switch-to-configuration restarts multi-user.target on every deploy, which re-ran this oneshot and
      # let one slow rule source roll back unrelated deploys. The module's own timer (30s after boot, then
      # every 24h; ET asks for daily downloads) has no wantedBy, so it never ran
      systemd.services.suricata-update.wantedBy = lib.mkForce [ ];
      systemd.timers.suricata-update.wantedBy = [ "timers.target" ];

      systemd.services.suricata-update = {
        # enable-source state persists, so sources removed from enabledSources would keep updating
        preStart = ''
          rm -f /var/lib/suricata/update/sources/*.yaml
        '';

        # Module script, but retry: a slow source read times out and exits 1 instead of using the cache
        script =
          let
            cfg = config.services.suricata;
            python = pkgs.python3.withPackages (ps: [ ps.pyyaml ]);
            suricataUpdate = "${python.interpreter} ${cfg.package}/bin/suricata-update";
          in
          lib.mkForce ''
            ${lib.concatMapStringsSep "\n" (src: "${suricataUpdate} enable-source ${src}") cfg.enabledSources}
            ${suricataUpdate} update-sources

            for attempt in 1 2 3; do
              if ${suricataUpdate} update --suricata-conf ${cfg.configFile} --no-test \
                --disable-conf ${pkgs.writeText "suricata-disable-conf" (lib.concatStringsSep "\n" cfg.disabledRules)} \
                --drop-conf ${pkgs.writeText "suricata-drop.conf" (lib.concatStringsSep "\n" cfg.dropRules)}; then
                exit 0
              fi
              if [ "$attempt" -lt 3 ]; then
                echo "suricata-update failed (attempt $attempt of 3), retrying in 5 minutes"
                sleep 300
              fi
            done
            exit 1
          '';
      };

      # Without the boot-time update a new host starts Suricata before any rules exist, and suricata -T
      # exits 1 on a missing rules file (but 0 on an empty one). "f" never touches an existing file
      systemd.tmpfiles.rules = [
        "f ${
          config.services.suricata.settings."default-rule-path"
        }/suricata.rules 0644 ${config.services.suricata.settings.run-as.user} ${config.services.suricata.settings.run-as.group} -"
      ];

      environment.etc."alloy/suricata.alloy".text = ''
        local.file_match "suricata" {
          path_targets = [{__path__ = "${logDir}/eve.json"}]
        }

        loki.source.file "suricata" {
          targets    = local.file_match.suricata.targets
          forward_to = [loki.process.suricata.receiver]
        }

        loki.process "suricata" {
          forward_to = [loki.write.homelab.receiver]

          stage.json {
            expressions = {
              event_type = "event_type",
              severity   = "alert.severity",
            }
          }

          stage.labels {
            values = {
              event_type = "",
              severity   = "",
            }
          }

          stage.static_labels {
            values = {
              job = "suricata",
            }
          }
        }
      '';
    };

  flake.modules.nixos.vps =
    { config, lib, ... }:
    let
      iface = config.networking.interfaces.enp1s0;
      ownAddresses = map (a: "${a.address}/${toString a.prefixLength}") (
        iface.ipv4.addresses ++ iface.ipv6.addresses
      );
    in
    {
      services.suricata = {
        # The VPS has 3.8 GB RAM and no swap: et/open plus abuse.ch's TLS blocklists instead of the
        # module's 10 default sources
        enabledSources = [
          "et/open"
          "abuse.ch/sslbl-blacklist"
          "abuse.ch/sslbl-ja3"
        ];

        settings = {
          vars.address-groups.HOME_NET = "[${
            lib.concatStringsSep "," (
              ownAddresses
              ++ [
                "100.64.0.0/10"
                "fd7a:115c:a1e0::/48"
              ]
            )
          }]";

          af-packet = [
            {
              interface = "enp1s0";
              cluster-id = 99;
              cluster-type = "cluster_flow";
              defrag = "yes";
            }
          ];
        };
      };
    };

  flake.modules.nixos.homelab = { lib, options, ... }: {
    # abuse.ch/sslbl-c2 is "Deprecated by source on 2025-01-03" in suricata-update's index, and its
    # download timing out rolled back a deploy. Set here, not in base-server: list options merge, so
    # base-server would add all 10 defaults to the VPS's short list
    services.suricata.enabledSources = lib.remove "abuse.ch/sslbl-c2" options.services.suricata.enabledSources.default;

    services.suricata.settings = {
      # LAN, tailnet, and the VPN-namespace bridges (wg-br, slsk-br)
      vars.address-groups.HOME_NET = "[192.168.0.0/16,100.64.0.0/10,fd7a:115c:a1e0::/48,fd93:9701:1d00::/48]";

      # Each interface is its own AF_PACKET fanout group, so each needs its own cluster-id
      af-packet =
        map
          (
            iface:
            iface
            // {
              cluster-type = "cluster_flow";
              defrag = "yes";
            }
          )
          [
            {
              interface = "enp5s0";
              cluster-id = 99;
            }
            {
              interface = "tailscale0";
              cluster-id = 98;
              # Loki ingest: logged attack strings from other hosts trip payload rules
              bpf-filter = "not (tcp port ${toString ports.loki})";
            }
            {
              interface = "wg-br";
              cluster-id = 97;
            }
            {
              interface = "slsk-br";
              cluster-id = 96;
            }
          ];
    };
  };
}
