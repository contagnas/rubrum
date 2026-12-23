{ pkgs ? import <nixpkgs> {}, withTests ? false }:
let
  # Linux binaries from Blood's v0.0.19 release, including the matching std-store.
  targets = {
    x86_64-linux = {
      arch = "x86_64";
      hash = "1ed9c1a22f26a5de04901a0cd2ac4e5dc86fc74dc1151231d30cc01f88a1b9c8";
    };
    aarch64-linux = {
      arch = "arm64";
      hash = "248d179c4d42c238a05ab8508b5de2c9ee32782290532274e8056393e46d1e90";
    };
  };
  target = targets.${pkgs.stdenv.hostPlatform.system};
  archive = pkgs.fetchurl {
    url = "https://github.com/anomalyco/blood/releases/download/v0.0.19/blood-0.0.19-linux-${target.arch}.tar.gz";
    sha256 = target.hash;
  };
  blood = pkgs.runCommand "blood-0.0.19" {} ''
    mkdir -p "$out/bin"
    tar -xzf ${archive} -C "$out/bin"
  '';
in pkgs.mkShell {
  BLOOD_CC = "${pkgs.clang}/bin/clang";
  NIX_LDFLAGS = pkgs.lib.concatMapStringsSep " "
    (pkg: "-L${pkgs.lib.getLib pkg}/lib")
    (with pkgs; [ gtk4 glib cairo pango pipewire ]);
  packages = with pkgs; [ blood clang ] ++ lib.optionals withTests [
    (lib.getBin pipewire) xdotool (pkgs.xorg-server or pkgs.xorg.xorgserver)
  ];
}
