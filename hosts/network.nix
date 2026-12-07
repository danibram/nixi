{
  hoth.publicInterface = "enp1s0";
  scarif.lanInterface = "enp7s0";

  wireguard = rec {
    prefixLength = 24;
    subnet = "10.200.200.0/${toString prefixLength}";
    hoth = "10.200.200.1";
    scarif = "10.200.200.2";
    listenPort = 51820;
  };

  copypartyGatewayPort = 3924;
  immichPort = 2283;
  hothPublicIPv4 = (builtins.fromJSON (builtins.readFile ../terraform/hoth-network.json)).ipv4;
}
