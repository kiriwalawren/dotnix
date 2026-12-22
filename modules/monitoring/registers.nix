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
    # `[STATUS] < 500`. A check named after its site replaces that default;
    # any other name adds a check alongside it.
    checks = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule (
          { name, ... }: {
            options = {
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
