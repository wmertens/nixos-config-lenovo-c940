# TODO add keyd group + palm rejection in nixpkgs; add support in stage1
{ config, ... }:
let
  # app layer "," taps Super for GNOME's overview; on Hyprland (nixarchy) it opens Omarchy's Super+Space menu
  launch = if config.programs.hyprland.enable then "M-space" else "macro(leftmeta)";
  # app layer "p": desktop overview, GNOME's or Hyprspace's (Hyper+O, bound in nixarchy.nix)
  overview = if config.programs.hyprland.enable then "M-A-C-S-o" else "macro(leftmeta)";
  # macro+S: Chrome new window; Hyper+S in hypr bindings.lua, on GNOME raise Chrome (Hyper+C), wait, Ctrl+N. Not perfect.
  newtab = if config.programs.hyprland.enable then "M-A-C-S-s" else "macro(M-A-C-S-c 100ms C-n)";
in
{
  # make palm rejection work with keyd
  environment.etc."libinput/local-overrides.quirks".text = ''
    [Serial Keyboards]
    MatchUdevType=keyboard
    MatchName=keyd virtual keyboard
    AttrKeyboardIntegration=internal
  '';

  # keyd's socket (keyd listen/bind, used by the bar indicator) is group keyd; keyd needs CAP_SETGID to set it.
  # ponytail: socket access is root-equivalent (keyd bind can add command() actions); wmertens is wheel anyway
  users.groups.keyd.members = [ "wmertens" ];
  systemd.services.keyd.serviceConfig.CapabilityBoundingSet = [ "CAP_SETGID" ];
  # keyd exits 15 on SIGTERM; a stop (keyd-toggle) is not a failure
  systemd.services.keyd.serviceConfig.SuccessExitStatus = 15;
  # keyd off/on (Super+Ctrl+Esc, keyd-toggle) without a password
  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      if (action.id == "org.freedesktop.systemd1.manage-units" && action.lookup("unit") == "keyd.service" && subject.user == "wmertens")
        return polkit.Result.YES;
    });
  '';

  services.keyd = {
    enable = true;
    keyboards = {
      default = {
        ids = [ "*" ];
        # https://github.com/rvaiya/keyd/blob/master/docs/keyd.scdoc
        # play with it by
        # sudo bash -c 'cd /etc/keyd; cp -H default.conf t;mv -f t default.conf; chown wmertens default.conf'
        # and then edit /etc/keyd/default.conf + restart keyd
        # (be sure to retain the ids section at the top!)
        extraConfig = builtins.replaceStrings [ "__LAUNCH__" "__OVERVIEW__" "__NEWTAB__" ] [ launch overview newtab ] (
          builtins.readFile ./keyd.conf
        );
      };
    };
  };
}
