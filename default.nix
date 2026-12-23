{ pkgs ? import <nixpkgs> {} }:
let
  # Linux binaries from Blood's v0.0.19 release, with matching sources for std and UI.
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
  blood = pkgs.runCommandCC "blood-0.0.19" { nativeBuildInputs = [ pkgs.patchelf pkgs.clang ]; } ''
    mkdir -p "$out/bin"
    tar -xzf ${archive} --exclude=std-store -C "$out/bin"
    for exe in "$out/bin/blood" "$out/bin/blood-dev"; do
      patchelf --set-interpreter "${pkgs.stdenv.cc.bintools.dynamicLinker}" \
        --set-rpath "${pkgs.lib.makeLibraryPath [ pkgs.stdenv.cc.libc ]}" "$exe"
    done
    # Blood seals its standard library to the exact compiler image. Rebuild
    # the store after patching the ELF interpreter for the Nix sandbox.
    export HOME="$TMPDIR"
    tar -xzf ${bloodSource} --strip-components=1
    BLOOD_CC="${pkgs.clang}/bin/clang" BLOOD_STD_STORE=0 "$out/bin/blood" build --std-store "$out/bin/std-store"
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
  bloodSource = pkgs.fetchurl {
    url = "https://codeload.github.com/anomalyco/blood/tar.gz/refs/tags/v0.0.19";
    sha256 = "3e63ea13f5e72df13263e733975a7276aa9685b774a0806da41d4df758cc7859";
  };
in pkgs.stdenv.mkDerivation {
  pname = "rubrum";
  version = "unstable";
  src = pkgs.lib.fileset.toSource {
    root = ./.;
    fileset = pkgs.lib.fileset.unions [
      ./app ./packages ./package.blood ./workspace.blood ./prepare-ui
    ];
  };

  nativeBuildInputs = [ blood pkgs.clang pkgs.copyDesktopItems ];
  buildInputs = desktop;
  BLOOD_CC = "${pkgs.clang}/bin/clang";
  NIX_CFLAGS_COMPILE = "-I${pkgs.freetype.dev}/include/freetype2 -I${pkgs.harfbuzz.dev}/include/harfbuzz";
  NIX_LDFLAGS = "-L${pkgs.lib.getLib pkgs.pipewire}/lib";

  passthru.bloodSource = bloodSource;

  buildPhase = ''
    runHook preBuild
    export HOME="$TMPDIR"
    bash ./prepare-ui ${bloodSource}
    blood build --release -o rubrum
    runHook postBuild
  '';

  doCheck = true;
  checkPhase = ''
    runHook preCheck
    blood test --engine vm
    runHook postCheck
  '';

  installPhase = ''
    runHook preInstall
    install -Dm755 rubrum "$out/bin/rubrum"
    install -Dm644 ${./rubrum.svg} "$out/share/icons/hicolor/scalable/apps/rubrum.svg"
    runHook postInstall
  '';

  desktopItems = [
    (pkgs.makeDesktopItem {
      name = "rubrum";
      desktopName = "Rubrum";
      comment = "Route audio, MIDI and video with PipeWire";
      exec = "rubrum";
      icon = "rubrum";
      categories = [ "AudioVideo" "Audio" "Mixer" ];
    })
  ];

  meta = {
    description = "Native graphical patchbay for PipeWire";
    homepage = "https://github.com/contagnas/rubrum";
    mainProgram = "rubrum";
    platforms = builtins.attrNames targets;
  };
}
