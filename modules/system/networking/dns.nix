{ config, lib, ... }:
let
  # Hosts running AdGuard Home -> the subdomain of its web UI. Headscale hands
  # them to tailnet clients as nameservers in name order (homelab, then vps),
  # so homelab is the primary and vps the offsite fallback.
  servers = {
    homelab = "dns2";
    vps = "dns";
  };
in
{
  config.dns.records = lib.mapAttrs' (
    host: subdomain: lib.nameValuePair subdomain { inherit host; }
  ) servers;

  options.dns = {
    # Global register of DNS records. Any module registers one with
    # `dns.records.<subdomain>.host = "<host>";`. Private records resolve on the
    # tailnet only: headscale (on vps) answers them with the host's tailnet IP.
    # Public ones get a Cloudflare A record that the host keeps pointed at its
    # public IP (ddns.nix).
    records = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            host = lib.mkOption {
              type = lib.types.enum (lib.attrNames config.tailscale.ips);
              description = "Host serving the subdomain: one of the `tailscale.ips` hosts (headscale.nix).";
            };
            visibility = lib.mkOption {
              type = lib.types.enum [
                "public"
                "private"
              ];
              default = "private";
              description = "`private`: tailnet only; `public`: resolvable from the internet.";
            };
          };
        }
      );
      default = { };
      description = "DNS records, keyed by subdomain of `system.ddns.domain`.";
      # vps is the only host exposed to the internet
      apply =
        records:
        let
          notVps = lib.attrNames (
            lib.filterAttrs (_: r: r.visibility == "public" && r.host != "vps") records
          );
        in
        lib.throwIf (notVps != [ ])
          "dns.records: only vps may serve public records; make these private or move them to vps: ${lib.concatStringsSep ", " notVps}"
          records;
    };

    servers = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      readOnly = true;
      description = "Hosts running AdGuard Home -> subdomain of its web UI.";
    };
  };

  config.dns.servers = servers;

  # AdGuard Home on every server; each must be listed in `servers` above
  config.flake.modules.nixos.base-server =
    { config, lib, ... }:
    let
      inherit (config.networking) hostName;
      subdomain = servers.${hostName};
      serverIP = config.tailscale.ips.${hostName};

      webUIPort = 3000;
    in
    {
      # Allow pre-binding
      boot.kernel.sysctl."net.ipv4.ip_nonlocal_bind" = 1;

      networking.nameservers = [ "127.0.0.1" ];
      services.resolved.settings.Resolve.Domains = [ "~." ];

      # I have to override the user so that I can configure
      # Mullvan VPN Bypass
      users.users.adguardhome = {
        isSystemUser = true;
        uid = 300;
        group = "adguardhome";
      };
      users.groups.adguardhome = { };

      systemd.tmpfiles.rules = [ "Z /var/lib/AdGuardHome 0750 adguardhome adguardhome -" ];

      systemd.services.adguardhome = {
        serviceConfig = {
          DynamicUser = lib.mkForce false;
          User = "adguardhome";
          Group = "adguardhome";
        };
      };

      networking.nftables.tables."mullvad-adguard" =
        let
          adguardUid = toString config.users.users.adguardhome.uid;
        in
        {
          family = "inet";
          content = ''
            chain outgoing {
              type route hook output priority -100; policy accept;
              meta skuid ${adguardUid} ct mark set 0x00000f41 meta mark set 0x6d6f6c65;
            }
          '';
        };

      services.adguardhome = {
        enable = true;
        mutableSettings = false;
        settings = {
          http = {
            address = "127.0.0.1:${builtins.toString webUIPort}";
          };
          users = [
            {
              name = "admin";
              password = "$2a$10$pWr1lPpR/D6P2uIy37eyEuLw8vKA04nivUo8im.SxIPVtvJC40Rlu";
            }
          ];
          dns = {
            bind_hosts = [
              "127.0.0.1"
              serverIP
            ];
            port = 53;
            bootstrap_dns = [
              "9.9.9.10"
              "149.112.112.10"
              "2620:fe::10"
              "2620:fe::fe:10"
            ];
            upstream_dns = [
              "https://unfiltered.adguard-dns.com/dns-query"
              "https://cloudflare-dns.com/dns-query"
            ];
          };
          filters =
            map
              (url: {
                enabled = true;
                inherit url;
              })
              [
                "https://adguardteam.github.io/HostlistsRegistry/assets/filter_1.txt" # AdGuard DNS filter
                "https://adguardteam.github.io/HostlistsRegistry/assets/filter_2.txt" # AdWay Default Blocklist
                "https://adguardteam.github.io/HostlistsRegistry/assets/filter_9.txt" # The Big List of Hacked Malware Web Sites
                "https://adguardteam.github.io/HostlistsRegistry/assets/filter_11.txt" # malicious url blocklist
                "https://adguardteam.github.io/HostlistsRegistry/assets/filter_33.txt" # Steven Black's hosts file
                "https://adguardteam.github.io/HostlistsRegistry/assets/filter_18.txt" # Filter Phishing domains
                "https://adguardteam.github.io/HostlistsRegistry/assets/filter_12.txt" # Anti-mailware list
                "https://adguardteam.github.io/HostlistsRegistry/assets/filter_30.txt" # Filter Phishing domains based on PhishTank and OpenPhish lists"
                "https://adguardteam.github.io/HostlistsRegistry/assets/filter_57.txt" # Block dating sites
                "https://adguardteam.github.io/HostlistsRegistry/assets/filter_47.txt" # Block gambling sites
                "https://big.oisd.nl"
              ];
          user_rules =
            let
              clients = lib.concatStringsSep "|" [
                config.tailscale.ips.framework13
                config.tailscale.ips.kiri-phone
              ];
            in
            map (domain: "||${domain}^$client=${clients}") [
              "reddit.com"
              "instagram.com"
            ];
        };
      };

      services.nginx.virtualHosts."${subdomain}.${config.system.ddns.domain}" = {
        forceSSL = true;
        useACMEHost = config.system.ddns.domain;

        locations."/" = {
          proxyPass = "http://127.0.0.1:${builtins.toString webUIPort}";
          recommendedProxySettings = true;
          extraConfig = ''
            proxy_redirect off;
          '';
        };
      };
    };
}
