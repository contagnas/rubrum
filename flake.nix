{
  description = "Rubrum, a native PipeWire patchbay written in Blood";

  inputs.nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";

  outputs = {self, nixpkgs}: let
    forLinux = nixpkgs.lib.genAttrs ["x86_64-linux" "aarch64-linux"];
  in {
    packages = forLinux (system: rec {
      rubrum = import ./default.nix {pkgs = nixpkgs.legacyPackages.${system};};
      default = rubrum;
    });

    devShells = forLinux (system: {
      default = import ./shell.nix {pkgs = nixpkgs.legacyPackages.${system};};
    });

    checks = forLinux (system: {
      inherit (self.packages.${system}) rubrum;
    });
  };
}
