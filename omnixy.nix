# The "omnixy" boot entry: Omarchy's Hyprland desktop instead of GNOME. https://github.com/TheArctesian/omnixy
# ponytail: omnixy pins omarchy 4.0.6 (upstream is at 4.6); `nix flake update omnixy` once it catches up.
{ flakeInputs, lib, ... }:
{
  imports = [ flakeInputs.omnixy.nixosModules.default ];

  # lets the `nixos` wrapper (flake.nix) switch back into this entry instead of the default
  environment.etc.specialisation.text = "omnixy";

  services.displayManager.gdm.enable = lib.mkForce false;
  services.desktopManager.gnome.enable = lib.mkForce false;
  services.gnome.gnome-browser-connector.enable = lib.mkForce false;

  # keep our zswap (configuration.nix); omnixy wants zram
  zramSwap.enable = lib.mkForce false;

  # The MT7922 fixes in laptop.nix were tuned on wpa_supplicant; omnixy defaults NetworkManager to iwd.
  networking.networkmanager.wifi.backend = "wpa_supplicant";

  omnixy = {
    enable = true;
    user = "wmertens";
    flake.path = "/home/wmertens/Projects/wout-config"; # what omarchy-update rebuilds
    flake.host = "wmertens-nixos";
    preinstalls.enable = false; # LibreOffice, OBS, Kdenlive, Obsidian, ...
    features.plymouth = false; # leave the boot/disk-unlock prompt alone
  };
}
