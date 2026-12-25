{
  config,
  pkgs,
  lib,
  ...
}:

{
  nixpkgs.system = "x86_64-linux";
  nix.settings.auto-optimise-store = true;
  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
    "ca-derivations"
  ];

  # Use zram swapping
  #zramSwap.enable = true;
  #zramSwap.memoryPercent = 90;

  # Use zswap
  boot.zswap.enable = true;
  boot.zswap.maxPoolPercent = 50;

  boot.tmp.cleanOnBoot = true;

  networking.resolvconf.extraConfig = ''
    name_servers_append="1.1.1.1"
  '';

  services.journald.settings.Journal = {
    RateLimitBurst = 1500;
    RateLimitIntervalSec = 2;
    SystemKeepFree = "1.5G";
  };

  services.openssh = {
    enable = true;
    settings.PermitRootLogin = lib.mkForce "without-password";
    # keys only
    settings.PasswordAuthentication = false;
    settings.KbdInteractiveAuthentication = false;
    # reachable over Tailscale only (backup.nix), not from whatever network the laptop is on
    openFirewall = false;
  };
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ 22 ];

  # SSH: set compression
  programs.ssh.extraConfig = ''
    Host * !localhost
      Compression yes
  '';

  environment.systemPackages = with pkgs; [
    vim
    git
    psmisc
    lsof
    screen
    tree
    file
    coreutils
    inetutils
    dig
  ];

  programs.bash.completion.enable = true;
}
