{
  description = "Nixi NixOS modules and example host";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

  outputs = { self, nixpkgs }: {
    nixosModules = {
      caddy-proxy = import ./modules/caddy.nix;
      journal-retention = import ./modules/journal-retention.nix;
      wireguard-client = import ./modules/wireguard-client.nix;
      wireguard-server = import ./modules/wireguard-server.nix;
    };

    nixosConfigurations.demo = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        self.nixosModules.journal-retention
        ./hosts/demo
      ];
    };
  };
}
