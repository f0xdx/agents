{ self, nixpkgs, utils, ... }:

let
  metadata = builtins.fromJSON (builtins.readFile ./metadata.json);
  supportedSystems = builtins.attrNames metadata.systems;
in
utils.lib.eachSystem supportedSystems (system:
  let
    pkgs = import nixpkgs {
      inherit system;
      config.allowUnfreePredicate = pkg: builtins.elem (nixpkgs.lib.getName pkg) [ "air-cli" ];
    };
    airCliPkg = import ./package.nix { inherit pkgs metadata; };
  in
  {
    packages = {
      air-cli = airCliPkg;
      default = airCliPkg;
    };

    devShells.default = pkgs.mkShell {
      buildInputs = [ airCliPkg ];
    };
  }
) // {
  # Overlays (exposes air-cli only to avoid shadowing nixpkgs#air)
  overlays = rec {
    air-cli = final: prev: {
      air-cli = self.packages.${final.stdenv.hostPlatform.system}.air-cli;
    };
    default = air-cli;
  };

  # Home Manager Module
  homeManagerModules = rec {
    air-cli = import ./module.nix { inherit self metadata; };
    default = air-cli;
  };
}
