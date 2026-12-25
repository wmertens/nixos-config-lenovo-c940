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
    # appimage-run
    # Wayland
    wl-clipboard
    wlr-randr
    # Make ibus work on Chrome, maybe?
    #    ibus-qt

    # Media controls
    playerctl
  ];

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
  # the login screen for Omarchy (nixarchy.nix): Omarchy 4.6's SDDM theme took no input here
  services.displayManager.gdm.enable = true;

  #services.flatpak.enable = true;
}

