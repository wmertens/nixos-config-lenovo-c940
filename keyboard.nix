# TODO add keyd group + palm rejection in nixpkgs; add support in stage1
{ config, ... }:
let
  # app layer ",": Omarchy's Super+Space menu
  launch = "M-space";
  # app layer "p": Hyprspace's desktop overview (Hyper+O, bound in nixarchy.nix)
  overview = "M-A-C-S-o";
  # macro+S: Chrome new window (Hyper+S in hypr bindings.lua)
  newtab = "M-A-C-S-s";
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
