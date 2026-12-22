{ lib, ... }: {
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
    # `[STATUS] < 500` unless its subdomain is registered here.
    checks = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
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
      );
      default = { };
      description = "Gatus check for a site, keyed by its subdomain.";
    };
  };
}
