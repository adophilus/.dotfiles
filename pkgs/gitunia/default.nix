# gitunia — keyboard-first terminal Git client (Aleksanderis/Gitunia), MIT.
# Packaged from the GitHub release's prebuilt .NET Native AOT binary — no
# dotnet toolchain. Upstream ships osx-arm64 only (no Intel-macOS build), so
# nadir (x86_64-darwin) can't run it; wired into zenith only.
# Needs git ≥ 2.43 on PATH (already in home.packages). NOTE: `gitunia update`
# can't replace its read-only /nix/store binary — updates = bump version+hash.
{
  stdenv,
  fetchurl,
  lib,
  autoPatchelfHook,
  openssl,
}:

let
  version = "0.28.4";
in
stdenv.mkDerivation {
  pname = "gitunia";
  inherit version;

  src = fetchurl {
    url = "https://github.com/Aleksanderis/Gitunia/releases/download/v${version}/gitunia-${version}-linux-x64.tar.gz";
    hash = "sha256-cuTeNmX2HXBpQCc81kpfKGHia5hSwCl5GycipjpYouI=";
  };

  # tarball layout: gitunia-<version>-linux-x64/{gitunia,LICENSE,README.md}
  sourceRoot = "gitunia-${version}-linux-x64";

  # Native AOT binary is glibc-dynamic (ld-linux, libc, libm) + libssl.so.3
  # for .NET's TLS shim — hook rewrites interpreter/rpath to the Nix store.
  nativeBuildInputs = [ autoPatchelfHook ];
  buildInputs = [ openssl stdenv.cc.cc.lib ];

  installPhase = ''
    install -Dm555 gitunia $out/bin/gitunia
    install -Dm644 LICENSE $out/share/licenses/gitunia/LICENSE
  '';

  meta = {
    description = "Keyboard-first terminal Git client with a real commit graph";
    homepage = "https://github.com/Aleksanderis/Gitunia";
    license = lib.licenses.mit;
    mainProgram = "gitunia";
    platforms = [ "x86_64-linux" ];
  };
}
