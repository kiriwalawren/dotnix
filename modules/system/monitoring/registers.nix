{ lib, ... }: {
  # Per-host register of checks for services with no website, reachable only
  # from their own host (127.0.0.1). Each service module adds its own; Gatus
  # runs the ones on the host it is deployed to.
  config.flake.modules.nixos.base.options.monitoring.localChecks = lib.mkOption {
    type = lib.types.attrsOf (
      lib.types.submodule {
        options = {
          url = lib.mkOption {
            type = lib.types.str;
            description = "Address Gatus requests, on this host.";
          };
          conditions = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            description = "Gatus conditions the response must meet.";
          };
        };
      }
    );
    default = { };
    description = "Gatus checks for this host's services, keyed by check name.";
  };

  # Global monitoring registers: modules set entries for their own services,
  # and whichever module cares reads them, so no host reads another host's
  # config.
  options.monitoring = {
    # Where every host's Alloy sends logs and metrics. Set by loki.nix and
    # prometheus.nix; read by Alloy, Grafana and the headscale ACL.
    ports = lib.mkOption {
      type = lib.types.attrsOf lib.types.port;
      default = { };
      description = "Listening port of each sink, e.g. `loki`.";
    };
    subdomains = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
      description = "Tailnet-only subdomain each sink is reached at from other hosts.";
    };

    # Read by gatus.nix, which checks every nginx site with `GET /` and
    # `[STATUS] < 500`. A check named after its site replaces that default;
    # any other name adds a check alongside it.
    checks = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule (
          { name, ... }: {
            options = {
              enable = lib.mkOption {
                type = lib.types.bool;
                default = true;
                description = "Whether Gatus runs the check; turns off a site's default check for records that are not websites.";
              };
              subdomain = lib.mkOption {
                type = lib.types.str;
                default = name;
                description = "Subdomain of the nginx site the check requests.";
              };
              path = lib.mkOption {
                type = lib.types.str;
                default = "/";
                description = "Path requested on the site.";
              };
              conditions = lib.mkOption {
                type = lib.types.listOf lib.types.str;
                default = [ "[STATUS] < 500" ];
                description = "Gatus conditions the response must meet.";
              };
            };
          }
        )
      );
      default = { };
      description = "Gatus checks, keyed by check name.";
    };
  };
}
