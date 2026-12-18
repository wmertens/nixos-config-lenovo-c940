{
  description = "NixOS configuration with flakes";

  inputs = {
    determinate.url = "github:DeterminateSystems/determinate";
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    # stable.url = "github:NixOS/nixpkgs/nixos-25.05";
    nixos-hardware.url = "github:NixOS/nixos-hardware/master";
    home-manager.url = "github:nix-community/home-manager";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";
    nix-alien = {
      url = "github:thiagokokada/nix-alien";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-compat.follows = "flake-compat";
    };
    flake-compat.url = "github:edolstra/flake-compat";
    # Omarchy 4.6 vendored for NixOS, as the "nixarchy" boot entry (nixarchy.nix)
    nixarchy = {
      url = "github:olafkfreund/nixarchy/release";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };
    # touchscreen gestures for Hyprland (nixarchy.nix); the tag must match nixarchy's Hyprland version
    hyprgrass = {
      url = "github:horriblename/hyprgrass/hl-0.57.0";
      flake = false;
    };
    # macOS genie minimize/restore drawn by Hyprland, driven by the dock (nixarchy.nix). Pinned to the reviewed
    # commit: it runs inside the compositor, so read the diff before moving it.
    hypr-genie = {
      url = "github:parasharkhangembam-ctrl/hypr-genie/1cf9d19c3e5add8b0ad1e63b15f99263963baee8";
      flake = false;
    };
    # workspace overview for Hyprland (nixarchy.nix); must support nixarchy's Hyprland version
    hyprspace = {
      url = "github:KZDKM/Hyprspace";
      flake = false;
    };
    # the stock themes' wallpapers, which Omarchy 4.6 ships as an Arch package and nixarchy doesn't (nixarchy.nix)
    omarchy-themes-backgrounds = {
      url = "github:omacom/omarchy-themes-backgrounds";
      flake = false;
    };
    # Flea, Omarchy's file manager, for the Hyprland entries (flea.nix)
    nixarchy-flea = {
      url = "github:olafkfreund/nixarchy-flea";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };
    pnpm-nix-provider = {
      url = "github:wmertens/pnpm-nix-provider";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      nixos-hardware,
      home-manager,
      nix-alien,
      determinate,
      ...
    }@flakeInputs:
    let
      system = "x86_64-linux";
      username = "wmertens";
      homeDirectory = "/home/${username}";
      # use own overlays
      pkgs = import nixpkgs {
        inherit system;
        overlays = [
          self.overlays.default
          nix-alien.overlays.default
        ];
      };
      nixpkgsConfig = rec {
        config = {
          allowUnsupportedSystem = false;
          allowUnfree = true;
          allowBroken = false;
        };
        overlays = [
          self.overlays.default
          nix-alien.overlays.default
        ];
      };

      # The home config, for the system Home Manager (below) and the standalone fallback
      homeModules = [
        {
          nix.registry.N = {
            from = {
              type = "indirect";
              id = "N";
            };
            flake = nixpkgs;
          };
        }
        ./home
      ];

      # todo get the path programmatically. Needs to be the source, not the output path
      flakePath = "/home/wmertens/Projects/wout-config";

      hm =
        let
          realHM = home-manager.packages.${system}.default;
        in
        pkgs.writeScriptBin "home-manager" ''
          #!${pkgs.bash}/bin/bash
          function getLink() {
            realpath /nix/var/nix/profiles/per-user/$USER/profile
          }
          # The system's Home Manager applies the home (each boot entry its own variant), so a
          # switch is a system switch; a standalone one would activate the wrong variant.
          if [ "$1" = switch ]; then
            shift
            exec ${nixos}/bin/nixos switch "$@"
          fi
          prev=`getLink`
          ${realHM}/bin/home-manager --flake ${flakePath} "$@"
          exitcode=$?
          if [ $exitcode -eq 0 ]; then
            next=`getLink`
            if [ "$prev" != "$next" ]; then
              nix store diff-closures $prev $next
            fi
          fi
          exit $exitcode
        '';
      # todo secrets so we can use flake instead of path:
      nixos = pkgs.writeScriptBin "nixos" ''
        #!${pkgs.bash}/bin/bash
        function getLink() {
          realpath /nix/var/nix/profiles/system
        }
        prev=`getLink`
        if [ -n "$1" ]; then
          action="$1"
          shift
        else
          action=switch
        fi
        # stay in the specialisation we're running (nixarchy.nix writes the marker);
        # a plain switch activates the default entry
        spec=()
        [ "$action" != boot ] && [ -e /etc/specialisation ] && spec=(--specialisation "$(cat /etc/specialisation)")
        set -x
        sudo ${pkgs.nixos-rebuild}/bin/nixos-rebuild $action --flake ${flakePath} "''${spec[@]}" "$@"
        exitcode=$?
        set +x
        if [ $exitcode -eq 0 ]; then
          next=`getLink`
          if [ "$prev" != "$next" ]; then
            nix store diff-closures $prev $next
          fi
        fi
        exit $exitcode
      '';
    in
    {
      # Our overlays
      overlays.default = (
        final: prev: {
          # keyd 2.6.0 eats my spaces: any timer firing (chord timeout) while space is a
          # pending overloadt2 resolved it as "hold". Fix: ignore timer events (code 0).
          keyd = prev.keyd.overrideAttrs (old: {
            patches = (old.patches or [ ]) ++ [
              ./keyd-overload-timer.patch
              ./keyd-overload-roll.patch
            ];
            # keyd.conf has more than 32 layers and [sections]; MAX_LAYERS/MAX_SECTIONS only size arrays
            postPatch = (old.postPatch or "") + ''
              substituteInPlace src/config.h --replace-fail "MAX_LAYERS		32" "MAX_LAYERS		64"
              substituteInPlace src/ini.h --replace-fail "MAX_SECTIONS 32" "MAX_SECTIONS 64"
            '';
          });
          # swap file support, https://github.com/koverstreet/bcachefs-tools/pull/787
          # rebased onto v1.39.2; also patches the out-of-tree kernel module
          bcachefs-tools = prev.bcachefs-tools.overrideAttrs (old: {
            patches = (old.patches or [ ]) ++ [
              ./bcachefs-swap.patch
              # nocow files (Nix's db.sqlite) on an encrypted fs spam "got extent to reconcile but
              # nothing to do, confused": trigger.c wants checksum none, work.c the encryption MAC
              ./bcachefs-reconcile-nocow-encrypted.patch
            ];
          });
          # touchscreen: drag scrolls, hold-drag selects, tap clicks where touched, touch cancels are honored.
          # lytedev's experiment/gtk-touch-gestures (5 commits), https://github.com/ghostty-org/ghostty/discussions/5562
          ghostty = prev.ghostty.overrideAttrs (old: {
            patches = (old.patches or [ ]) ++ [ ./ghostty-touch.patch ];
          });
          # Flea lists every Vulkan GPU at window start, which wakes the suspended NVIDIA dGPU: ~2s
          # per window and file picker. Hide that driver inside Flea's FHS env (every entry point goes through it).
          # flea.nix's module picks this up as its base package.
          flea = final.callPackage "${flakeInputs.nixarchy-flea}/nix/package.nix" {
            buildFHSEnv =
              args:
              final.buildFHSEnv (
                args
                // {
                  profile = args.profile + ''
                    export VK_LOADER_DRIVERS_DISABLE="''${VK_LOADER_DRIVERS_DISABLE:-*nvidia*}"
                  '';
                }
              );
          };
          wout-scripts = final.callPackage ./home/wout-scripts.nix { };
          google-chrome = prev.google-chrome.override {
            commandLineArgs = "--enable-features=TouchpadOverscrollHistoryNavigation";
          };
          cursor = prev.cursor.override {
            commandLineArgs = "--ozone-platform-hint=wayland";
          };
          home-manager = hm;
          fortune = prev.fortune.override { withOffensive = true; };
        }
      );

      # NixOS configuration
      nixosConfigurations.wmertens-nixos = nixpkgs.lib.nixosSystem {
        inherit system;
        specialArgs = { inherit flakeInputs system; };
        modules = [
          # Use the flake path for the nix path
          {
            nixpkgs = nixpkgsConfig;
            nix.nixPath = [
              # Point to a stable path so system updates immediately update
              "nixpkgs=/run/current-system/nixpkgs"
              # Allow using nixos-option to query current config
              "nixos-config=/run/current-system/flake/configuration.nix"
            ];
            system.extraSystemBuilderCmds = ''
              ln -s ${nixpkgs.outPath} $out/nixpkgs
              ln -s ${self.outPath} $out/flake
            '';
            nix.registry.nixpkgs.flake = self.inputs.nixpkgs;
          }
          # add the helper scripts to the path
          {
            environment.systemPackages = [
              hm
              nixos
            ];
          }

          # detsys
          determinate.nixosModules.default

          # The home, applied by the system in every boot entry (nixarchy.nix adds its part there), so
          # each entry activates a complete home of its own at boot. Activating a generation deletes
          # what the previous one linked and this one lacks, so the home must never be split up.
          home-manager.nixosModules.home-manager
          {
            home-manager = {
              useGlobalPkgs = true;
              extraSpecialArgs = { inherit flakeInputs system; };
              backupFileExtension = "hmbak";
              users.${username} = {
                imports = homeModules;
                home.stateVersion = "23.11";
              };
            };
          }

          ./configuration.nix
        ];
      };

      # Home-manager
      homeConfigurations.wmertens = home-manager.lib.homeManagerConfiguration {
        inherit pkgs;
        extraSpecialArgs = { inherit flakeInputs system; };
        modules = [
          {
            home = {
              inherit username homeDirectory;
              stateVersion = "23.11";
            };
          }
        ]
        ++ homeModules;
      };

      packages.${system} = {
        # allow `nix run . switch` to work as home-manager with the current flake
        default = hm;
        home-manager = hm;
        inherit nixos;
      };
    };
}
