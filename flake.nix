{
  description = "comicsbot: rendering API server for comicslate.org";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = {
    self,
    nixpkgs,
  }: let
    systems = ["x86_64-linux" "aarch64-linux" "aarch64-darwin"];
    forAllSystems = f:
      nixpkgs.lib.genAttrs systems (system:
        f (import nixpkgs {
          inherit system;
          overlays = [self.overlays.default];
        }));
  in {
    overlays.default = final: prev: {
      comicsbot = final.callPackage ./package.nix {};
    };

    packages = forAllSystems (pkgs: {
      default = pkgs.comicsbot;
      comicsbot = pkgs.comicsbot;
    });

    devShells = forAllSystems (pkgs: {
      default = pkgs.mkShell {
        packages = with pkgs; [
          nodejs
          # Native build toolchain for npm packages (sharp).
          python3
          gnumake
          gcc
          git
          # Chromium instead of the Chrome that Puppeteer downloads: Nix
          # unpacked binaries need patched dynamic linkers they do not get in a
          # shell. The server honors CHROME_EXECUTABLE_PATH, same as
          # production.
          chromium
        ];

        CHROME_EXECUTABLE_PATH = nixpkgs.lib.getExe pkgs.chromium;
      };
    });
  };
}
