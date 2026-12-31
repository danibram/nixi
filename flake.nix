{
  description = "NixOS and nix-darwin configuration for hoth, scarif and mac";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    # Immich comes from here so it can move independently of the system.
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable-small";
    agenix.url = "github:ryantm/agenix";
    agenix.inputs.nixpkgs.follows = "nixpkgs";
    disko.url = "github:nix-community/disko";
    disko.inputs.nixpkgs.follows = "nixpkgs";
    home-manager.url = "github:nix-community/home-manager/release-26.11";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";
    nix-darwin.url = "github:nix-darwin/nix-darwin/nix-darwin-26.11";
    nix-darwin.inputs.nixpkgs.follows = "nixpkgs";
    # Encrypted agenix files, the hoth host key and the Terraform state.
    secrets = {
      url = "git+ssh://git@github.com/danibram/nixi-private.git";
      flake = false;
    };
  };

  outputs = { nixpkgs, nixpkgs-unstable, agenix, disko, home-manager, nix-darwin, ... }@inputs:
  let
    system = "x86_64-linux";
    common = [
      agenix.nixosModules.default
      disko.nixosModules.disko
      home-manager.nixosModules.home-manager
      ./modules/common/tailnet-ingress.nix
      ./modules/telegram-notify
    ];
  in {
    nixosConfigurations.hoth = nixpkgs.lib.nixosSystem {
      inherit system;
      specialArgs = {
        inherit inputs;
        network = import ./hosts/network.nix;
      };
      modules = common ++ [
        ./modules/caddy.nix
        ./modules/journal-retention.nix
        ./modules/wireguard-server.nix
        ./hosts/hoth
      ];
    };

    nixosConfigurations.scarif = nixpkgs.lib.nixosSystem {
      inherit system;
      specialArgs = {
        inherit inputs;
        network = import ./hosts/network.nix;
        pkgsUnstable = nixpkgs-unstable.legacyPackages.${system};
      };
      modules = common ++ [
        ./modules/check-disks
        ./modules/nfs.nix
        ./modules/openfan
        ./modules/tasmota-exporter
        ./modules/usb-automount
        ./modules/wireguard-client.nix
        ./hosts/scarif
      ];
    };

    darwinConfigurations.mac = import ./lib/mkDarwin.nix {
      inherit inputs nix-darwin nixpkgs-unstable home-manager;
    } {
      hostname = "mac";
      system = "aarch64-darwin";
      username = "dbr";
    };
  };
}
