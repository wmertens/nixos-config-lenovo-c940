# Flea, Omarchy's file manager (https://github.com/thisisgm/flea), in the Hyprland entries
# (omnixy.nix, nixarchy.nix). Packaged from upstream's release binaries by nixarchy-flea.
{ flakeInputs, lib, ... }:
let
  H = "SUPER + CTRL + ALT + SHIFT + ";
in
{
  imports = [ flakeInputs.nixarchy-flea.nixosModules.flea ];

  programs.flea = {
    enable = true;
    optionalDependencies = {
      sevenzip = true;
      libarchive = true;
      ffmpeg = true;
      ffmpegthumbnailer = true;
      imagemagick = true;
      libreoffice = true;
      zoxide = true;
    };
  };

  home-manager.users.wmertens =
    { config, ... }:
    {
      imports = [ flakeInputs.nixarchy-flea.homeManagerModules.flea ];

      programs.flea = {
        enable = true;
        # Omarchy's Super+Shift+F (and +Alt from the terminal's folder); loaded from bindings.lua
        hyprland.bindings.enable = true;
        filePicker = {
          enable = true;
          # what the portal config said before (nixarchy's), minus its file chooser
          extraConfig = {
            default = "hyprland;gtk";
            "org.freedesktop.impl.portal.Secret" = "gnome-keyring";
          };
        };
        # Not defaultFileManager.enable: it makes Home Manager own ~/.config/mimeapps.list, which the
        # GNOME entry's home lacks, so booting GNOME would delete it. Same effect, Hyprland-only:
      };
      xdg.configFile."hyprland-mimeapps.list".text = ''
        # Read before mimeapps.list in Hyprland sessions only. The browser lines are nixarchy's:
        # links go through omarchy-launch-browser to the running default browser.
        [Default Applications]
        x-scheme-handler/http=omarchy-browser.desktop
        x-scheme-handler/https=omarchy-browser.desktop
        inode/directory=com.thisisgm.flea.desktop
      '';
      # "Show in folder" from apps
      xdg.dataFile."dbus-1/services/org.freedesktop.FileManager1.service".text = ''
        [D-BUS Service]
        Name=org.freedesktop.FileManager1
        Exec=${config.programs.flea.package.fhs}/bin/flea-fhs /usr/lib/flea/flea-filemanager1
      '';
      # Hyper+R (keyd's files chord; bindings.lua has it on Nautilus) opens home in Flea
      xdg.configFile."hypr/flea-binds.lua".text = lib.mkAfter ''
        hl.unbind("${H}R")
        o.bind("${H}R", "Home folder", { launch = '${lib.getExe config.programs.flea.package} --gui "$HOME"' })
      '';
    };
}
