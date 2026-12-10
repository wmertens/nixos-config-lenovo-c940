# The "nixarchy" boot entry: Omarchy 4.6 vendored for NixOS, https://github.com/olafkfreund/nixarchy
# Same idea as omnixy.nix (Omarchy 4.0.6); both share ~/.config.
{ flakeInputs, lib, pkgs, ... }:
{
  imports = [
    flakeInputs.nixarchy.nixosModules.nixarchy
    ./flea.nix
  ];

  # lets the `nixos` wrapper (flake.nix) switch back into this entry instead of the default
  environment.etc.specialisation.text = "nixarchy";

  # GDM (from gui.nix) as the login screen: Omarchy 4.6's SDDM theme took no input here
  services.desktopManager.gnome.enable = lib.mkForce false;
  services.gnome.gnome-browser-connector.enable = lib.mkForce false;
  services.displayManager.defaultSession = "omarchy"; # the "Nixarchy" session

  # keep our zswap (configuration.nix)
  zramSwap.enable = lib.mkForce false;

  # same kernel as the other entries; nixarchy wants the latest, which our bcachefs swap patch doesn't build on
  boot.kernelPackages = pkgs.linuxPackages;

  programs.nixarchy = {
    enable = true;
    user = "wmertens";
    displayManager = false;
    localAi.enable = true;
  };

  # nixarchy's part of the home, on top of ours (flake.nix)
  home-manager.users.wmertens = {
    imports = [ flakeInputs.nixarchy.homeManagerModules.nixarchy ];
    programs.nixarchy.enable = true;
  };
}
