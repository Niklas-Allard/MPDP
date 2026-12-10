{
  description = "MPDP – Media Player For Disabled People";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
      version = self.shortRev or self.dirtyShortRev or "dev";
    in
    {
      # nix build            -> ./result/bin/mpdp
      # nix run github:Niklas-Allard/MPDP
      packages = forAllSystems (pkgs: rec {
        mpdp = pkgs.callPackage ./packaging/nix/package.nix { inherit version; };
        default = mpdp;
      });

      apps = forAllSystems (pkgs: {
        default = {
          type = "app";
          program = "${self.packages.${pkgs.stdenv.hostPlatform.system}.default}/bin/mpdp";
        };
      });

      # nix develop -> Python mit PySide6 + keyring, dann: python main.py
      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell {
          packages = [ (pkgs.python3.withPackages (ps: [ ps.pyside6 ps.keyring ])) ];
          inputsFrom = [ self.packages.${pkgs.stdenv.hostPlatform.system}.default ];
        };
      });

      overlays.default = final: _prev: {
        mpdp = final.callPackage ./packaging/nix/package.nix { inherit version; };
      };
    };
}
