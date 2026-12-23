{ pkgs ? import <nixpkgs> {}, withTests ? false }:
let
  # Linux binaries from Blood's v0.0.19 release, including the matching std-store.
  targets = {
    x86_64-linux = {
      arch = "x86_64";
      wgpuHash = "95a4d90c071005a98d03eab348beaa6b07e16eb00d1dcdb9f8348f75eb97ec5a";
      hash = "1ed9c1a22f26a5de04901a0cd2ac4e5dc86fc74dc1151231d30cc01f88a1b9c8";
    };
    aarch64-linux = {
      arch = "arm64";
      wgpuHash = "015fcdf1dbae82e614a783cc38017e5399ae0927a889fe9b69c9b664bc61b47a";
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
  wgpuZip = pkgs.fetchurl {
    url = "https://github.com/gfx-rs/wgpu-native/releases/download/v29.0.1.1/wgpu-linux-${pkgs.stdenv.hostPlatform.parsed.cpu.name}-release.zip";
    sha256 = target.wgpuHash;
  };
  wgpu = pkgs.runCommand "wgpu-native-29.0.1.1" { nativeBuildInputs = [ pkgs.unzip pkgs.patchelf ]; } ''
    unzip -q ${wgpuZip} 'include/*' 'lib/*.so' -d "$out"
    patchelf --set-rpath "${pkgs.lib.makeLibraryPath [ pkgs.vulkan-loader ]}" "$out/lib/libwgpu_native.so"
  '';
  desktop = with pkgs; [ wayland libxkbcommon (pkgs.libxcb or pkgs.xorg.libxcb) freetype harfbuzz fontconfig wgpu ];
  uiSource = pkgs.fetchurl {
    url = "https://codeload.github.com/anomalyco/blood/tar.gz/refs/tags/v0.0.19";
    sha256 = "3e63ea13f5e72df13263e733975a7276aa9685b774a0806da41d4df758cc7859";
  };
in pkgs.mkShell {
  shellHook = "bash ./prepare-ui ${uiSource}";
  # Blood 0.0.19's native debug runner fails to link tests in the PipeWire
  # package. Prefer the VM for unit tests. --release still runs natively.
  BLOOD_TEST_VM = "1";
  BLOOD_CC = "${pkgs.clang}/bin/clang";
  NIX_CFLAGS_COMPILE = "-I${pkgs.freetype.dev}/include/freetype2 -I${pkgs.harfbuzz.dev}/include/harfbuzz";
  NIX_LDFLAGS = "-L${pkgs.lib.getLib pkgs.pipewire}/lib";
  packages = with pkgs; [ blood clang ] ++ desktop ++ lib.optionals withTests [
    (lib.getBin pipewire) (lib.getBin imagemagick) xdotool (pkgs.xorg-server or pkgs.xorg.xorgserver)
  ];
}
