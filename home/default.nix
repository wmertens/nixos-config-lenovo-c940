{
  config,
  pkgs,
  lib,
  flakeInputs,
  osConfig ? null,
  ...
}:

let
  user = "wmertens";

  # Every minimize goes through the dock (wmertens.dock) and hypr-genie; see the script.
  minimize-wrapper = pkgs.writeShellScriptBin "omarchy-hyprland-window-minimize" (
    builtins.readFile ./omarchy-dock/minimize.sh
  );
  mainHost = "wmertens-nixos";

  # Kdenlive MCP server: edits .kdenlive project files and renders with melt; works with stock Kdenlive.
  # ponytail: not in nixpkgs, so built from the PyPI wheel here
  kdenlive-mcp = pkgs.python3Packages.buildPythonApplication rec {
    pname = "kdenlive_mcp_server";
    version = "0.1.3";
    format = "wheel";
    src = pkgs.fetchPypi {
      inherit pname version format;
      dist = "py3";
      python = "py3";
      hash = "sha256-gl6x71lWgfEoTyV8SW8CYuyFLHQTBdqI9FY0uXh+GwA=";
    };
    dependencies = with pkgs.python3Packages; [
      click
      mcp_1 # needs mcp<2
      prompt-toolkit
    ];
    makeWrapperArgs = [
      "--prefix"
      "PATH"
      ":"
      (lib.makeBinPath [
        pkgs.mlt
        pkgs.ffmpeg
      ])
    ];
    pythonImportsCheck = [ "kdenlive_mcp_server.server" ];
    meta.mainProgram = "kdenlive-mcp";
  };
in
rec {
  imports = [ flakeInputs.pnpm-nix-provider.homeManagerModules.default ];

  # pnpm materializes node_modules from the Nix store; impure host-builds
  # whatever the sandbox can't (network postinstalls), transparently.
  programs.pnpm-nix-provider = {
    enable = true;
    impure = true;
  };

  # standalone only: the system Home Manager (nixarchy.nix) uses the system's packages, which allow unfree
  nixpkgs.config = lib.mkIf (osConfig == null) {
    # permittedInsecurePackages = [ "electron-11.5.0" ];
    allowUnfreePredicate =
      pkg:
      builtins.elem (lib.getName pkg) [
        "google-chrome"
        "slack"
        "vscode-extension-ms-vsliveshare-vsliveshare"
        "vscode"
        "cursor"
        "cuda_cudart"
        "antigravity"
        "claude-code"
        "codex"
      ];
  };

  programs.nix-index.enable = true;
  programs.command-not-found.enable = false;

  #wayland.windowManager.hyprland.enable = true; # enable Hyprland

  #services.pulseeffects.enable = true;

  # we use the one from the flake
  # programs.home-manager.enable = true;

  #  programs.go.enable = true;

  # Uses quite a lot of cpu for an idle service
  # services.keybase.enable = true;
  # services.kbfs.enable = true;

  # eID
  xdg.configFile."chromium/NativeMessagingHosts/eu.webeid.json".source =
    "${pkgs.web-eid-app}/share/web-eid/eu.webeid.json";
  xdg.configFile."google-chrome/NativeMessagingHosts/eu.webeid.json".source =
    "${pkgs.web-eid-app}/share/web-eid/eu.webeid.json";

  # Omarchy dock clone (built-in + open-window dots, name on hover, macOS zoom). Out-of-store so edits need no rebuild,
  # but the shell does not see edits through this link: run omarchy-restart-shell after one.
  xdg.configFile."omarchy/plugins/wmertens.dock".source =
    config.lib.file.mkOutOfStoreSymlink "/home/${user}/Projects/wout-config/home/omarchy-dock";
  # bar widget: keyd on/off, Colemak/qwerty, caps, active layer (needs the keyd group, keyboard.nix)
  xdg.configFile."omarchy/plugins/wmertens.keyd".source =
    config.lib.file.mkOutOfStoreSymlink "/home/${user}/Projects/wout-config/home/omarchy-keyd";
  # bar widget: time to the next meeting, and a blinking full-screen alert before online ones
  xdg.configFile."omarchy/plugins/wmertens.next-meeting".source =
    config.lib.file.mkOutOfStoreSymlink "/home/${user}/Projects/wout-config/home/omarchy-next-meeting";
  # bar widget: the borg backup (backup.nix) while it runs, and a warning when the last one is over two days old
  xdg.configFile."omarchy/plugins/wmertens.backup".source =
    config.lib.file.mkOutOfStoreSymlink "/home/${user}/Projects/wout-config/home/omarchy-backup";

  # Slack-tab hotkey: the unpacked extension (load ~/.config/slack-tab-extension in each Chrome profile) pings this host
  xdg.configFile."slack-tab-extension".source = ./slack-tab-extension;
  xdg.configFile."google-chrome/NativeMessagingHosts/wout.slack_tab.json".text = builtins.toJSON {
    name = "wout.slack_tab";
    description = "Slack tab hotkey";
    path = "${pkgs.wout-scripts}/bin/slack-tab";
    type = "stdio";
    allowed_origins = [ "chrome-extension://bdjeadilbdpgkphifmgcomoooikbodof/" ];
  };

  programs.vscode = {
    enable = true;
    profiles.default.extensions = with pkgs.vscode-extensions; [ ms-vsliveshare.vsliveshare ];
  };

  programs.autojump.enable = true;

  programs.direnv.enable = true;

  programs.git = {
    enable = true;
    settings = {
      user = {
        email = "Wout.Mertens@gmail.com";
        name = "Wout Mertens";
      };
      merge.ff = "false";
      pull.ff = "only";
      #commit.gpgsign = true;
      init.defaultBranch = "main";
    };
  };
  #// ssh
  #  //

  home.file.".inputrc".source = ./inputrc;
  home.file.".screenrc".source = ./screenrc;
  home.file.".vimrc".source = ./vimrc;
  home.file.".local/share/gnome-shell/extensions/typer@wout".source = ./typer-extension;
  home.file.".ssh/config" = {
    target = ".ssh/config_source";
    onChange = "cp -f ~/.ssh/config_source ~/.ssh/config && chmod 400 ~/.ssh/config";
    text =
      let
        base = builtins.readFile ./ssh_config;
        extra =
          if builtins.pathExists ./secrets/ssh_config then builtins.readFile ./secrets/ssh_config else "";
      in
      ''
        # managed by home-manager
        ${base}
        ${extra}'';
  };

  # run-or-raise gnome extension
  home.file.".config/run-or-raise/shortcuts.conf".text = ''
    # managed by home-manager
    # The shortcuts may be defined in two ways:
    #
    # 1. Run-or-raise form: shortcut,launch-command,[wm_class],[title]
    #        * wm_class and title are optional and case sensitive
    #        * if none is set, lowercased launch-command is compared with lowercased windows wm_classes and titles
    #
    # 2. Run only form: shortcut,calculate 
    #
    # How to know wm_class? Alt+f2, lg, "windows" tab (at least on gnome)

    # This line cycles any firefox window (matched by "firefox" in the window title) OR if not found, launches new firefox instance.
    # <Super>f,firefox,,
    # This line cycles any open gnome-terminal (matched by wm_class = Gnome-terminal on Ubuntu 17.10) OR if not found, launches new one.
    #<Super>r,gnome-terminal,Gnome-terminal,

    # You may use regular expression in title or wm_class.
    # Just put the regular expression between slashes. 
    # E.g. to jump to pidgin conversation window you may use this line
    # (that means any windows of wm_class Pidgin, not containing the title Buddy List)"
    # <Super>KP_1,pidgin,Pidgin,/^((?!Buddy List).)*$/

    # Have the mail always at numpad-click.
    # <Super>KP_2,chromium-browser --app=https://mail.google.com/mail/u/0/#inbox

    <Super><Ctrl><Alt><Shift>Q,sqlitebrowser,,SQLite
    <Super><Ctrl><Alt><Shift>K,code,code,,
    # <Super><Ctrl><Alt><Shift>K,cursor,cursor,,
    <Super><Ctrl><Alt><Shift>A,gnome-system-monitor,,
    # <Super><Ctrl><Alt><Shift>T,konsole,org.kde.konsole,
    <Super><Ctrl><Alt><Shift>T,ghostty,com.mitchellh.ghostty,
    # <Super><Ctrl><Alt><Shift>T,kitty,kitty

    # =============
    # Run only form
    # =============


    # Search emoji/unicode, typed into the focused window via the typer@wout extension
    <Super>period,${pkgs.wout-scripts}/bin/emoji

    # focus the Slack tab in whichever Chrome profile has it
    <Super><Ctrl><Alt><Shift>g,${pkgs.wout-scripts}/bin/slack-tab

    # new terminal window (keyd macro+G)
    <Super><Ctrl><Alt><Shift>D,ghostty +new-window
    # keyd sends this for KF+D
    <Super><Ctrl><Alt><Shift>C,${pkgs.google-chrome}/bin/google-chrome-stable,google-chrome
    <Super><Ctrl><Alt><Shift>W,${pkgs.google-chrome}/bin/google-chrome-stable --profile-directory=Default --app-id=hnpfjngllnobngcgfapefoaidbinmjnm,chrome-hnpfjngllnobngcgfapefoaidbinmjnm-Default,WhatsApp
    <Super><Ctrl><Alt><Shift>B,${pkgs.google-chrome}/bin/google-chrome-stable --profile-directory=Default --app-id=fmpnliohjhemenmnlpbfagaolkdacoja,/^chrome-fmpnliohjhemenmnlpbfagaolkdacoja-/,
    <Super><Ctrl><Alt>A,${pkgs.google-chrome}/bin/google-chrome-stable --profile-directory=Default --app-id=cinhimbnkkaeohfgghhklpknlkffjgod,chrome-cinhimbnkkaeohfgghhklpknlkffjgod-Default,YouTube Music

    # Blank lines are allowed. Line starting with "#" means a comment.
    # Now delete these shortcuts and put here yours.
    # How to know wm_class? Alt+f2, lg, "windows" tab (at least on Ubuntu 17.10)
  '';

  # Hyprland (nixarchy boot entry): the run-or-raise shortcuts above, cycling via the raise script.
  # force: `omarchy refresh hyprland` replaces these with its templates; a switch puts them back
  home.file.".config/hypr/bindings.lua".force = true;
  home.file.".config/hypr/bindings.lua".text =
    let
      H = "SUPER + CTRL + ALT + SHIFT + ";
      raise = "${pkgs.wout-scripts}/bin/raise";
      chrome =
        app: "${pkgs.google-chrome}/bin/google-chrome-stable --profile-directory=Default --app-id=${app}";
      bind =
        keys: desc: cmd:
        ''o.bind("${keys}", "${desc}", [[${cmd}]])'';
      sole =
        keys: desc: class: cmd:
        bind keys desc "${raise} '${class}' ${cmd}";
      minimizer =
        keys: name: app:
        ''minimizer("${keys}", "${name}", "chrome-${app}-Default", [[${chrome app}]])'';
    in
    ''
      -- managed by home-manager
      -- Omarchy's envs.lua puts its own bin first on PATH, which hid the genie minimize wrapper behind its script
      hl.env("PATH", "${minimize-wrapper}/bin:" .. os.getenv("OMARCHY_PATH") .. "/bin:" .. os.getenv("PATH"))
      ${sole "${H}T" "Terminal" "ghostty" "ghostty"}
      -- ${sole "${H}K" "Code" "^code$" "code"}
      ${sole "${H}K" "Claude" "^chrome-fmpnliohjhemenmnlpbfagaolkdacoja-" (
        chrome "fmpnliohjhemenmnlpbfagaolkdacoja"
      )}
      ${sole "${H}Q" "SQLite" "sqlitebrowser" "sqlitebrowser"}
      ${bind "${H}A" "System monitor" "omarchy-launch-or-focus-tui btop"}
      ${bind "${H}D" "New terminal window" "ghostty +new-window"}
      -- minimizer: a floating window; the key minimizes it to the dock when focused, else brings it here
      local function minimizer(keys, name, class, cmd)
        hl.window_rule({ match = { class = "^" .. class .. "$" }, float = true, center = true, size = "monitor_w*0.7 monitor_h*0.7" })
        o.bind(keys, name, function()
          local w = hl.get_windows({ class = class })[1]
          if not w then return hl.exec_cmd(cmd) end
          local cur = hl.get_active_window()
          if cur and cur.address == w.address then return hl.exec_cmd("omarchy-hyprland-window-minimize") end
          local target = "address:" .. w.address
          hl.dispatch(hl.dsp.window.move({ workspace = tostring(hl.get_active_workspace().id), window = target }))
          hl.dispatch(hl.dsp.focus({ window = target }))
          hl.dispatch(hl.dsp.window.alter_zorder({ mode = "top", window = target }))
        end)
      end
      ${minimizer "${H}W" "WhatsApp" "hnpfjngllnobngcgfapefoaidbinmjnm"}
      ${minimizer "SUPER + CTRL + ALT + A" "YouTube Music" "cinhimbnkkaeohfgghhklpknlkffjgod"}
      -- Omarchy's Hyper+C starts a screen recording; it's Chrome here
      hl.unbind("SUPER + SHIFT + CTRL + ALT + C") -- Omarchy's modifier order; unbind matches it literally
      ${sole "${H}C" "Chrome" "^google-chrome$" "${pkgs.google-chrome}/bin/google-chrome-stable"}
      -- new Chrome window (launches Chrome if it isn't running)
      ${bind "${H}S" "Chrome: new window" "${pkgs.wout-scripts}/bin/chrome-new-window"}
      ${bind "${H}G" "Slack" "${pkgs.wout-scripts}/bin/slack-tab"}
      ${bind "SUPER + PERIOD" "Emoji" "${pkgs.wout-scripts}/bin/emoji"}
      -- keyd off/on; raw keys so it works either way (physical Ctrl and Esc pass through keyd)
      ${bind "SUPER + CTRL + ESCAPE" "keyd off/on" "${pkgs.wout-scripts}/bin/keyd-toggle"}
      -- the picker (rofi on XWayland) floats pinned above everything, centered
      hl.window_rule({ match = { class = "^[Rr]ofi$" }, float = true, pin = true, center = true })
      -- volume keys go past 100% (to 150%), like GNOME's over-amplification
      for _, k in ipairs({ "XF86AudioRaiseVolume", "XF86AudioLowerVolume" }) do hl.unbind(k) end
      o.bind("XF86AudioRaiseVolume", "Volume up", "${pkgs.wout-scripts}/bin/volume-boost raise", { locked = true, repeating = true })
      o.bind("XF86AudioLowerVolume", "Volume down", "${pkgs.wout-scripts}/bin/volume-boost lower", { locked = true, repeating = true })

      -- GNOME shortcuts (dconf) carried over
      -- Window cycling in a fixed order (when each window opened). Omarchy's Alt+Tab raises the window it
      -- focuses, which reorders Hyprland's window list, so going backwards ping-pongs between two windows.
      local function cycle(step, same_app)
        return function()
          local cur = hl.get_active_window()
          if not cur or not cur.workspace then return end
          local ws = {}
          for _, w in ipairs(cur.workspace:get_windows()) do
            if w.mapped and (not same_app or w.class == cur.class) then table.insert(ws, w) end
          end
          table.sort(ws, function(a, b) return tonumber(a.stable_id, 16) < tonumber(b.stable_id, 16) end)
          for i, w in ipairs(ws) do
            if w.address == cur.address then
              hl.dispatch(hl.dsp.focus({ window = "address:" .. ws[(i - 1 + step) % #ws + 1].address }))
              hl.dispatch(hl.dsp.window.bring_to_top())
              return
            end
          end
        end
      end
      -- keyd app layer: m/. previous/next window, u/o previous/next window of the same app (GNOME's Alt+`)
      for _, k in ipairs({ "ALT + TAB", "ALT + SHIFT + TAB" }) do hl.unbind(k) end
      o.bind("ALT + TAB", "Next window", cycle(1))
      o.bind("ALT + SHIFT + TAB", "Previous window", cycle(-1))
      o.bind("ALT + grave", "Next window of app", cycle(1, true))
      o.bind("ALT + SHIFT + grave", "Previous window of app", cycle(-1, true))
      -- Super+Shift+arrows (keyd z+x+c+v + ijkl): swap with the tile that way; with none there, turn a stacked pair
      -- side by side (or the reverse) with the window on that side; else move to the monitor that way; else, sideways,
      -- to the next desktop, entering from the far monitor. Left of desktop 1 is a new empty one after the last used.
      local function slot_of(ws) return (ws.id - 1) % o.workspaces.slots + 1 end
      local function swap_or_monitor(d)
        return function()
          local w = hl.get_active_window()
          if not w or not w.workspace then return end
          local x1, y1, x2, y2 = w.at.x, w.at.y, w.at.x + w.size.x, w.at.y + w.size.y
          -- Lua can't see dwindle's split tree: a tile within our width is stacked with us, one within our height is beside us
          -- ponytail: an even 2x2 grid is both, so it isn't turned
          local stacked, beside, first
          for _, t in ipairs(w.workspace:get_windows()) do
            if t.mapped and not t.floating and t.address ~= w.address then
              local tx1, ty1, tx2, ty2 = t.at.x, t.at.y, t.at.x + t.size.x, t.at.y + t.size.y
              local h, v = tx1 < x2 and x1 < tx2, ty1 < y2 and y1 < ty2 -- overlap horizontally/vertically
              if (d == "l" and v and tx2 <= x1) or (d == "r" and v and tx1 >= x2)
                or (d == "u" and h and ty2 <= y1) or (d == "d" and h and ty1 >= y2) then
                return hl.dispatch(hl.dsp.window.swap({ direction = d }))
              end
              if not v and tx1 >= x1 - 2 and tx2 <= x2 + 2 then stacked, first = true, y1 < ty1 end
              if not h and ty1 >= y1 - 2 and ty2 <= y2 + 2 then beside, first = true, x1 < tx1 end
            end
          end
          local sideways = d == "l" or d == "r"
          if not w.floating and w.workspace.tiled_layout == "dwindle" and stacked ~= beside and (stacked or false) == sideways then
            hl.dispatch(hl.dsp.layout("togglesplit"))
            if first ~= (d == "l" or d == "u") then hl.dispatch(hl.dsp.layout("swapsplit")) end
            return
          end
          local m = hl.get_monitor(d)
          if m then return hl.dispatch(hl.dsp.window.move({ monitor = m.name })) end
          local ws = w.workspace
          if not sideways or ws.special or ws.id < 1 then return end
          -- last: the highest desktop holding another window, on any monitor
          local here, last = slot_of(ws), 0
          for _, x in ipairs(hl.get_workspaces()) do
            if not x.special and x.id > 0 and (x.windows or 0) > (x.id == ws.id and 1 or 0) then last = math.max(last, slot_of(x)) end
          end
          -- left of the first: a new empty one after the last; right of the last, alone: round to the first
          local slot = d == "l" and (here == 1 and last + 1 or here - 1) or (here > last and 1 or here + 1)
          if slot > o.workspaces.slots or slot == here then return end
          -- entering from the far monitor in the same row (a stacked one is another row)
          local cur, far = w.monitor, nil
          local function h(mon) return mon.height / mon.scale end
          for _, mon in ipairs(hl.get_monitors()) do
            if not mon.is_mirror and mon.y < cur.y + h(cur) and cur.y < mon.y + h(mon)
              and (not far or (d == "r") == (mon.x < far.x)) then far = mon end
          end
          -- focused first, so a new desktop is made on that monitor
          hl.dispatch(hl.dsp.focus({ monitor = far.name }))
          local id = tostring(o.workspaces.workspace_id(far, slot))
          -- it comes in on the side it entered from, rightmost going left: dwindle splits the focused tile, toward
          -- the preselected side. ponytail: a stacked edge column gives it half of its top tile, not a whole column
          local edge
          for _, t in ipairs(hl.get_workspace_windows(id)) do
            if t.mapped and not t.floating and (not edge
              or (d == "l" and (t.at.x + t.size.x > edge.at.x + edge.size.x or (t.at.x + t.size.x == edge.at.x + edge.size.x and t.at.y < edge.at.y)))
              or (d == "r" and (t.at.x < edge.at.x or (t.at.x == edge.at.x and t.at.y < edge.at.y)))) then edge = t end
          end
          if edge then
            hl.dispatch(hl.dsp.focus({ workspace = id }))
            hl.dispatch(hl.dsp.focus({ window = "address:" .. edge.address }))
            hl.dispatch(hl.dsp.layout("preselect " .. (d == "l" and "r" or "l")))
          end
          hl.dispatch(hl.dsp.window.move({ workspace = id, window = "address:" .. w.address }))
          if edge then hl.dispatch(hl.dsp.focus({ window = "address:" .. w.address })) end
        end
      end
      wout_move = swap_or_monitor -- global: the 4-finger swipe (touch.lua) does the same
      for key, d in pairs({ LEFT = "l", RIGHT = "r", UP = "u", DOWN = "d" }) do
        hl.unbind("SUPER + SHIFT + " .. key)
        o.bind("SUPER + SHIFT + " .. key, "Move window " .. d .. ": swap, turn the split, or to the monitor there", swap_or_monitor(d))
      end
      -- desktops, as GNOME's defaults (keyd z+v + u/o, z+x+c+v + u/o to take the window); r±1 may open a new empty one
      o.bind("SUPER + Page_Up", "Previous desktop", hl.dsp.focus({ workspace = "r-1" }))
      o.bind("SUPER + Page_Down", "Next desktop", hl.dsp.focus({ workspace = "r+1" }))
      o.bind("SUPER + SHIFT + Page_Up", "Window to previous desktop", hl.dsp.window.move({ workspace = "r-1" }))
      o.bind("SUPER + SHIFT + Page_Down", "Window to next desktop", hl.dsp.window.move({ workspace = "r+1" }))
      -- Linked desktops: when the focused monitor changes desktop, the other monitors show the same number (Omarchy
      -- gives each monitor its own 1-10, default/hypr/monitor-workspaces.lua). On the event rather than the keys, so
      -- Super+N, Page Up/Down, swipes, the overview and the bar all link. Only the focused monitor reports a change;
      -- the others following it don't. The pointer stays put.
      -- Deferred a tick: plugging in a monitor fires this from inside Hyprland's hotplug, where focusing a
      -- monitor segfaults it (0.57, 2026-12-24). By then the event's desktop must still be the focused one.
      local linking = false
      local function link(id)
        local ws, here = hl.get_active_workspace(), hl.get_active_monitor()
        if linking or not ws or ws.id ~= id or not here then return end
        local slot, pos, moved = slot_of(ws), hl.get_cursor_pos(), false
        linking = true
        for _, m in ipairs(hl.get_monitors()) do
          local a = m.active_workspace
          if m.name ~= here.name and not m.is_mirror and not (a and a.id > 0 and slot_of(a) == slot) then
            o.workspaces.focus(slot, m.name)()
            moved = true
          end
        end
        if moved then
          hl.dispatch(hl.dsp.focus({ workspace = tostring(ws.id) }))
          -- after Hyprland's own warp to the refocused monitor, which comes later
          if pos then hl.timer(function() hl.dispatch(hl.dsp.cursor.move({ x = pos.x, y = pos.y })) end, { type = "oneshot", timeout = 1 }) end
        end
        linking = false
      end
      hl.on("workspace.active", function(ws)
        local here = hl.get_active_monitor()
        if linking or not ws or ws.special or ws.id < 1 or not ws.monitor or not here or ws.monitor.name ~= here.name then return end
        local id = ws.id
        hl.timer(function() link(id) end, { type = "oneshot", timeout = 1 })
      end)
      -- A desktop dragged onto another in the overview (hyprspace-drag-reorder.patch) takes its place on every
      -- monitor, and the ones in between shift over. Renumbered rather than refilled, so windows keep their layout.
      -- ponytail: o.workspaces' record of guest desktops from an unplugged monitor isn't renumbered along
      function hyprspace_workspace_drop(from, to)
        local a, b = slot_of({ id = from }), slot_of({ id = to })
        local moves = {}
        for _, ws in ipairs(hl.get_workspaces()) do
          if not ws.special and ws.id > 0 then
            local s = slot_of(ws)
            -- s == a goes to b; the rest of a..b shifts one toward a
            if (s - a) * (s - b) <= 0 then
              moves[#moves + 1] = { ws.id, ws.id - s + (s == a and b or s + (a < b and -1 or 1)) }
            end
          end
        end
        -- change_id refuses a taken id: park them all first
        local function change(old, new) hl.dispatch(hl.dsp.workspace.change_id({ workspace = tostring(old), id = new })) end
        for i, m in ipairs(moves) do change(m[1], 100000 + i) end
        for i, m in ipairs(moves) do change(100000 + i, m[2]) end
      end
      o.bind("${H}R", "Home folder", "omarchy-launch-nautilus")
      o.bind("${H}P", "Screenshot", "omarchy-capture-screenshot") -- keyd Macro+R (Colemak P), like GNOME
      o.bind("SUPER + I", "Lock", "omarchy-system-lock")
      o.bind("CTRL + ALT + SPACE", "Search apps", "omarchy-menu toggle apps")
      o.bind("${H}V", "Clipboard history", "omarchy-shell shell toggle omarchy.clipboard")
      o.bind("${H}J", "Notification history", "omarchy-shell notifications showHistory")

      -- these replace omarchy's Emojis, idle-lock, nightlight and notification-silencing toggles (all in the omarchy menu)
      for _, k in ipairs({ "E", "I", "N", "comma" }) do hl.unbind("SUPER + CTRL + " .. k) end

      -- GNOME's keyboard move/resize: arrows, then Enter or Escape
      local function arrows(fn)
        for key, d in pairs({ LEFT = "left", RIGHT = "right", UP = "up", DOWN = "down" }) do
          hl.bind(key, fn(d), { repeating = true })
        end
        hl.bind("RETURN", hl.dsp.submap("reset"))
        hl.bind("ESCAPE", hl.dsp.submap("reset"))
        hl.bind("catchall", hl.dsp.submap("reset")) -- any other key leaves, so it can't get stuck
      end
      local step = { left = { -50, 0 }, right = { 50, 0 }, up = { 0, -50 }, down = { 0, 50 } }
      hl.define_submap("move", function() arrows(function(d) return hl.dsp.window.move({ direction = d }) end) end)
      hl.define_submap("resize", function()
        arrows(function(d) return hl.dsp.window.resize({ x = step[d][1], y = step[d][2], relative = true }) end)
      end)
      local function mode(name)
        return function()
          hl.dispatch(hl.dsp.submap(name))
          hl.exec_cmd("omarchy-notification-send -u low '" .. name .. " window: arrows, any other key to stop'")
        end
      end
      o.bind("SUPER + CTRL + G", "Move window (arrows, Esc)", mode("move"))
      o.bind("SUPER + CTRL + comma", "Resize window (arrows, Esc)", mode("resize"))

      o.bind("SUPER + CTRL + M", "Lower window", hl.dsp.window.alter_zorder({ mode = "bottom" }))
      -- Zoom: the window floats over the whole work area, so the tiles behind it still draw (Hyprland draws
      -- nothing under a maximized window). A tiled window leaves a placeholder (an empty foot) holding its tile:
      -- it opens splitting the window's tile and takes all of it once the window floats out; un-zoom puts the
      -- window back beside it and closes it, so the window gets exactly its tile back.
      -- Focusing a tiled window there (the placeholder too) un-zooms. Global: touch.lua's gestures use it.
      -- State lives in tags on the zoomed window (zoomph-<placeholder address>, zoomwas-<x_y_w_h> for a floating
      -- one), not in Lua, so it survives a config reload.
      wout_zoom = {}
      local PH = "zoom-placeholder"
      local pending = nil
      local function addr(a) return "address:" .. a end
      local function tag(w, prefix) -- the value of w's tag starting with prefix, or true for an exact match
        for _, t in ipairs(w and type(w.tags) == "table" and w.tags or {}) do
          if t == prefix then return true end
          if t:sub(1, #prefix) == prefix then return t:sub(#prefix + 1) end
        end
      end
      local function retag(w, t) hl.dispatch(hl.dsp.window.tag({ tag = t, window = addr(w.address) })) end
      function wout_zoom.is(w) return tag(w, "zoomed") == true end
      -- Focusing warps the cursor: the overview's un-zoom and re-zoom hold it in place, until the zoom is done (a tiled
      -- window's comes once its placeholder has opened). After Hyprland's own warp, which comes later.
      local held = nil
      function wout_zoom.hold_cursor() held = hl.get_cursor_pos() end
      function wout_zoom.release_cursor()
        local p = held
        held = nil
        if p then hl.timer(function() hl.dispatch(hl.dsp.cursor.move({ x = p.x, y = p.y })) end, { type = "oneshot", timeout = 1 }) end
      end
      local function fill(w)
        local m, t = w.monitor, addr(w.address)
        local r = m.reserved or {}
        if not w.floating then hl.dispatch(hl.dsp.window.float({ action = "on", window = t })) end
        -- ponytail: ignores a rotated monitor (width and height would swap)
        hl.dispatch(hl.dsp.window.resize({ window = t,
          x = math.floor(m.width / m.scale) - (r.left or 0) - (r.right or 0),
          y = math.floor(m.height / m.scale) - (r.top or 0) - (r.bottom or 0) }))
        hl.dispatch(hl.dsp.window.move({ window = t, x = m.x + (r.left or 0), y = m.y + (r.top or 0) }))
        hl.dispatch(hl.dsp.window.tag({ tag = "+zoomed", window = t }))
        hl.dispatch(hl.dsp.window.alter_zorder({ mode = "top", window = t }))
        hl.dispatch(hl.dsp.focus({ window = t }))
        wout_zoom.release_cursor()
      end
      function wout_zoom.on(w)
        if not w.monitor or wout_zoom.is(w) or w.class == PH then return end
        if w.floating then
          retag(w, "+zoomwas-" .. table.concat({ w.at.x - w.monitor.x, w.at.y - w.monitor.y, w.size.x, w.size.y }, "_"))
          return fill(w)
        end
        pending = w.address -- zoomed once its placeholder has opened next to it
        hl.exec_cmd([[${pkgs.foot}/bin/foot --app-id=zoom-placeholder sh -c 'printf "\033[?25l\n  zoomed: focus here to put it back"; exec sleep infinity']])
      end
      hl.on("window.open", function(ph)
        if not ph or ph.class ~= PH or not pending then return end
        local w = hl.get_window(addr(pending))
        pending = nil
        if not w then return hl.dispatch(hl.dsp.window.close({ window = addr(ph.address) })) end
        retag(w, "+zoomph-" .. ph.address)
        fill(w)
      end)
      function wout_zoom.off(w)
        local t, g, ph = addr(w.address), tag(w, "zoomwas-"), tag(w, "zoomph-")
        retag(w, "-zoomed")
        if g then retag(w, "-zoomwas-" .. g) end
        if ph then retag(w, "-zoomph-" .. ph) end
        if g then
          local x, y, ww, hh = g:match("^(-?%d+)_(-?%d+)_(%d+)_(%d+)$")
          if x then
            hl.dispatch(hl.dsp.window.resize({ window = t, x = tonumber(ww), y = tonumber(hh) }))
            local m = w.monitor or { x = 0, y = 0 }
            hl.dispatch(hl.dsp.window.move({ window = t, x = m.x + tonumber(x), y = m.y + tonumber(y) }))
          end
          return
        end
        ph = ph and hl.get_window(addr(ph))
        -- focus ends up where it was, unless that was the zoomed window or its placeholder: then on the window.
        -- (A new window opening, or a click on another tile, un-zooms by taking focus; it keeps it.)
        local cur = hl.get_active_window()
        local back = cur and cur.address ~= w.address and not (ph and cur.address == ph.address) and addr(cur.address) or t
        -- the window tiles in beside it, unless it has moved to another desktop
        local beside = ph and ph.workspace and w.workspace and ph.workspace.id == w.workspace.id
        if beside then hl.dispatch(hl.dsp.focus({ window = addr(ph.address) })) end
        hl.dispatch(hl.dsp.window.float({ action = "off", window = t }))
        if ph then hl.dispatch(hl.dsp.window.close({ window = addr(ph.address) })) end
        if beside then hl.dispatch(hl.dsp.focus({ window = back })) end
      end
      -- a zoomed window moved to another desktop or monitor arrives un-zoomed (after the move, which emits this midway)
      hl.on("window.move_to_workspace", function(w)
        if not wout_zoom.is(w) then return end
        local a = w.address
        hl.timer(function()
          local now = hl.get_window(addr(a))
          if now and wout_zoom.is(now) then wout_zoom.off(now) end
        end, { type = "oneshot", timeout = 1 })
      end)
      hl.on("window.active", function(w)
        if not w or w.floating or not w.workspace then return end
        for _, other in ipairs(hl.get_workspace_windows(tostring(w.workspace.id))) do
          if wout_zoom.is(other) then wout_zoom.off(other) end
        end
      end)
      -- a zoomed window that closes takes its placeholder with it
      hl.on("window.close", function(w)
        local ph = tag(w, "zoomph-")
        if ph then hl.dispatch(hl.dsp.window.close({ window = addr(ph) })) end
      end)
      o.bind("SUPER + CTRL + slash", "Toggle zoom", function()
        local w = hl.get_active_window()
        if not w then return end
        if wout_zoom.is(w) then wout_zoom.off(w) else wout_zoom.on(w) end
      end)
      -- While the overview is open every monitor's desktop shows its plain layout: Hyprspace puts back maximized and
      -- fullscreen windows itself, these un-zoom zoomed ones (hyprspace-click-maximize.patch). Closing it by clicking a
      -- window focuses that one and hands it the zoom of its desktop (Hyprspace: the maximize). A zoom waits until its
      -- desktop is the focused one again, as zooming focuses the window: on another monitor, until you go there.
      local overview_zoom = {} -- address -> true
      local function rezoom()
        -- not while it's open: un-zooming on another monitor focuses it there, which would zoom it straight back
        if hl.plugin.overview.is_open() then return end
        local ws = hl.get_active_workspace()
        for a in pairs(overview_zoom) do
          local w = hl.get_window(addr(a))
          if not w then overview_zoom[a] = nil
          elseif ws and w.workspace and w.workspace.id == ws.id then
            overview_zoom[a] = nil
            wout_zoom.on(w)
          end
        end
      end
      function hyprspace_on_show()
        local focused = hl.get_active_window()
        wout_zoom.hold_cursor()
        for _, m in ipairs(hl.get_monitors()) do
          local ws = m.active_workspace
          for _, w in ipairs(ws and hl.get_workspace_windows(tostring(ws.id)) or {}) do
            if wout_zoom.is(w) then
              overview_zoom[w.address] = true
              wout_zoom.off(w)
            end
          end
        end
        -- un-zooming a tiled window focuses it, which on another monitor moves the focus there
        local now = hl.get_active_window()
        if focused and now and now.address ~= focused.address then hl.dispatch(hl.dsp.focus({ window = addr(focused.address) })) end
        wout_zoom.release_cursor()
      end
      function hyprspace_on_hide(clicked)
        hl.plugin.overview.close("all") -- it's open on every monitor; a click or desktop switch closes only one
        wout_zoom.hold_cursor()
        if clicked then
          hl.dispatch(hl.dsp.focus({ window = addr(clicked) }))
          local c = hl.get_window(addr(clicked))
          for a in pairs(overview_zoom) do
            local w = hl.get_window(addr(a))
            if c and w and w.workspace and c.workspace and w.workspace.id == c.workspace.id then
              overview_zoom[a] = nil
              overview_zoom[clicked] = true
            end
          end
        end
        rezoom()
        if not pending then wout_zoom.release_cursor() end -- else fill() does, once the placeholder is there
      end
      hl.on("workspace.active", rezoom)
      hl.on("monitor.focused", rezoom)
      o.bind("SUPER + CTRL + ALT + M", "Minimize (to scratchpad, Super+S shows it)", hl.dsp.window.move({ workspace = "special:scratchpad", follow = false }))

      -- Screen magnifier, with omarchy's Super+Ctrl+Z (in) and Super+Ctrl+Alt+Z (reset). Not plain Ctrl: apps zoom with that.
      -- Touchpad: Super+pinch, which follows the fingers; Hyprland only gives binds the wheel, not two-finger scrolling.
      -- ponytail: Hyprland passes one notch per 300ms (binds.scroll_event_delay, shared with Super+scroll), hence the big step
      local function magnify(f)
        return function()
          local z = (hl.get_config("cursor.zoom_factor") or 1) * f
          hl.config({ cursor = { zoom_factor = z < 1.05 and 1 or math.min(z, 10) } })
        end
      end
      o.bind("SUPER + CTRL + mouse_down", "Magnify", magnify(1.4)) -- natural scrolling: down is the wheel rolled up
      o.bind("SUPER + CTRL + mouse_up", "Magnify less", magnify(1 / 1.4))
      hl.gesture({ fingers = 2, direction = "pinch", mods = "SUPER", action = "cursor_zoom", mode = "live" })

      -- Flea's keys (flea.nix), in the boot entries that have it
      pcall(require, "hypr.flea-binds")
    '';
  # Hyprland's default terminal (Super+Return, omarchy menus)
  home.file.".config/hyprland-xdg-terminals.list".text = "com.mitchellh.ghostty.desktop\n";

  home.file.".config/hypr/input.lua".force = true;
  home.file.".config/hypr/input.lua".text = ''
    -- managed by home-manager
    -- Apple wireless keyboard has no NumLock key; with NumLock on, hid_apple turns UIOJKLM into a keypad.
    -- natural scrolling for touchpad and mouse, as in GNOME (omarchy turns it off for the touchpad)
    hl.config({ input = { kb_options = "compose:menu", numlock_by_default = false, natural_scroll = true, touchpad = { natural_scroll = true },
      -- unbound, Hyprland maps touches onto the focused monitor; the panel does not say which output it is
      touchdevice = { output = "eDP-1" } } })

    -- GNOME's cursor (Adwaita), a size up; without a theme Hyprland falls back to a small, low-contrast one
    hl.env("XCURSOR_THEME", "Adwaita")
    hl.env("XCURSOR_SIZE", "32")
    hl.env("HYPRCURSOR_SIZE", "32")

    -- Omarchy 4.6 (nixarchy) binds these swipes too, and Hyprland keeps the first one registered
    -- (omarchy_default_gestures = false would drop them all, but it goes in hyprland.lua, which isn't managed here)
    for _, g in ipairs({ { 3, "left" }, { 3, "right" }, { 3, "up" }, { 3, "down" }, { 4, "left" }, { 4, "right" }, { 4, "down" } }) do
      hl.gesture({ fingers = g[1], direction = g[2], action = "unset" })
    end
    -- 3-finger swipe left/right: desktops, following the fingers (as on the touchscreen)
    hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })
    -- touch.lua, in the boot entries that have it: 3-finger up/down to Omarchy's menu and the overview (instead of
    -- Omarchy's AI console and menu), 4-finger swipes move the window, 3+ finger pinches resize it; and the touchscreen
    pcall(require, "hypr.touch")
  '';

  # Recolor the Claude app icon per Chrome profile so they're distinguishable from Default.
  # hicolor PNGs = launcher/dock; Manifest Resources = window title-bar icon (needs Chrome restart).
  # Chrome regenerates these PNGs on app updates, dropping our comment tag, so we redo it then.
  home.activation.recolorClaudeIcon = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    app=fmpnliohjhemenmnlpbfagaolkdacoja
    recolor() { # profile-dir modulate
      local p="$1" m="$2"
      for f in $HOME/.local/share/icons/hicolor/*/apps/chrome-$app-''${p// /_}.png \
               "$HOME/.config/google-chrome/$p/Web Applications/Manifest Resources/$app"/{Icons,"Icons Maskable","Trusted Icons/Icons"}/*.png; do
        [ -e "$f" ] || continue
        [ "$(${pkgs.imagemagick}/bin/magick identify -format %c "$f")" = recolored ] && continue
        run ${pkgs.imagemagick}/bin/magick "$f" -modulate "$m" -set comment recolored "$f"
      done
    }
    recolor "Profile 6" 100,100,40   # purple
    recolor "Profile 1" 100,130,135  # lime
  '';

  # Claude Code rewrites ~/.claude.json constantly, so merge our server in rather than owning the file
  home.activation.kdenliveMcp = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    f=$HOME/.claude.json
    tmp=$(mktemp)
    ${pkgs.jq}/bin/jq --arg c ${lib.getExe kdenlive-mcp} '.mcpServers.kdenlive = {type: "stdio", command: $c, args: []}' \
      <(cat "$f" 2>/dev/null || echo '{}') > "$tmp" && run mv "$tmp" "$f"
  '';

  dconf.settings."org/gnome/shell/keybindings" = {
    show-screenshot-ui = [
      "Print"
      "<Super><Ctrl><Alt><Shift>p"
    ];
  };

  dconf.settings."org/gnome/desktop/peripherals/touchpad" = {
    middle-click-emulation = true;
  };

  # Apple wireless keyboard has no NumLock key; with NumLock on, hid_apple turns UIOJKLM into a keypad.
  dconf.settings."org/gnome/desktop/peripherals/keyboard" = {
    remember-numlock-state = false;
    numlock-state = false;
  };

  dconf.settings."org/gnome/desktop/interface" = {
    gtk-enable-primary-paste = true;
  };

  home.packages = with pkgs; [
    wout-scripts
    # calendar fetcher for the wmertens.next-meeting bar widget
    (writers.writePython3Bin "next-meeting" {
      libraries = [ python3Packages.recurring-ical-events ];
      doCheck = false; # flake8
    } (builtins.readFile ./omarchy-next-meeting/next-meeting.py))

    (lib.hiPrio minimize-wrapper)
    bashInteractive

    keyd

    # fun
    fortune
    neo-cowsay
    # if you want rainbow fortunes
    #lolcat

    bup
    par2cmdline # for bup
    zip
    unzip

    # TODO make this only for desktop use
    # broken due to libsoup2 dep
    #ulauncher
    # uses way too much cpu
    #keybase-gui
    brightnessctl
    rofi
    rofimoji
    wtype # emoji typing on Hyprland
    lguf-brightness
    google-chrome
    firefox
    sqlitebrowser
    wmctrl
    nixpkgs-fmt
    nixfmt
    pavucontrol
    wireshark
    signal-desktop
    kdePackages.konsole
    kdePackages.kdenlive
    ghostty
    kitty
    vorta
    # for qdbus
    #libsForQt5.full

    # code-cursor
    # antigravity

    claude-code
    codex

    # flakeInputs.ghostty.packages.x86_64-linux.default

    # Vitals extension
    lm_sensors
    libgtop

    jdupes
    file
    findutils
    git
    git-crypt
    gh
    gnupg
    gnused
    highlight
    jq
    less
    lsof
    mtr
    pv

    nodejs_24
    # pnpm itself comes from programs.pnpm-nix-provider (provider-aware
    # build); corepack would shadow it with the stock shim.
    (pkgs.writeShellScriptBin "pnpm-orig" ''exec ${pkgs.pnpm}/bin/pnpm "$@"'')

    android-tools

    nil

    openssh
    openssl
    pstree
    rsync
    sqlite-interactive
    tree
    wget

    vim

    # Claude wants this for voice
    sox

    python3
    # php
    # php
    # phpPackages.php-cs-fixer

    # for Go
    #dep

    # Ember
    #watchman

    flakeInputs.determinate.packages.x86_64-linux.default
  ];

  # The old PS1's layout (date, error, user/host, path, branch / history number, $), with Omarchy's git status.
  # On nixarchy the theme engine copies this file and adds its palette (STARSHIP_CONFIG points at that copy)
  programs.starship = {
    enable = true;
    # nixarchy's /etc/bashrc already runs starship's init
    enableBashIntegration = !(osConfig != null && (osConfig.programs.nixarchy.enable or false));
    settings = {
      add_newline = true;
      command_timeout = 200;
      format = "🍀 🐚  $time$status$username$hostname$directory$git_branch$git_status$cmd_duration\n\${env_var.PROMPT_HISTNUM}$character";
      time = {
        disabled = false;
        format = "$time ";
        time_format = "%a %b %d %H:%M:%S";
      };
      status = {
        disabled = false;
        format = "[😢  ERR $status ]($style)";
        style = "bold 9";
      };
      # user@ when not wmertens (or root/SSH), the hostname over SSH
      username = {
        format = "[$user@]($style)";
        style_user = "141";
        style_root = "bold 9";
      };
      hostname = {
        format = "[$hostname]($style) ";
        style = "172";
      };
      directory = {
        style = "172";
        truncation_length = 10;
        truncate_to_repo = false;
        truncation_symbol = "…/";
        repo_root_style = "bold 172";
        repo_root_format = "[$before_root_path]($style)[$repo_root]($repo_root_style)[$path]($style)[$read_only]($read_only_style) ";
      };
      git_branch = {
        format = "on [$branch]($style) ";
        style = "141";
      };
      git_status = {
        format = "[$all_status$ahead_behind]($style)";
        style = "141";
        ahead = "⇡\${count} ";
        diverged = "⇕⇡\${ahead_count}⇣\${behind_count} ";
        behind = "⇣\${count} ";
        conflicted = "conflict ";
        untracked = "? ";
        modified = "* ";
        staged = "+ ";
        stashed = "";
        renamed = "";
        deleted = "";
      };
      cmd_duration = {
        format = "took [$duration]($style) ";
        style = "yellow";
      };
      env_var.PROMPT_HISTNUM = {
        format = "$env_value ";
      };
      character = {
        success_symbol = "\\$";
        error_symbol = "[\\$](bold 9)";
      };
    };
  };

  programs.bash = {
    enable = true;
    historySize = 1000000;
    historyFileSize = 1000000000;
    historyControl = [
      "ignoredups"
      "ignorespace"
    ];
    shellAliases = {
      which = "builtin type -p";
      where = "builtin type -ap";
      pico = "pico -z -w";
      grep = "grep --colour=auto";
      l = "ls -FGb";
      ll = "ls -FGbl";
      lL = "ls -FGblL";
      tree = "tree -CF";
      status = "sudo /run/current-system/sw/bin/systemctl status";
      stop = "sudo /run/current-system/sw/bin/systemctl stop";
      restart = "sudo /run/current-system/sw/bin/systemctl restart";
      log = "/run/current-system/sw/bin/journalctl";
      # touchpad firmware sometimes falls back to mouse mode; rebind restores multitouch
      reset-trackpad = "for a in unbind bind; do echo i2c-SYNA2BA6:00 | sudo tee /sys/bus/i2c/drivers/i2c_hid_acpi/$a >/dev/null; done";
    };
    bashrcExtra =
      builtins.replaceStrings
        [ "@user@" "@mainHost@" "@sudo-wrap@" ]
        [ user mainHost "${./sudo-wrap.bash}" ]
        (builtins.readFile ./bashrc);
  };
}
