{ pkgs ? import <nixpkgs> {}, withTests ? false }:
let
  rubrum = import ./default.nix { inherit pkgs; };
in pkgs.mkShell {
  inputsFrom = [ rubrum ];
  inherit (rubrum) BLOOD_CC NIX_CFLAGS_COMPILE NIX_LDFLAGS;
  shellHook = "bash ./prepare-ui ${rubrum.bloodSource}";
  # Blood 0.0.19's native debug runner fails to link tests in the PipeWire
  # package. Prefer the VM for unit tests. --release still runs natively.
  BLOOD_TEST_VM = "1";
  packages = with pkgs; lib.optionals withTests [
    (lib.getBin pipewire) (lib.getBin imagemagick) xdotool (pkgs.xorg-server or pkgs.xorg.xorgserver)
  ];
}
