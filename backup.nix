# Daily backup of the home to home-nixos (its /etc/nixos/backup.nix), at home and away over Tailscale.
# Key and passphrase: /var/lib/borgbackup/{ssh_key,passphrase}, root only. Keep the passphrase in your
# password manager too: without it the repo is unreadable.
#   list:    sudo borg-job-home list
#   restore: sudo borg-job-home extract ::<archive> home/wmertens/some/path   (into the current directory)
# Runs at most once a day, only on AC power and an unmetered network; to force a run: sudo rm /var/lib/borgbackup/last-success
{ pkgs, ... }:
let
  # NetworkManager's primary connection: 2/4 = (guessed) not metered. 1/3 = (guessed) metered: phone-tether is
  # metered=yes (laptop.nix), Android Wi-Fi hotspots announce it. 0 = unknown, e.g. offline.
  metered = "${pkgs.glib}/bin/gdbus call --system --dest org.freedesktop.NetworkManager --object-path /org/freedesktop/NetworkManager --method org.freedesktop.DBus.Properties.Get org.freedesktop.NetworkManager Metered";
  unmetered = pkgs.writeShellScript "unmetered" ''
    case $(${metered} 2>/dev/null) in
      *"uint32 2>"* | *"uint32 4>"*) exit 0 ;;
      *) exit 1 ;;
    esac
  '';
  stamp = "/var/lib/borgbackup/last-success";
in
{
  services.tailscale.enable = true;

  services.borgbackup.jobs.home = {
    # "home-nixos" resolves via Tailscale's MagicDNS, and on the LAN via the fritz.box search domain
    repo = "borg@home-nixos:/backup/laptop";
    paths = [
      "/home/wmertens"
      "/var/lib/hass"
    ];
    exclude = [
      # regenerable, or already backups
      "/home/wmertens/.cache"
      "/home/wmertens/.borgbackup"
      "/home/wmertens/.local/share/Trash"
      "/home/wmertens/.local/share/pnpm"
      "/home/wmertens/.local/share/Steam"
      "sh:/home/wmertens/.config/**/*Cache"
      "/home/wmertens/Downloads"
      "/home/wmertens/Projects/StratoSync/data"
      "/home/wmertens/bup-mac-*"
      "sh:**/node_modules"
      "sh:**/.direnv"
      "sh:**/.devenv"
      "sh:**/target"
      # VM and disk images
      "/home/wmertens/Projects/OneClick-macOS-Simple-KVM"
      "*.qcow2"
      "*.img"
      "*.iso"
      "*.vmdk"
      # model weights and checkpoints
      "*.pt"
      "*.pt.prev"
      "*.ckpt"
      "*.safetensors"
      "*.gguf"
    ];
    encryption = {
      mode = "repokey-blake2";
      passCommand = "cat /var/lib/borgbackup/passphrase";
    };
    environment.BORG_RSH = "ssh -i /var/lib/borgbackup/ssh_key";
    compression = "auto,zstd";
    # tried every hour, runs when due (ExecCondition below): a day missed on the road is made up at the next good network
    startAt = "hourly";
    postCreate = "touch ${stamp}";
    # the job runs with ProtectSystem=strict: the stamp's directory has to be writable to it
    readWritePaths = [ "/var/lib/borgbackup" ];
    # an interrupted run (network switch below, lid, reboot) loses at most this much upload; the next run resumes
    extraCreateArgs = [ "--checkpoint-interval" "600" ];
    inhibitsSleep = true;
    # the repo is append-only: this marks archives pruned, home-nixos frees the space (its backup.nix)
    prune.keep = {
      daily = 7;
      weekly = 4;
      monthly = 12;
    };
  };

  systemd.services.borgbackup-job-home = {
    # a rebuild must not kill a running backup (the first one takes a day)
    restartIfChanged = false;
    # not on battery (skipped, not failed); still unplugged after 5 minutes stops a running one (udev rule below)
    unitConfig.ConditionACPower = true;
    # exit 1 = skipped, not failed: an archive from the last 20 hours exists, or the network is metered
    serviceConfig.ExecCondition = pkgs.writeShellScript "borg-home-due" ''
      [ -n "$(find ${stamp} -mmin -1200 2>/dev/null)" ] && exit 1
      exec ${unmetered}
    '';
  };

  # the network turned metered mid-run (left home on the phone tether): stop, the next good network resumes it.
  # Only a metered network stops it: no network (suspend, a Wi-Fi drop) leaves it be, borg fails on its own if it lasts.
  # ponytail: sleeps 3s so NM has picked the new primary connection; a wrong guess only pauses the backup
  networking.networkmanager.dispatcherScripts = [
    {
      type = "basic";
      source = pkgs.writeShellScript "borg-stop-on-metered" ''
        case "$2" in pre-* | hostname) exit 0 ;; esac
        sleep 3
        case $(${metered} 2>/dev/null) in
          *"uint32 1>"* | *"uint32 3>"*) ${pkgs.systemd}/bin/systemctl stop --no-block borgbackup-job-home ;;
        esac
      '';
    }
  ];

  # traversable, so the bar widget (home/omarchy-backup) can stat last-success; the key and passphrase stay 0600
  systemd.tmpfiles.rules = [ "z /var/lib/borgbackup 0711 root root -" ];

  # unplugged mid-run: still on battery 5 minutes later stops it (a quick replug, a move to another room, is fine).
  # A second unplug within those 5 minutes finds the check already pending (same unit name) and adds nothing.
  services.udev.extraRules =
    let
      stopIfOnBattery = pkgs.writeShellScript "borg-stop-on-battery" ''
        ${pkgs.systemd}/bin/systemd-ac-power || ${pkgs.systemd}/bin/systemctl stop --no-block borgbackup-job-home.service
      '';
    in
    ''
      SUBSYSTEM=="power_supply", ATTR{type}=="Mains", ATTR{online}=="0", RUN+="${pkgs.systemd}/bin/systemd-run --no-block --collect --unit=borg-stop-on-battery --on-active=5min ${stopIfOnBattery}"
    '';

  programs.ssh.knownHosts.home-nixos = {
    hostNames = [
      "home-nixos"
      "home-nixos.fritz.box"
    ];
    publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAII6ISYPCiVj1IYgL3kvDFgmJPZsUnaKx6uiAlGRAEmCw";
  };
}
