# arbora — closed-source Tauri GUI file manager (ArboraFM/arbora).
# Packaged from the GitHub release per platform:
#   Linux:  amd64 AppImage via appimageTools (FHS-env wrapper — the AppImage
#           bundles its own libs; webkitgtk_4_1 added to extraPkgs as
#           insurance for host-side lookups). Desktop entry + icons copied
#           from the AppImage's own contents (Exec=arbora matches the
#           wrapper's bin name).
#   macOS:  universal .dmg (Intel + Apple silicon), unpacked with undmg.
# On darwin the .app is linked into ~/Applications by users/adophilus/home.nix.
{
  stdenv,
  fetchurl,
  lib,
  appimageTools,
  undmg,
}:

let
  version = "0.10.1";
  fetch = asset: hash:
    fetchurl {
      url = "https://github.com/ArboraFM/arbora/releases/download/${version}/${asset}";
      inherit hash;
    };
  meta = {
    description = "Keyboard-first dual-pane file manager with built-in terminal and SSH/SFTP";
    homepage = "https://arborafm.dev";
    license = lib.licenses.unfree;
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
    platforms = [ "x86_64-linux" "x86_64-darwin" ];
  };
in
if stdenv.hostPlatform.isDarwin then
  stdenv.mkDerivation {
    pname = "arbora";
    inherit version;
    src = fetch "Arbora_${version}_universal.dmg" "sha256-73cnr9dEDxBYfGqTcDCJXqkw133onEzPEZB0gSgv55Q=";
    nativeBuildInputs = [ undmg ];
    sourceRoot = ".";
    phases = [ "unpackPhase" "installPhase" ];
    installPhase = ''
      mkdir -p $out/Applications
      cp -r *.app $out/Applications/
    '';
    inherit meta;
  }
else
  let
    src = fetch "Arbora_${version}_amd64.AppImage" "sha256-SVdQBZ9ZqecXzeBKIR/vcwjB0BHzYkjtF8yGR0gwz6E=";
    appimageContents = appimageTools.extractType2 {
      pname = "arbora";
      inherit version src;
    };
  in
  appimageTools.wrapType2 {
    pname = "arbora";
    inherit version src meta;
    extraPkgs = pkgs: [ pkgs.webkitgtk_4_1 ];
    extraInstallCommands = ''
      install -Dm444 ${appimageContents}/usr/share/applications/*.desktop -t $out/share/applications/
      mkdir -p $out/share/icons
      cp -r ${appimageContents}/usr/share/icons/hicolor/* $out/share/icons/
    '';
  }
