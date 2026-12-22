{ lib, ... }:
{
  # Where every host's Alloy sends logs and metrics. Set by the sink modules
  # themselves (loki.nix, prometheus.nix); read by Alloy, Grafana and the
  # headscale ACL, so no host reads another host's config.
  options.monitoring = {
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
  };
}
