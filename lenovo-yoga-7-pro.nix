{ config, lib, pkgs, options, specialArgs, ... }:

# # https://github.com/NixOS/nixos-hardware/issues/179
# let
#   # nh = (builtins.getFlake (builtins.toString ./.)).outputs.nixos-hardware.nixosModules;
#   nh = nixos-hardware.nixosModules;
# in
let t = specialArgs.flakeInputs.nixos-hardware.nixosModules;
in {
  imports = [
    #t.lenovo-yoga-7-14ARH7.amdgpu
    #t.lenovo-yoga-7-14ARH7.nvidia
    # fixes white flashing
    t.common-cpu-amd-raphael-igpu
    # PRIME
    t.common-gpu-nvidia
    # hi res screen
    t.common-hidpi
    # enable pstate
    t.common-cpu-amd-pstate
  ];
  boot.kernelModules = [ "amdgpu" "kvm-amd" ];

  boot.kernelParams = [
    # backlight brightness curve
    "amdgpu.dcdebugmask=0x40000"
  ];
  
  boot.initrd.systemd.emergencyAccess = true;
  systemd.enableEmergencyMode = true;
  boot.initrd.clevis.enable = true;
  # uses tpm2 to unlock, generate with `clevis encrypt tpm2`
  boot.initrd.clevis.devices.${config.fileSystems."/".device}.secretFile =
    # its own store path: as ./disk-pw.jwe it is a file inside the flake source, whose path changes
    # with every commit, and then every generation gets its own ~60 MB copy of the initrd on the ESP
    builtins.path { path = ./disk-pw.jwe; name = "disk-pw.jwe"; };

  fileSystems."/" = {
    device = "/dev/disk/by-uuid/0ee58661-1e9f-4a10-9616-8350d5997c5f";
    fsType = "bcachefs";
    neededForBoot = true;
    # systemd's default 90s killed a full fsck at mount (5.5 min) and dropped to the emergency shell
    options = [ "x-systemd.mount-timeout=20min" ];
  };

  fileSystems."/boot" = {
    device = "/dev/disk/by-uuid/2FFA-D3E0";
    fsType = "vfat";
    options = [ "fmask=0022" "dmask=0022" ];
  };

  swapDevices = [
    { device = "/dev/disk/by-uuid/3a1a2284-ba90-4cb4-a101-abe7c92f7e69"; }
  ];

  hardware.enableRedistributableFirmware = true;
  hardware.cpu.amd.updateMicrocode = true;
  # active AMD pstate management
  services.auto-epp.enable = true;
  # Use PPD instead of TLP as recommended by AMD as claimed by FrameWork
  # https://community.frame.work/t/guide-fw13-ryzen-power-management/42988
  services.power-profiles-daemon.enable = true;

  # brightness sensor
  hardware.sensor.iio.enable = true;

  # touchpad firmware restarts itself into mouse mode now and then; put it back
  systemd.services.trackpad-fix = {
    description = "Restore touchpad multitouch after firmware falls back to mouse mode";
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      ExecStart = pkgs.runCommandCC "trackpad-fix" { }
        "$CC -O2 -Wall -Wextra -o $out ${./trackpad-fix.c}";
      Restart = "always";
    };
  };

  # Every output (eDP, HDMI, USB-C DP) is on the AMD iGPU; the dGPU has none. Hyprland opens every card by
  # default, which holds the dGPU open: it can't runtime-suspend, and a GSP hang (Xid 119/154, then every
  # suspend refused with RESET_REQUIRED) can't be cleared by a reset without ending the session.
  # Card numbers move between boots and AQ_DRM_DEVICES splits on ':', so the by-path names can't be used.
  services.udev.extraRules = ''
    SUBSYSTEM=="drm", KERNEL=="card*", ENV{ID_PATH}=="pci-0000:64:00.0", SYMLINK+="dri/amd-igpu"
  '';
  environment.sessionVariables.AQ_DRM_DEVICES = "/dev/dri/amd-igpu";

  hardware.nvidia = {
    open = true;
    #package = config.boot.kernelPackages.nvidiaPackages.beta;
    #modesetting.enable = lib.mkDefault true;

    # This doesn't seem to do much and it causes a sleep attempt after wake
    #powerManagement.enable = lib.mkDefault true;

    prime = {
      #offload.enable = lib.mkForce false;
      amdgpuBusId = lib.mkDefault "PCI:64:0:0";
      nvidiaBusId = "PCI:1:0:0";
    };
  };

  # console.font = "${pkgs.terminus_font}/share/consolefonts/ter-u28n.psf.gz";
}
