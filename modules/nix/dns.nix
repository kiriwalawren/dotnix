{ lib, ... }:
{
  # Global register of tailnet-only DNS records. Any module registers one with
  # `dns.records.<subdomain> = "<host>";`; the DNS server (headscale on vps)
  # turns them into A records.
  options.dns.records = lib.mkOption {
    type = lib.types.attrsOf lib.types.str;
    default = { };
    description = ''
      Subdomain of `system.ddns.domain` -> name of the host it resolves to,
      as a `tailscale.ips` attribute (e.g. "homelab").
    '';
  };
}
