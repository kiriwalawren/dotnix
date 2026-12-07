{
  flake.modules.homeManager.gui = { pkgs, ... }: { home.packages = [ pkgs.moonlight-qt ]; };

  flake.modules.nixos.gui = {
    # hidraw access for SDL's HIDAPI driver, the only one that reports the DualSense touchpad;
    # without it Moonlight can't send touchpad touches or clicks
    hardware.steam-hardware.enable = true;

    # otherwise the compositor drives the pointer with the DualSense touchpad, which Moonlight then
    # sends as mouse input; names from ArchWiki "Gamepad" (USB, then Bluetooth)
    services.udev.extraRules = ''
      ATTRS{name}=="Sony Interactive Entertainment DualSense Wireless Controller Touchpad", ENV{LIBINPUT_IGNORE_DEVICE}="1"
      ATTRS{name}=="DualSense Wireless Controller Touchpad", ENV{LIBINPUT_IGNORE_DEVICE}="1"
    '';
  };
}
