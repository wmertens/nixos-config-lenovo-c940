{ config, pkgs, options, lib, ... }:

{
  # External brightness (but fails on latest)
  #boot.extraModulePackages = [ config.boot.kernelPackages.ddcci-driver ];
  #boot.kernelModules = [ "ddcci" ];
  # i915 settings
  #boot.extraModprobeConfig = "options i915 modeset=1 enable_fbc=1 fastboot=1";

  boot.kernelParams = [
    # Hopefully more responsiveness for UI
    "preempt=full"
  ];

  environment.sessionVariables.NIXOS_OZONE_WL = "1";

  environment.systemPackages = with pkgs; [
    gnome-tweaks
    dconf-editor
    # appimage-run
    # Wayland
    wl-clipboard
    wlr-randr
    # Make ibus work on Chrome, maybe?
    #    ibus-qt

    # Media controls
    playerctl
  ];

  # Extra boot entry with the Omarchy (Hyprland) desktop instead of GNOME
  specialisation.omnixy.configuration = ./omnixy.nix;
  # the same, vendored from current Omarchy by a different project; trying it against omnixy
  specialisation.nixarchy.configuration = ./nixarchy.nix;

  programs.steam.enable = true;

  programs.gnupg.agent = {
    enable = true;
    enableSSHSupport = true;
  };

  programs.kdeconnect.enable = true;

  # Enable CUPS to print documents.
  services.printing.enable = true;
  # Support Canon & HP
  services.printing.drivers = [
    pkgs.cnijfilter2
    # build fails
    # pkgs.hplip
  ];

  # Enable the X11 windowing system.
  services.xserver.enable = true;
  services.xserver.xkb.layout = "us";
  # services.xserver.xkbOptions = "eurosign:e";

  # Enable touchpad support.
  services.libinput.enable = true;
  # Enable synthetic input
  hardware.uinput.enable = true;
  # GNOME enables ibus by default; keep it off the GTK/Qt IM module path so
  # apps use Wayland text-input (needed for the typer@wout emoji picker)
  i18n.inputMethod.ibus.waylandFrontend = true;

  services.displayManager.gdm.enable = true;
  services.desktopManager.gnome.enable = true;
  services.gnome.gnome-browser-connector.enable = true;

  xdg.portal = {
    enable = true;
    extraPortals = [ pkgs.xdg-desktop-portal-gnome ];
  };

  #services.flatpak.enable = true;
}

