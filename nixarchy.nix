# The "nixarchy" boot entry: Omarchy 4.6 vendored for NixOS, https://github.com/olafkfreund/nixarchy
{ config, flakeInputs, lib, pkgs, nixarchyPkgs, ... }:
let
  # The screensaver draws every glyph from JetBrainsMono, which has no half-width katakana,
  # so the matrix rain was missing glyphs. Patch: per-char fontconfig fallback (Noto CJK).
  # ponytail: drop once omacom/omarchy-screensaver falls back to other fonts itself
  omarchy = nixarchyPkgs.omarchy.override {
    omarchy-screensaver = nixarchyPkgs.nixarchy-apps.omarchy-screensaver.overrideAttrs (old: {
      cargoPatches = (old.cargoPatches or [ ]) ++ [ ./omarchy-screensaver-font-fallback.patch ];
    });
  };
  # touchscreen gestures, built against this entry's Hyprland (plugins need its exact ABI)
  hyprgrass =
    let
      src = flakeInputs.hyprgrass;
    in
    (pkgs.callPackage "${src}/nix/default.nix" {
      hyprlandPlugins = pkgs.hyprlandPlugins.override { hyprland = config.programs.hyprland.package; };
      wf-touch = pkgs.callPackage "${src}/nix/wf-touch.nix" { };
      tag = "hl-0.57.0";
      commit = src.shortRev;
    }).overrideAttrs
      (o: {
        # claim_fingers: stop 3-finger swipes from selecting text in the window under them (proposed upstream)
        # super-pinch: a touchpad pinch with Super held (the magnifier, home/default.nix) or with 3+ fingers (window
        # sizes, touch.lua) no longer reaches the window
        # unload: replacing the plugin in a running Hyprland (a rebuild + switch) no longer aborts it
        # pinch-vs-swipe: a touchscreen swipe whose fingers drift together stayed a pinch too, and the pinch won
        # border-offset: long-press resize on a border hit-tested a screen-local point against global window
        # positions, so it never hit on a monitor not at 0,0 (eDP-1 sits below DP-2)
        patches = (o.patches or [ ]) ++ [
          ./hyprgrass-claim-fingers.patch
          ./hyprgrass-unload.patch
          ./hyprgrass-super-pinch.patch
          ./hyprgrass-border-offset.patch
          ./hyprgrass-pinch-vs-swipe.patch
        ];
      });
  # macOS genie minimize/restore, drawn by the compositor (no resizing, no screen capture). The dock (wmertens.dock)
  # drives it: the minimize wrapper asks the dock for the tile, the dock calls `hyprctl genie restore`.
  hypr-genie =
    (pkgs.hyprlandPlugins.override { hyprland = config.programs.hyprland.package; }).mkHyprlandPlugin {
      pluginName = "hypr-genie";
      version = "1.5.2";
      src = flakeInputs.hypr-genie;
      # ported to Hyprland 0.57's internals (upstream targets 0.56), minus the desktop slide and the hook for apps'
      # own minimize buttons, which went to ~/.local/bin/genie-minimize
      patches = [ ./hypr-genie-hyprland-0.57.patch ];
      buildPhase = "runHook preBuild; make genie.so; runHook postBuild";
      installPhase = "runHook preInstall; install -Dm755 genie.so $out/lib/libhypr-genie.so; runHook postInstall";
      meta = {
        description = "macOS-style genie minimize and restore for Hyprland";
        homepage = "https://github.com/parasharkhangembam-ctrl/hypr-genie";
        license = lib.licenses.mit;
      };
    };
  # the workspace overview (touch.lua)
  hyprspace =
    (pkgs.hyprlandPlugins.override { hyprland = config.programs.hyprland.package; }).hyprspace.overrideAttrs
      {
        src = flakeInputs.hyprspace;
        # sent upstream (KZDKM/Hyprspace), drop once merged: touchpad-scroll #250, reveal-tiles #251, lua-is-open #252;
        # events to replace the drop/show/hide hooks: #253
        patches = [
          # drag a desktop onto another to move it there (hyprspace_workspace_drop, home/default.nix)
          ./hyprspace-drag-reorder.patch
          # revealTiles: thumbnails stay put while the panel opens, it uncovers them: moving ones shimmer
          ./hyprspace-reveal-tiles.patch
          # hl.plugin.overview.is_open()
          ./hyprspace-lua-is-open.patch
          # hooks hyprspace_on_show/_on_hide (home/default.nix); a window clicked to close it takes the maximize
          ./hyprspace-click-maximize.patch
          # touchpad scrolling over the desktop switches one desktop per stretch, not one per event
          ./hyprspace-touchpad-scroll.patch
          # empty desktops fill in from the start of the monitor's block of ten, not from 1
          ./hyprspace-monitor-block.patch
        ];
      };
in
{
  imports = [
    flakeInputs.nixarchy.nixosModules.nixarchy
    ./flea.nix
    # what nixarchy-apply copies in from ~/.config/nixarchy (the app picker's selection)
    ./nixarchy-apps.nix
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

  environment.systemPackages = [
    pkgs.nvtopPackages.full
    # ponytail: sniffs Ollama's plain-HTTP stream on loopback; a logging proxy if this ever needs to see requests too
    (pkgs.writeShellScriptBin "ollama-watch" ''
      # live text (reasoning + answer) of whatever is talking to Ollama, native or OpenAI-style API
      sudo ${pkgs.tcpdump}/bin/tcpdump -i lo -l -A -s0 'tcp src port 11434' 2>/dev/null |
        ${pkgs.gnugrep}/bin/grep --line-buffered -ao '{"\(id\|model\)".*}' |
        ${pkgs.jq}/bin/jq --unbuffered -Rrj 'fromjson? | (.choices[0].delta // .message // .)
          | (.reasoning // .thinking // "") + (.content // .response // "")'
    '')
  ];

  programs.nixarchy = {
    enable = true;
    package = omarchy;
    user = "wmertens";
    displayManager = false;
    # this repo, for nixarchy-apply and omarchy-update (nh picks nixosConfigurations.<hostname>)
    flake = "/home/wmertens/Projects/wout-config";
    localAi.enable = true;
  };

  # The stock themes' wallpapers: Omarchy 4.6 moved them out of its tree into a package that installs
  # <theme>/backgrounds/ under /usr/share/omarchy/themes; nixarchy skips it, so themes got a generated logo.
  # omarchy-theme-set reads this variable for that path.
  # ponytail: drop once nixarchy packages omarchy-themes-backgrounds itself
  environment.sessionVariables.OMARCHY_PACKAGED_THEMES_PATH =
    let src = flakeInputs.omarchy-themes-backgrounds;
    in pkgs.runCommand "omarchy-themes-backgrounds" { } ''
      for t in ${src}/*/; do
        t=$(basename "$t"); mkdir -p $out/$t; ln -s ${src}/$t $out/$t/backgrounds
      done
    '';

  # nixarchy's part of the home, on top of ours (flake.nix)
  home-manager.users.wmertens = {
    imports = [ flakeInputs.nixarchy.homeManagerModules.nixarchy ];
    programs.nixarchy.enable = true;
    programs.nixarchy.package = omarchy;

    # Omarchy's own low-battery warning (10%, a 30s toast) with a sound; its sample hook looks in /usr/share
    xdg.configFile."omarchy/hooks/battery-low.d/play-warning-sound" = {
      executable = true;
      text = ''
        #!/bin/sh
        exec ${pkgs.pipewire}/bin/pw-play ${pkgs.sound-theme-freedesktop}/share/sounds/freedesktop/stereo/dialog-warning.oga
      '';
    };
    # After that warning nothing more came until upower's CriticalPowerAction (UPower.conf: hybrid sleep at 2%).
    # This follows upower's warning level for the whole system: critical (5%) stays on screen with a sound until
    # plugged in, action (2%) says it sleeps now. Event-driven: gdbus monitor prints each change.
    systemd.user.services.battery-critical = {
      Unit.Description = "Critical battery warnings";
      Install.WantedBy = [ "graphical-session.target" ];
      Unit.PartOf = [ "graphical-session.target" ];
      Unit.After = [ "graphical-session.target" ];
      Service.Restart = "always";
      Service.RestartSec = 10;
      # omarchy-notification-send: from the session's PATH, which uwsm puts in the user manager
      Service.ExecStart = toString (pkgs.writeShellScript "battery-critical" ''
        dev=/org/freedesktop/UPower/devices/DisplayDevice
        get() {
          ${pkgs.glib}/bin/gdbus call --system --dest org.freedesktop.UPower --object-path $dev \
            --method org.freedesktop.DBus.Properties.Get org.freedesktop.UPower.Device "$1" |
            ${pkgs.gnused}/bin/sed -E 's/.*[< ]([0-9]+)[.0-9]*>.*/\1/'  # (<uint32 4>,) -> 4, (<20.0>,) -> 20
        }
        sound() { ${pkgs.pipewire}/bin/pw-play ${pkgs.sound-theme-freedesktop}/share/sounds/freedesktop/stereo/$1.oga & }
        # 1 none, 2 discharging (UPS only), 3 low (20%), 4 critical (5%), 5 action (2%)
        act() {
          case $1 in
            4) omarchy-notification-send --sticky -u critical -g 󰂃 "Battery critical" \
                 "$(get Percentage)% left: plug in now. At 2% the laptop goes to sleep."
               sound dialog-warning ;;
            5) omarchy-notification-dismiss "Battery critical"
               omarchy-notification-send --sticky -u critical -g 󰂎 "Battery empty" "Going to sleep now."
               sound suspend-error ;;
            1) omarchy-notification-dismiss "Battery critical"; omarchy-notification-dismiss "Battery empty" ;;
          esac
        }
        re="'WarningLevel': <uint32 ([0-9]+)>"
        act "$(get WarningLevel)"
        ${pkgs.glib}/bin/gdbus monitor --system --dest org.freedesktop.UPower --object-path $dev |
          while read -r line; do
            [[ $line =~ $re ]] && act "''${BASH_REMATCH[1]}"
          done
      '');
    };
    # loaded from input.lua (home/default.nix)
    xdg.configFile."hypr/touch.lua".text = ''
      hl.plugin.load("${hyprgrass}/lib/libhyprgrass.so")
      hl.plugin.load("${hyprspace}/lib/libhyprspace.so")
      hl.plugin.load("${hypr-genie}/lib/libhypr-genie.so")
      -- the current desktop's thumbnail gets a border in the theme's accent (Hyprspace's default: 1px of 25% white)
      local accent = "88c0d0"
      local f = io.open(os.getenv("HOME") .. "/.local/state/omarchy/current/theme/colors.toml")
      if f then
        accent = f:read("*a"):match("\naccent%s*=%s*[\"']#?(%x%x%x%x%x%x)") or accent
        f:close()
      end
      hl.config({
        plugin = {
          hyprgrass = { sensitivity = 4.0, claim_fingers = 3 },
          -- the panel can't be panned by touch, so thumbnails small enough that ~7 desktops fit the
          -- screen width; tapping one switches to it and closes the overview
          -- disableGestures: its own 3-finger touchpad swipe; the gestures here do that
          -- autoDrag off: a touch on a window starts dragging it, and closing the overview mid-swipe
          -- leaves it stuck mid-drag (unsnapped until Escape)
          -- affectStrut off: the panel covers the top of the desktop instead of pushing every desktop's windows down,
          -- which made the thumbnails jump; revealTiles: the opening panel uncovers them instead of sliding them
          overview = { panelHeight = 180, exitOnSwitch = true, disableGestures = true, autoDrag = 0, affectStrut = 0, revealTiles = 1,
            workspaceBorderSize = 3, workspaceActiveBorder = "rgba(" .. accent .. "ff)" },
        },
        -- a desktop swipe completes past 15% of the screen instead of 50% (touchpad too)
        gestures = { workspace_swipe_cancel_ratio = 0.15 },
      })
      -- 3 fingers move you around, 4 fingers carry the window, a pinch of 3 or more resizes it.
      -- Touchpad swipes act once, at the end, by their main direction, and only past min_swipe: Hyprland picks a
      -- swipe's direction after 5 units, so a wobble would fire it. (hyprgrass's touchscreen swipes have a threshold.)
      -- ponytail: libinput's accelerated units, the scale of gestures.workspace_swipe_distance (300 = a whole desktop)
      local min_swipe = 100
      local function swipe(act)
        local x, y = 0, 0
        return {
          start = function() x, y = 0, 0 end,
          update = function(e) x, y = x + e.delta.x, y + e.delta.y end,
          finish = function(e)
            if e.cancelled or math.max(math.abs(x), math.abs(y)) < min_swipe then return end
            if math.abs(x) > math.abs(y) then act(x < 0 and "l" or "r") else act(y < 0 and "u" or "d") end
          end,
        }
      end

      -- 3-finger swipe left/right: desktops, following the fingers (touchpad: input.lua)
      hl.plugin.hyprgrass.gesture({
        pattern = { kind = "swipe", fingers = 3, direction = "horizontal" },
        action = "workspace",
      })
      -- 3-finger swipes up/down move through three levels:
      -- Omarchy's menu (up), the desktop, overview of all desktops (down; tap a desktop to go there).
      -- on every monitor at once ("all"); one closing by itself closes the rest (hyprspace_on_hide, home/default.nix)
      local function overview_open() return hl.plugin.overview.is_open() end
      local function menu_open()
        local p = io.popen(os.getenv("OMARCHY_PATH") .. "/bin/omarchy-shell shell openPanels 2>/dev/null")
        local panels = p:read("*a")
        p:close()
        return panels:find("omarchy.menu", 1, true) ~= nil
      end
      local function toggle_menu() hl.dispatch(hl.dsp.global("omarchy:menu.root")) end
      local function down()
        if menu_open() then toggle_menu() elseif not overview_open() then hl.plugin.overview.open("all") end
      end
      local function up()
        if overview_open() then hl.plugin.overview.close("all") elseif not menu_open() then toggle_menu() end
      end
      -- a mostly sideways swipe that Hyprland took as vertical does nothing
      hl.gesture({ fingers = 3, direction = "vertical", action = swipe(function(d)
        if d == "u" then up() elseif d == "d" then down() end
      end) })
      hl.plugin.hyprgrass.bind({ pattern = { kind = "swipe", fingers = 3, direction = "up" }, action = up })
      hl.plugin.hyprgrass.bind({ pattern = { kind = "swipe", fingers = 3, direction = "down" }, action = down })

      -- 4-finger swipe, touchpad only (4 fingers on the touchscreen set off stray touches): the window goes that way,
      -- as Super+Shift+arrows (wout_move, bindings.lua): swap, turn the split, to the monitor, to the next desktop
      hl.gesture({ fingers = 4, direction = "swipe", action = swipe(function(d) wout_move(d)() end) })

      -- Pinch with 3 or more fingers, touchpad and touchscreen: window size levels, one step per pinch,
      -- minimized (dock) < normal < zoomed < fullscreen. Spread grows, pinched shrinks; Hyprland and hyprgrass both
      -- call spreading "pinchin". (zoom: wout_zoom in bindings.lua; fullscreen toggles, so leaving it lands back on
      -- zoomed; a window maximized some other way, e.g. a titlebar double-click, steps through maximized as before)
      -- The hyprgrass super-pinch patch keeps these pinches from also reaching the window.
      local function fs(mode) hl.dispatch(hl.dsp.window.fullscreen({ mode = mode })) end
      local function grow()
        -- on an empty desktop: undock the last minimized window (wmertens.dock). Checked by window
        -- count, since a just-minimized window can stay the active one.
        local ws = hl.get_active_workspace()
        if ws and (ws.windows or 0) == 0 then hl.exec_cmd("omarchy-shell -q omarchy.dock restoreLast") return end
        local w = hl.get_active_window()
        if not w then return end
        if w.fullscreen == 0 then
          if wout_zoom.is(w) then fs("fullscreen") else wout_zoom.on(w) end
        elseif w.fullscreen == 1 then fs("fullscreen") end
      end
      local function shrink()
        local w = hl.get_active_window()
        if not w then return end
        if w.fullscreen == 0 then
          if wout_zoom.is(w) then wout_zoom.off(w) else hl.exec_cmd("omarchy-hyprland-window-minimize") end
        elseif wout_zoom.is(w) then fs("fullscreen")
        else fs("maximized") end
      end
      for fingers = 3, 5 do
        hl.gesture({ fingers = fingers, direction = "pinchin", action = grow })
        hl.gesture({ fingers = fingers, direction = "pinchout", action = shrink })
        hl.plugin.hyprgrass.bind({ pattern = { kind = "pinch", fingers = fingers, direction = "pinchin" }, action = grow })
        hl.plugin.hyprgrass.bind({ pattern = { kind = "pinch", fingers = fingers, direction = "pinchout" }, action = shrink })
      end
      -- Hyper+O (keyd asdf+P) toggles it
      hl.bind("SUPER + CTRL + ALT + SHIFT + O", function() hl.plugin.overview.toggle("all") end, { description = "Desktop overview" })
    '';
  };
}
