{
  # CrowdSec on the only internet-facing proxy: log-based detection + community blocklist, an AppSec
  # WAF and IP bans enforced inline by nginx (lua-cs-bouncer), IP bans at nftables, and a GeoIP
  # allowlist in front of all of it
  flake.modules.nixos.vps =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      lapiUrl = "http://${config.services.crowdsec.settings.config.api.server.listen_uri}";
      appsecAddr = "127.0.0.1:7422";

      bouncerName = "nginx";
      bouncerDir = "/var/lib/crowdsec-nginx-bouncer";
      apiKeyFile = "${bouncerDir}/api-key.cred";
      bouncerConf = "${bouncerDir}/bouncer.conf";

      # Countries allowed to reach any site; DE is where the VPS (Hetzner) lives
      allowedCountries = [
        "US"
        "CR"
        "DE"
      ];

      # https://github.com/crowdsecurity/lua-cs-bouncer; its Lua deps (resty.http, cjson, ngx.ssl from
      # resty.core) come from nixpkgs below instead of cs-nginx-bouncer's vendored copies
      luaCsBouncer = pkgs.luajit_openresty.pkgs.toLuaModule (
        pkgs.stdenvNoCC.mkDerivation (finalAttrs: {
          pname = "lua-cs-bouncer";
          version = "1.0.19";

          src = pkgs.fetchFromGitHub {
            owner = "crowdsecurity";
            repo = "lua-cs-bouncer";
            tag = "v${finalAttrs.version}";
            hash = "sha256-SUIIt6cSGuGqAoMfM1DwBCeysrNgquBYecs1xtrH2og=";
          };

          installPhase = ''
            runHook preInstall
            mkdir -p $out/share/lua/${pkgs.luajit_openresty.luaversion} $out/share/crowdsec-lua
            cp -r lib/* $out/share/lua/${pkgs.luajit_openresty.luaversion}/
            cp -r templates $out/share/crowdsec-lua/
            runHook postInstall
          '';
        })
      );

      # Keys per lua-cs-bouncer's config_example.conf; API_KEY is appended at runtime
      bouncerConfTemplate = pkgs.writeText "crowdsec-nginx-bouncer.conf" ''
        ENABLED=true
        API_URL=${lapiUrl}
        MODE=stream
        UPDATE_FREQUENCY=10
        REQUEST_TIMEOUT=3000
        BOUNCING_ON_TYPE=all
        FALLBACK_REMEDIATION=ban
        ENABLE_INTERNAL=false
        BAN_TEMPLATE_PATH=${luaCsBouncer}/share/crowdsec-lua/templates/ban.html
        CAPTCHA_TEMPLATE_PATH=${luaCsBouncer}/share/crowdsec-lua/templates/captcha.html
        APPSEC_URL=http://${appsecAddr}
        APPSEC_FAILURE_ACTION=passthrough
        ALWAYS_SEND_TO_APPSEC=false
      '';
    in
    {
      services.crowdsec = {
        enable = true;
        autoUpdateService = true;

        hub = {
          collections = [
            "crowdsecurity/linux"
            "crowdsecurity/nginx"
            "crowdsecurity/appsec-virtual-patching"
            "crowdsecurity/appsec-generic-rules"
            # bans on Suricata alerts (suricata.nix): any severity 1, or >2 distinct severity-2 SIDs
            "crowdsecurity/suricata"
          ];
          appsec-configs = [ "crowdsecurity/appsec-default" ];
        };

        # nginx's logs are 0750 nginx:nginx (LogsDirectoryMode in the nginx module)
        extraGroups = [ "nginx" ];
        readOnlyPaths = [
          "/var/log/nginx"
          "/var/log/suricata"
        ];

        settings = {
          acquisitions = [
            # the module's default, kept since setting this list replaces it
            {
              source = "journalctl";
              journalctl_filter = [ "_SYSTEMD_UNIT=sshd.service" ];
              labels.type = "syslog";
            }
            {
              source = "file";
              filenames = [ "/var/log/nginx/*.log" ];
              labels.type = "nginx";
            }
            # https://docs.crowdsec.net/docs/next/appsec/quickstart/nginxopenresty
            {
              source = "appsec";
              listen_addr = appsecAddr;
              appsec_configs = [ "crowdsecurity/appsec-default" ];
              labels.type = "appsec";
            }
            # eve.json only: the hub warns that also reading fast.log doubles decisions
            {
              source = "file";
              filenames = [ "/var/log/suricata/eve.json" ];
              labels.type = "suricata-evelogs";
            }
          ];

          # Suricata alerts on outbound traffic carry the VPS's own address as src_ip, and the
          # scenarios ban by source IP; banning it would cut the VPS off from itself
          parsers.s02Enrich = [
            {
              name = "local/own-addresses";
              description = "Never act on the VPS's own addresses or the tailnet";
              whitelist = {
                reason = "own address or tailnet";
                ip = map (a: a.address) (
                  config.networking.interfaces.enp1s0.ipv4.addresses
                  ++ config.networking.interfaces.enp1s0.ipv6.addresses
                );
                cidr = [
                  "100.64.0.0/10"
                  "fd7a:115c:a1e0::/48"
                ];
              };
            }
          ];

          # Registers with the Central API for the community blocklist. Must live under data_dir: the
          # module's sandbox only makes data_dir (/var/lib/crowdsec/data), not /var/lib/crowdsec, writable
          config.api.server.online_client.credentials_path =
            "${config.services.crowdsec.settings.config.config_paths.data_dir}/online_api_credentials.yaml";
        };
      };

      services.crowdsec-firewall-bouncer = {
        enable = true;
        registerBouncer.enable = true;
      };

      systemd.tmpfiles.settings."10-crowdsec-nginx-bouncer".${bouncerDir}.d = {
        inherit (config.services.crowdsec) user;
        group = "nginx";
        mode = "0750";
      };

      # Mirrors crowdsec-firewall-bouncer-register from nixpkgs, then renders the bouncer config for nginx
      systemd.services.crowdsec-nginx-bouncer-register = rec {
        description = "Register the CrowdSec nginx bouncer with the local CrowdSec API";
        wantedBy = [ "multi-user.target" ];
        after = [ "crowdsec.service" ];
        wants = after;
        before = [ "nginx.service" ];
        path = [
          config.services.crowdsec.package
          pkgs.jq
          pkgs.coreutils
        ];
        script = ''
          if cscli bouncers list --output json | jq -e --arg name ${bouncerName} 'any(.[]; .name == $name)' >/dev/null; then
            if [ ! -s ${apiKeyFile} ]; then
              echo "Bouncer registered but its API key is missing; re-registering"
              cscli bouncers delete ${bouncerName} || true
            fi
          else
            rm -f ${apiKeyFile}
          fi

          if [ ! -s ${apiKeyFile} ]; then
            echo "Registering bouncer ${bouncerName}"
            cscli bouncers add --output raw -- ${bouncerName} > ${apiKeyFile}.tmp
            mv ${apiKeyFile}.tmp ${apiKeyFile}
            chmod 0400 ${apiKeyFile}
          fi

          { cat ${bouncerConfTemplate}; printf 'API_KEY=%s\n' "$(cat ${apiKeyFile})"; } > ${bouncerConf}.tmp
          chgrp nginx ${bouncerConf}.tmp
          chmod 0440 ${bouncerConf}.tmp
          mv ${bouncerConf}.tmp ${bouncerConf}
        '';
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          User = config.services.crowdsec.user;
          Group = config.services.crowdsec.group;
          SupplementaryGroups = [ "nginx" ];
        };
      };

      systemd.services.nginx = {
        after = [ "crowdsec-nginx-bouncer-register.service" ];
        wants = [ "crowdsec-nginx-bouncer-register.service" ];
      };

      services.nginx = {
        additionalModules = [ pkgs.nginxModules.geoip2 ];

        lua = {
          enable = true;
          extraPackages = ps: [
            ps.lua-cjson
            ps.lua-resty-http
            ps.lua-resty-string
            luaCsBouncer
          ];
        };

        # Snippet adapted from cs-nginx-bouncer's nginx/crowdsec_nginx.conf. Unlike upstream, a failed
        # init doesn't error() (which would stop nginx and take auth/headscale down with it): the
        # bouncer fails open, while GeoIP and the firewall bouncer keep enforcing
        appendHttpConfig = ''
          geoip2 ${pkgs.dbip-country-lite.mmdb} {
            $geoip2_country_code country iso_code;
          }

          # tailnet and loopback are never geo-blocked
          geo $geo_bypass {
            default 0;
            127.0.0.0/8 1;
            ::1 1;
            100.64.0.0/10 1;
          }

          map $geoip2_country_code $geo_allowed {
            default 0;
            ${lib.concatMapStringsSep "\n  " (c: "${c} 1;") allowedCountries}
          }

          lua_shared_dict crowdsec_cache 50m;

          init_by_lua_block {
            cs = require "crowdsec"
            local ok, err = cs.init("${bouncerConf}", "crowdsec-nginx-bouncer/v1.2.6")
            cs_ready = ok ~= nil
            if cs_ready then
              ngx.log(ngx.ALERT, "[Crowdsec] Initialisation done")
            else
              ngx.log(ngx.ERR, "[Crowdsec] init failed, bouncer disabled: " .. tostring(err))
            end
          }

          init_worker_by_lua_block {
            if not cs_ready then return end
            if string.lower(cs.get_mode()) == "stream" then
              cs.SetupStream()
            end
            if ngx.worker.id() == 0 then
              cs.SetupMetrics()
            end
          }

          access_by_lua_block {
            if ngx.var.geo_bypass ~= "1" and ngx.var.geo_allowed ~= "1" then
              return ngx.exit(ngx.HTTP_FORBIDDEN)
            end
            if cs_ready then
              cs.Allow(ngx.var.remote_addr)
            end
          }
        '';
      };
    };
}
