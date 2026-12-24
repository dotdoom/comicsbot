{
  description = "comicsbot: rendering API server for comicslate.org";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = {nixpkgs, ...}: let
    lib = nixpkgs.lib;
    systems = ["x86_64-linux" "aarch64-linux" "aarch64-darwin"];
    forAllSystems = f: lib.genAttrs systems f;

    # package.json engines is the source of truth for the Node major version
    # (that is what .nvmrc used to pin); fail evaluation when out of sync.
    nodeMajor = builtins.head (builtins.match "[^0-9]*([0-9]+).*"
      (builtins.fromJSON (builtins.readFile ./package.json)).engines.node);

    nodeFor = pkgs:
      if lib.versions.major pkgs.nodejs_24.version == nodeMajor then
        pkgs.nodejs_24
      else
        throw "flake.nix pins nodejs_24 but package.json engines require ${nodeMajor}";

    # The one construction of comicsbot: exported for consumers (comicslate)
    # and applied to our own package set below.
    overlay = final: prev: {
      comicsbot = final.callPackage ./package.nix {nodejs = nodeFor prev;};
    };
  in {
    overlays.default = overlay;

    packages = forAllSystems (system: let
      pkgs = nixpkgs.legacyPackages.${system}.extend overlay;
    in {
      default = pkgs.comicsbot;
    });

    devShells = forAllSystems (system: let
      pkgs = nixpkgs.legacyPackages.${system};
    in {
      default = pkgs.mkShell {
        packages = with pkgs; [
          (nodeFor pkgs)
          # Native build toolchain for npm packages (sharp).
          python3
          gnumake
          gcc
          git
          # Chromium instead of the Chrome that Puppeteer downloads: Nix
          # unpacked binaries need patched dynamic linkers they do not get in
          # a shell. The server honors CHROME_EXECUTABLE_PATH, same as
          # production.
          chromium
        ];

        CHROME_EXECUTABLE_PATH = lib.getExe pkgs.chromium;
      };
    });
  };
}
