{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    # the Macs stay on 26.05 until nixpkgs-26.11-darwin exists; then move this and nix-darwin
    # (issue #31). Until then home-manager warns about the mismatch on the Macs.
    nixpkgs-darwin.url = "github:NixOS/nixpkgs/nixpkgs-26.05-darwin";
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    nixos-wsl.url = "github:nix-community/NixOS-WSL/main";
    nixos-wsl.inputs.nixpkgs.follows = "nixpkgs";
    nix-darwin.url = "github:nix-darwin/nix-darwin/nix-darwin-26.05";
    nix-darwin.inputs.nixpkgs.follows = "nixpkgs-darwin";
    home-manager.url = "github:nix-community/home-manager/release-26.11";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";
    disko.url = "github:nix-community/disko";
    disko.inputs.nixpkgs.follows = "nixpkgs";
    # reads secrets from 1Password with a service account (modules/secrets.nix)
    opnix.url = "github:brizzbuzz/opnix";
    opnix.inputs.nixpkgs.follows = "nixpkgs";

    # declarative /etc files and system services for SteamOS, from standalone home-manager
    # (hosts/deck). Pinned by revision, because it has no release yet.
    steamos-etc.url = "github:JRMurr/steamos-etc-nix/e33b7fa2606971294c0e7ac44b8c54920920363c";
    steamos-etc.inputs.nixpkgs.follows = "nixpkgs";

    # builds Python apps from a uv.lock (pkgs/llm)
    pyproject-nix.url = "github:pyproject-nix/pyproject.nix";
    pyproject-nix.inputs.nixpkgs.follows = "nixpkgs-unstable";
    uv2nix.url = "github:pyproject-nix/uv2nix";
    uv2nix.inputs.pyproject-nix.follows = "pyproject-nix";
    uv2nix.inputs.nixpkgs.follows = "nixpkgs-unstable";
    pyproject-build-systems.url = "github:pyproject-nix/build-system-pkgs";
    pyproject-build-systems.inputs.pyproject-nix.follows = "pyproject-nix";
    pyproject-build-systems.inputs.uv2nix.follows = "uv2nix";
    pyproject-build-systems.inputs.nixpkgs.follows = "nixpkgs-unstable";

    # yonder, the machines platform the lab boxes run (hosts/lab-1). Its own nixpkgs: it
    # needs Go 1.27 and pins its Firecracker. Pinned to a cut release's tag from v0.1.0-rc1 on
    # (yonder's wiki/designs/releases.md); the lock records the tag's commit.
    yonder.url = "github:joshuadavidthomas/yonder.dev/v0.1.0-rc19";

    # Rex's server, on the lab boxes (modules/nixos/server.nix). Until Rex's first release,
    # pkgs.superlogical.com asks for a login, so whatever evaluates the lab boxes needs its
    # netrc: the Mac and orbs (docs/rex.md). The binary itself comes from
    # blob.superlogical.com, which needs none, so the boxes don't.
    rex.url = "https://pkgs.superlogical.com/rex/nix/snapshot.tar.gz";
    rex.inputs.nixpkgs.follows = "nixpkgs";

    # source of every tokyonight theme file (bat, btop, eza, ghostty, posting, wezterm)
    tokyonight.url = "github:joshuadavidthomas/tokyonight.nvim";
    tokyonight.flake = false;
  };

  outputs = inputs@{ self, nixpkgs, ... }:
    let
      vars = import ./vars.nix;
      mkSystem = import ./lib/mksystem.nix { inherit self inputs vars; };
      # standalone home-manager for machines whose OS is not Nix: the Steam Deck (hosts/deck).
      # Its output is applied on the machine, not rebuilt by anything on the tailnet.
      mkHome = import ./lib/mkhome.nix { inherit self inputs vars; };

    in
    {
      # every machine applies this; project devenvs can reuse it:
      #   devenv.yaml: inputs.nix-config.url = "github:joshuadavidthomas/nix-config"
      #   devenv.nix:  overlays = [ inputs.nix-config.overlays.default ];
      overlays.default = import ./overlay.nix inputs;

      # `nix build .#<name>` and `nix flake check` build the packages from ./pkgs on their own
      packages = nixpkgs.lib.genAttrs [ "aarch64-darwin" "x86_64-linux" ] (system: {
        inherit (import nixpkgs { inherit system; config.allowUnfree = true; overlays = [ self.overlays.default ]; })
          allo atuin lisette llm voxl;
      });
      checks = nixpkgs.lib.genAttrs [ "aarch64-darwin" "x86_64-linux" ] (system:
        let pkgs = nixpkgs.legacyPackages.${system}; in
        self.packages.${system} // {
          # every shell script in the repo, found by its #! line, so a new one needs no entry
          shellcheck = pkgs.runCommand "shellcheck" { nativeBuildInputs = [ pkgs.shellcheck ]; } ''
            cd ${self}
            scripts=$(find . -type f ! -path './.git/*' \
              -exec awk 'FNR == 1 && /^#!.*(\/|env )(ba)?sh( |$)/ { print FILENAME } { nextfile }' {} +)
            echo "shellcheck:" $scripts
            shellcheck $scripts
            touch $out
          '';
        });

      # the Macs: each hosts/<name> with a mac.json, which bootstrap.sh writes for a new Mac.
      # It has the account name, the apps that were on the Mac before Homebrew
      # (modules/darwin), and, if the Mac has one, its own name on the tailnet.
      darwinConfigurations = nixpkgs.lib.mapAttrs
        (name: _:
          let mac = nixpkgs.lib.importJSON ./hosts/${name}/mac.json; in
          mkSystem name {
            system = "aarch64-darwin";
            inherit (mac) user;
            tailnetName = mac.name or name;
          })
        (nixpkgs.lib.filterAttrs (name: type: type == "directory" && builtins.pathExists ./hosts/${name}/mac.json)
          (builtins.readDir ./hosts));

      nixosConfigurations = {
        work-wsl = mkSystem "work-wsl" { system = "x86_64-linux"; };
        # local aarch64-linux Niri desktop VM for UTM (hosts/dev-vm, docs/new-dev-vm.md)
        dev-vm = mkSystem "dev-vm" { system = "aarch64-linux"; };
      }
      # nixos-anywhere installs a lab box from here; afterwards each box rebuilds itself from
      # GitHub (`rebuild`, modules/nixos/server.nix)
      // nixpkgs.lib.genAttrs vars.labs (name: mkSystem name { system = "x86_64-linux"; });

      # the Steam Deck: Valve's SteamOS with the official Nix installer, so home-manager runs
      # as its own flake; see hosts/deck and docs/new-deck.md
      homeConfigurations.deck = mkHome "deck" { system = "x86_64-linux"; };
    };
}
