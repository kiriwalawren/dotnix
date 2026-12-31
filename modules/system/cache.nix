{
  flake.modules.nixos.base = { config, ... }: {
    nix = {
      settings = {
        trusted-users = [
          "root"
          config.user.name
        ];

        substituters = [
          "https://cache.nixos.org"
          "https://cache.walawren.com"
        ];
        trusted-public-keys = [
          "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
          "kiriwalawrencache:El6x5MaDGiJQo5NocuCflnxRf5M/XLsfbIANrdJKkrE="
        ];
      };
    };
  };
}
