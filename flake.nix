{
  description = "sinan's reproducible systems";

  inputs = {
    nixpkgs.url = "github:NixOs/nixpkgs/nixos-unstable";
    nix-kube-generators.url = "github:farcaller/nix-kube-generators";

    bootvine = {
      url = "git+https://codeberg.org/wvhulle/bootvine";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    wrap = {
      url = "github:rti/nixwrap";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    website = {
      url = "github:sinanmohd/website";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    deploy-rs = {
      url = "github:serokell/deploy-rs";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    lanzaboote = {
      url = "github:nix-community/lanzaboote/v1.2.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    home-manager = {
      url = "github:sinanmohd/home-manager/sway-generators";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    disko = {
      url = "github:nix-community/disko/latest";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nixpak = {
      url = "github:nixpak/nixpak";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    git-hooks = {
      url = "github:cachix/git-hooks.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix2container = {
      url = "github:nlewo/nix2container";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      sops-nix,
      home-manager,
      deploy-rs,
      lanzaboote,
      nix-index-database,
      disko,
      nixpak,
      bootvine,
      nix-kube-generators,
      git-hooks,
      nix2container,
      ...
    }@inputs:
    let
      inherit (nixpkgs) lib;

      mkPkgsSinan =
        pkgs:
        import ./nix/pkgs {
          inherit
            pkgs
            nixpak
            nix-kube-generators
            nix2container
            ;
          libSinan = self.lib;
        };

      inputsModule =
        { pkgs, ... }:
        {
          key = "inputs.infra.sinanmohd.com";
          _module.args = {
            inputsSinan = inputs;
            libSinan = self.lib;
            pkgsSinan = mkPkgsSinan pkgs;
          };
        };

      nixosImports = [
        inputsModule
        sops-nix.nixosModules.sops
        home-manager.nixosModules.home-manager
        nix-index-database.nixosModules.default
        lanzaboote.nixosModules.lanzaboote
        disko.nixosModules.disko
        bootvine.nixosModules.default
      ];

      forSystem =
        f: system:
        f {
          inherit system;
          pkgs = import nixpkgs {
            inherit system;
            config.allowUnfreePredicate =
              pkg:
              builtins.elem (lib.getName pkg) [
                "claude-code"
                "antigravity-cli"
                "slack"
              ];
          };
        };
      supportedSystems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];
      forAllSystems = f: lib.genAttrs supportedSystems (forSystem f);
    in
    {
      lib = import ./nix/lib { inherit lib; };

      packages = forAllSystems (
        { system, pkgs }:
        let
          scope = mkPkgsSinan pkgs;
        in
        {
          inherit (scope)
            argocd-tools
            keycloakify-shadcn
            nixpak-kube-agent
            tekton-logs
            ;
          wayland-scripts = pkgs.callPackage ./nix/pkgs/com.sinanmohd.wayland-scripts {
            alacritty = pkgs.alacritty-graphics;
          };
          claude-code = scope.callPackage ./nix/pkgs/com.anthropic.claude-code.nix { };
          opencode = scope.callPackage ./nix/pkgs/ly.anoma.opencode.nix { };
          antigravity-cli = scope.callPackage ./nix/pkgs/com.google.antigravity-cli.nix { };
          git = scope.callPackage ./nix/pkgs/com.git-scm.git.nix { };
          mkpr = scope.callPackage ./nix/pkgs/com.sinanmohd.mkpr { };
          firefox = scope.callPackage ./nix/pkgs/org.mozilla.firefox.nix { };
          element-desktop = scope.callPackage ./nix/pkgs/im.riot.Riot { };
          chromium = scope.callPackage ./nix/pkgs/org.chromium.Chromium.nix { };
          slack = scope.callPackage ./nix/pkgs/com.slack.Slack.nix { };
          qbittorrent = scope.callPackage ./nix/pkgs/org.qbittorrent.qBittorrent.nix { };
          neovim = scope.callPackage ./nix/pkgs/io.neovim.nvim.nix { };
          nvim-sinan = pkgs.callPackage ./nix/pkgs/com.sinanmohd.nvim {
            neovim = self.packages.${system}.neovim;
          };

          # NOTE : used by renovate/nix-fix-hash to bump nix hash
          pins = scope.mkPinsFarm scope.pins;
        }
      );

      formatter = forAllSystems ({ system, ... }: self.checks.${system}.git-hooks.formatter);

      devShells = forAllSystems (
        { system, pkgs }:
        let
          hooks = self.checks.${system}.git-hooks;
        in
        {
          default = pkgs.mkShellNoCC {
            inherit (hooks) shellHook;
            packages = hooks.enabledPackages;
          };
        }
      );

      apps = forAllSystems (
        { pkgs, ... }:
        {
          certs-sync = {
            type = "app";
            meta.description = "Create missing and delete stale certs declared with sinan.certToolkit";
            program = lib.getExe (
              (mkPkgsSinan pkgs).mkCertsSync {
                inherit (self) nixosConfigurations;
              }
            );
          };
        }
      );

      nixosModules =
        let
          makeNixosModules = moduleName: {
            imports = nixosImports ++ [
              ./nix/os/modules/${moduleName}
            ];
          };
        in
        lib.genAttrs [
          "common"
          "server"
          "pc"
          "wayland"
          "network"
          "k8s"
        ] makeNixosModules;
      nixosConfigurations =
        let
          makeNixosConfigs =
            host: system:
            lib.nixosSystem {
              inherit system;
              modules = nixosImports ++ [
                ./nix/os/hosts/${host}
              ];
            };
        in
        lib.genAttrs [
          "cez"
          "kay"
          "ovy"
        ] (host: makeNixosConfigs host "x86_64-linux");

      homeModules =
        let
          makeHomeModules = moduleName: {
            imports = [
              inputsModule
              ./nix/home/modules/${moduleName}
            ];
          };
        in
        lib.genAttrs [
          "common"
          "wayland"
          "pc"
        ] makeHomeModules;
      homeConfigurations =
        let
          makeHomeConfigs =
            host: system:
            home-manager.lib.homeManagerConfiguration {
              pkgs = nixpkgs.legacyPackages.${system};
              modules = [
                inputsModule
                ./nix/home/hosts/${host}
              ];
            };
        in
        lib.genAttrs [
          "cez"
        ] (host: makeHomeConfigs host "x86_64-linux");

      deploy =
        let
          makeDeployNode = host: hostname: {
            inherit hostname;
            profilesOrder = [ "system" ];
            profiles.system = {
              path = deploy-rs.lib.x86_64-linux.activate.nixos self.nixosConfigurations.${host};
            };
          };
        in
        {
          sshUser = "root";
          user = "root";
          remoteBuild = true;
          nodes = lib.mapAttrs makeDeployNode {
            kay = "137.59.84.126";
            ovy = "51.83.237.125";
          };
        };

      checks = forAllSystems (
        { system, pkgs }:
        {
          git-hooks = pkgs.callPackage ./nix/pkgs/com.sinanmohd.git-hooks.nix { inherit git-hooks; };
          cert-toolkit = pkgs.callPackage ./nix/os/tests/cert-toolkit.nix { inherit self; };
          k8s = pkgs.callPackage ./nix/os/tests/k8s.nix { inherit self; };
        }
        // deploy-rs.lib.${system}.deployChecks self.deploy
        // lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux (
          import ./nix/os/tests/vm-linstor.nix {
            inherit lib self;
            inherit (pkgs) testers;
          }
          // import ./nix/os/tests/vm-k8s.nix {
            inherit lib self;
            inherit (pkgs) testers;
          }
        )
      );
    };
}
