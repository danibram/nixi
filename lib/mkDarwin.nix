# Darwin host factory — parallel to mkHost.nix.
# Standardises darwin system creation and wires home-manager.
{ nix-darwin, nixpkgs-unstable ? null, home-manager, inputs }:

{ hostname, system, username }:

let
  pkgsUnstable = nixpkgs-unstable.legacyPackages.${system};
  specialArgs = { inherit inputs pkgsUnstable username; };
in
nix-darwin.lib.darwinSystem {
  inherit system specialArgs;
  modules = [
    ../hosts/${hostname}
    home-manager.darwinModules.home-manager
    {
      home-manager.useGlobalPkgs = true;
      home-manager.useUserPackages = true;
      home-manager.extraSpecialArgs = specialArgs;
      home-manager.users.${username} = import ../users/${username};
    }
  ];
}
