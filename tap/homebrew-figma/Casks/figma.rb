# Personal tap — materialized into $HOMEBREW_LIBRARY/Taps/adophilus/homebrew-figma
# by nix-homebrew (see darwin-configuration.nix). No git/GitHub needed.
#
# PINNED BUILD — do not bump casually.
#
# Figma >= 126.11.x ships Electron 44 (Chromium 152). Its ANGLE-Metal backend
# cannot create WebGL contexts on this MacBookPro11,4 (2014 Intel Iris Pro,
# macOS 15 via OpenCore Legacy Patcher): every file opens with the
# "trouble with WebGL" dialog, and Figma silently launches its GPU process
# with --use-gl=disabled. Chromium <= 150 (Electron <= 43) still works.
#
# Verified 2026-12 with a real WebGL-context probe, not just GPU-init logs:
#   electron@33/37/40/43 (Chromium 132-150) -> WebGL OK
#   electron@44        (Chromium 152)      -> GPU process exits, WebGL fails
# sha256 verified against the downloaded zip AND homebrew-cask history
# (commit 686965da). Upstream reports: Figma forum 59804 (126.11.7 on
# MacBookPro11,x + OCLP), Chromium issue 553120490.
#
# The in-app updater must stay OFF or it reinstalls the broken generation on
# its own. DisableUpdater is set declaratively in darwin-configuration.nix
# (system.defaults.CustomUserPreferences."com.figma.Desktop").
#
# To re-pin: bump version + sha256 ONLY after testing that the new Electron's
# Chromium can actually create a WebGL context on this Mac. Test with stock
# `npx electron@<major> . /tmp/gltest` (canvas + getContext probe), never by
# eyeballing a changelog.
cask "figma" do
  version "126.10.13"
  sha256 "f160596f4f16d36a4347d9e01719d771b2fdea3d402b569dd98e5ba2e2b471e5"

  # Intel build (nadir). arm64 machines would want:
  # https://desktop.figma.com/mac-arm/Figma-#{version}.zip
  url "https://desktop.figma.com/mac/Figma-#{version}.zip"
  name "Figma"
  desc "Collaborative design tool"
  homepage "https://www.figma.com"

  auto_updates false # updater disabled via DisableUpdater — brew owns updates
  app "Figma.app"
end
