# The "nixarchy" boot entry: Omarchy 4.6 vendored for NixOS, https://github.com/olafkfreund/nixarchy
# Same idea as omnixy.nix (Omarchy 4.0.6); both share ~/.config.
{ flakeInputs, lib, pkgs, ... }:
{
  imports = [ flakeInputs.nixarchy.nixosModules.nixarchy ];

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

  # Our home belongs to the standalone home-manager (flake.nix, home/). A system-level Home Manager
  # user here takes over its generation and deletes everything it linked (dotfiles, packages), so
  # no Home Manager users in this entry. The theme engine is what would add one.
  programs.nixarchyThemeEngine.enable = false;
  home-manager.users = lib.mkForce { };
}
