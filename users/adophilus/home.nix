{
  config,
  pkgs,
  lib,
  inputs,
  pkgs-unstable,
  end4dots,
  wifitui,
  gws,
  wstui-pkg,
  floci-pkg,
  ytd-pkg,
  lark-pkg,
  phonecam-pkg,
  open-design-pkg,
  # zenith-only (upstream has no Intel-macOS release); ? null keeps nadir
  # from having to pass it
  gitunia-pkg ? null,
  arbora-pkg ? null,
  modules,
  homeDirectory ? "/home/adophilus",
  ...
}:

let
  # Legcord with VA-API hardware video decode enabled.
  # nixpkgs' legcord doesn't expose commandLineArgs (its Electron flags are
  # hardcoded in installPhase), so we re-wrap via symlinkJoin to add the
  # Chromium VA-API video decode feature. Electron 38 (≈ Chromium 142) still
  # needs this explicitly; Chromium 143+ will enable it by default.
  #
  # NOTE: legcord has NO nixpkgs x86_64-darwin build, so on macOS install it
  # via Homebrew (`brew install --cask legcord`) or declare it under
  # homebrew.casks in darwin-configuration.nix. This VA-API wrapper is
  # Linux-only anyway (macOS uses VideoToolbox, not VA-API).
  legcord-vapi = pkgs-unstable.symlinkJoin {
    name = "legcord";
    paths = [ pkgs-unstable.legcord ];
    buildInputs = [ pkgs-unstable.makeWrapper ];
    postBuild = ''
      wrapProgram "$out/bin/legcord" \
        --add-flags "--enable-features=AcceleratedVideoDecodeLinuxGL"
    '';
  };

  # d2 without playwright-driver.browsers (~7.6GB). SVG export only.
  d2-lite = pkgs.d2.overrideAttrs (_: _: { buildInputs = [ ]; });

  # tunnel: reverse SSH tunnel to the VPS via autossh.
  # Multiple simultaneous tunnels via port-based subdomains.
  # Usage: tunnel <remote-port> <local-port>
  tunnel = pkgs.writeShellScriptBin "tunnel" ''
    if [ $# -lt 2 ]; then
      echo "Usage: tunnel <remote-port> <local-port>"
      echo "  tunnel 4098 3000    # localhost:3000 → vps:4098 → https://4098.tunnel.adophilus.com"
      echo "  tunnel 4099 8080    # localhost:8080 → vps:4099 → https://4099.tunnel.adophilus.com"
      exit 1
    fi
    REMOTE_PORT=$1
    LOCAL_PORT=$2
    DOMAIN="$REMOTE_PORT.tunnel.adophilus.com"
    echo -e "\033[1m🔒 SSH Tunnel\033[0m"
    echo -e "   \033[90mlocalhost:\033[0m$LOCAL_PORT \033[90m→ contabo.vpn:\033[0m$REMOTE_PORT \033[90m→\033[0m https://$DOMAIN"
    echo -e "   \033[90mauto-reconnect:\033[0m enabled   \033[90mCtrl+C to stop\033[0m"
    echo ""
    exec ${pkgs.autossh}/bin/autossh -M 0 -N \
      -o "ExitOnForwardFailure=yes" \
      -R "$REMOTE_PORT:localhost:$LOCAL_PORT" \
      contabo.vpn
  '';

  # floci-ui: clone the repo and run the compose stack via podman-compose
  floci-ui = pkgs.writeShellScriptBin "floci-ui" ''
    set -e
    DIR="''${FLOCI_UI_DIR:-$HOME/.local/share/floci-ui}"
    [ -d "$DIR/.git" ] || git clone --depth 1 https://github.com/floci-io/floci-ui.git "$DIR"
    cd "$DIR" || exit 1
    if [ $# -eq 0 ]; then
      exec podman-compose up
    else
      exec podman-compose "$@"
    fi
  '';

  # docker: shim over podman (same as NixOS's virtualisation.podman.dockerCompat
  # shim / the podman-docker package). Podman speaks the docker CLI surface
  # itself — compose included, via `podman compose` → podman-compose. Added to
  # packages only on darwin; zenith already gets a docker shim from dockerCompat.
  docker = pkgs.writeShellScriptBin "docker" ''
    exec podman "$@"
  '';

  # with-secrets: run a command with the sops-decrypted .env loaded into its
  # environment. Secrets stay scoped to that one process — not leaked into
  # your interactive shell. Usage: with-secrets opencode   (or any command)
  with-secrets = pkgs.writeShellScriptBin "with-secrets" ''
    SOPS_ENV="${config.sops.secrets."adophilus/env".path}"
    if [ ! -f "$SOPS_ENV" ]; then
      echo "with-secrets: secrets file not found at $SOPS_ENV" >&2
      exit 1
    fi
    set -a  # auto-export vars set by the sourced file
    . "$SOPS_ENV"
    set +a
    exec "$@"
  '';
in
{
  imports = [
    inputs.zen-browser.homeModules.twilight
    inputs.sops-nix.homeManagerModules.sops
  ]
  ++ modules;

  # ── Identity ──────────────────────────────────────────────────────────
  home.username = "adophilus";
  home.homeDirectory = homeDirectory;
  home.stateVersion = "24.05";

  # nixpkgs.config (allowUnfreePredicate + permittedInsecurePackages) now lives
  # in the system configs (configuration.nix / darwin-configuration.nix) —
  # home-manager uses global pkgs, so it belongs at the system level.

  # ── Packages ──────────────────────────────────────────────────────────
  home.packages =
    # ── Cross-platform packages (Linux + macOS) ──
    # Verified available on x86_64-darwin (Intel Mac). Packages also present in
    # the Linux-only list below dedup cleanly (identical derivations) on Linux.
    (with pkgs-unstable; [
      # Dev basics
      tree
      just
      dos2unix
      wget
      curlFull
      jq
      fzf
      # diff pair: diffnav (git-diff TUI) renders via the delta binary
      delta
      diffnav
      # PR review TUI (line comments) — pairs with the gh-dash R keybind.
      # Built from this host's pkgs-unstable (linux import on zenith, darwin
      # import on nadir) — a derivation is system-bound at callPackage time,
      # so cross-platform tools need one per-host instance, not the
      # x86_64-linux one from the flake-level let.
      (pkgs-unstable.callPackage ../../pkgs/gh-review/default.nix { })
      direnv
      openssl
      gnumake
      sqlite
      gh
      gcc
      ripgrep
      tldr
      zip
      unzip
      unar
      file
      nixfmt
      manix
      termdown
      cloudflared
      inetutils
      posting
      # mitmproxy  # nixpkgs build fails: msgpack<=1.1.2 required, nixpkgs has 1.2.1. Use: uvx mitmproxy
      mailhog
      autossh
      tunnel

      # Editors / terminals
      tmux
      # 26.05 refactored vim: viAlias/vimAlias args are gone (it now always
      # ships a `vi` symlink), so the old .override errors — plain pkgs.vim only
      pkgs.vim
      # opencode GUI — same flake input as the CLI (programs.opencode.package
      # below), so GUI and CLI stay in lockstep on both hosts.
      inputs.opencode.packages.${pkgs.stdenv.hostPlatform.system}.opencode-desktop

      # Containers (on macOS: podman machine init && podman machine start)
      podman
      podman-compose

      # Languages & toolchains
      lua
      luaPackages.luarocks
      lua-language-server
      deno
      nodejs_22
      pnpm
      bun
      biome
      go
      python3
      uv

      # Git
      gitoxide
      git-lfs
      gitui
      lazygit

      # Shell / prompt / fs / calc
      starship
      yazi
      libqalculate
      sshfs

      # Networking
      stunnel
      socat
      dig
      torsocks
      flyctl
      google-cloud-sdk
      awscli2
      rclone
      rustscan

      # Security / crypto
      age
      sops
      gopass
      gopass-jsonapi
      zbar

      # Media / docs / viewers
      ffmpeg
      imagemagick
      d2-lite
      mdbook
      tesseract
      cava
      xournalpp
      process-compose

      # System monitors / device tools
      bottom
      btop
      gdu
      dive
      scrcpy
      android-tools
      tokei

      # Misc desktop libs
      libnotify
      webp-pixbuf-loader
      gtk3
      discordo

      # Custom — built per-host in flake.nix
      ytd-pkg
      phonecam-pkg
      with-secrets

      # (pkgs.callPackage ../../pkgs/keybr-tui/default.nix { })

      # Open Design MCP wrapper (darwin: exec the app's daemon; Linux: stub error)
      (pkgs.callPackage ../../pkgs/open-design-mcp/default.nix { })

      # Chrome DevTools MCP wrapper (per-host chrome executablePath)
      (pkgs.callPackage ../../pkgs/chrome-devtools-mcp/default.nix { })

      # Google Workspace CLI (gws) — flake input, shared by both hosts.
      # x86_64-darwin works only because gws's own nixpkgs lock (2026-03
      # nixos-unstable) predates the Intel-darwin drop — don't
      # `nix flake update gws` past it.
      gws.packages.${pkgs.stdenv.hostPlatform.system}.default
    ])
    # ── Terminal, Linux-only: ghostty ──
    # (ungated it would source-build Zig+GTK forever on the Intel Mac)
    ++ lib.optionals pkgs.stdenv.isLinux [ pkgs.ghostty ]
    # ── Linux-only packages (Hyprland/Wayland, Linux media, containers, …) ──
    ++ lib.optionals pkgs.stdenv.isLinux (
      with pkgs-unstable;
      [
        pavucontrol
        qpwgraph
        tree

        tigervnc

        # Video drivers
        intel-media-driver
        libva
        libva-utils
        libva-vdpau-driver

        # 3D — nixpkgs blender is broken on x86_64-darwin; nadir uses the cask
        blender

        # PDF readers
        zathura

        # Email
        thunderbird

        # Task tracking (unfree; plugin-capable build >= 18.3.0)
        pkgs.super-productivity

        # Finances
        gnucash

        just
        posting

        # Notes
        dos2unix
        cloudflared

        # ADB tools
        scrcpy
        adbfs-rootless

        # Nix
        nixfmt
        manix

        # Timers
        termdown

        # Networking
        stunnel
        socat
        wget
        inetutils
        curlFull

        # Lua
        lua
        luaPackages.luarocks
        lua-language-server

        # Tmux
        tmux

        sshfs

        # Interop
        appimage-run

        # Google
        google-cloud-sdk

        acpi

        sqlite

        jq
        gnumake
        fzf
        direnv
        openssl

        # Python
        python3
        ffmpeg
        # mitmproxy

        # Crypto
        monero-gui
        electrum

        # Graphics
        obs-studio
        shotcut
        imagemagick

        # Networking
        wifitui.packages.${pkgs.stdenv.hostPlatform.system}.default

        # Torrent
        deluge

        # Notifications
        swaynotificationcenter
        libnotify
        webp-pixbuf-loader
        gtk-layer-shell
        gtk3
        gtksourceview3
        gobject-introspection
        upower
        yad
        ydotool
        libdbusmenu-gtk3

        # Video players
        vlc
        # mpv: zenith's UHD 620 has no AV1 hw decode entrypoint (vainfo), so
        # VLC's VA-API path renders AV1 as black video. mpv falls back to
        # software dav1d cleanly. Restored from f98c630's prune.
        mpv

        # Android
        android-tools
        nwg-look

        obsidian # removed
        grim

        # Code editors
        vscode-fhs

        # Dev tools
        gh
        flyctl
        gcc # C/C++ toolchain (provides cc/gcc/g++); needed for node-gyp native builds

        # Drives
        udiskie

        # Browsers (zen-browser is primary)
        tor-browser
        # firefox  # removed — using zen
        google-chrome
        mullvad-browser

        # Messaging
        telegram-desktop

        # Password management
        gopass
        gopass-jsonapi

        mdbook
        ags

        # Music
        pkgs.spotifywm

        # Clipboard
        cliphist
        slurp
        tesseract
        grimblast

        # Wayland
        wl-clipboard
        waypaper
        wlogout

        # Hyprland ecosystem
        hypridle
        hyprcursor
        hyprpaper
        hyprsome
        pkgs.hyprlock
        hyprpicker
        hyprshade

        # Containers
        dive
        podman-tui
        podman-compose

        # Discord TUI client
        discordo

        # System monitors
        bottom
        powertop
        btop

        # Disk analysis
        gdu

        gjs
        wayshot
        foot

        # Networking tools
        dig
        unixtools.netstat
        unixtools.route

        ltrace
        ripgrep
        tokei
        torsocks

        # Terminal
        starship

        # File manager
        yazi
        # GUI dual-pane file manager (Tauri, prebuilt AppImage wrap)
        arbora-pkg

        # Calculator
        libqalculate

        # Discord (Legcord — lightweight moddable client, wrapped with VA-API)
        # legcord-vapi  # removed — using legcord via Homebrew on Mac, evaluating on zenith

        # WhatsApp (terminal client with vim motions)
        wstui-pkg

        # Git
        gitoxide
        git-lfs
        gitui
        lazygit
        gitunia-pkg # terminal git client (zenith only — no Intel-macOS release)

        # Launchers
        brightnessctl
        rofi

        # Documentation
        tldr
        # zeal

        # Archive
        zip
        unzip

        # zig  # removed

        # penpot-desktop
        figma-linux

        rustscan

        file
        rclone

        # Playwright
        # playwright-driver.browsers  # removed — massive (~500MB+)

        gnome-network-displays

        # Desktop bar
        waybar
        gpu-screen-recorder
        satty
        zbar
        pamixer
        inotify-tools
        playerctl
        cava
        mpvpaper
        easyeffects

        usbutils

        # Floci — local cloud emulator for AWS/Azure
        floci-pkg
        floci-ui

        # Lark (work collab) — Linux-only: .deb-based feishu override, no darwin build
        lark-pkg
        # open-design-pkg

        # AWS
        awscli2

        # Notes / annotation
        xournalpp

        # Process manager
        process-compose
      ]
    )
    # ── macOS-only packages (nadir — the only darwin host) ──
    # Gated by platform, not hostname: zenith is the sole Linux host, so
    # isDarwin here ⇔ nadir (same convention as the Linux-only block above).
    ++ lib.optionals pkgs.stdenv.isDarwin (
      with pkgs-unstable;
      [
        # Containers — docker shim over podman (see let-binding above)
        docker

        # Foundry (forge/cast/anvil/chisel) — solidity dev toolchain for the
        # crypto-flashing investigation lab. 26.05 has 1.7.1 on x86_64-darwin;
        # note nadir's pkgs-unstable IS 26.05 (unstable dropped Intel Macs).
        foundry

        # AyuGram — tdesktop fork (ghost mode, anti-recall; shows up as plain
        # "Telegram Desktop" in Telegram's sessions list). Independent of the
        # Swift `telegram` cask (different app, different sessions). 26.05 pin
        # carries 6.7.8 (per-account ghost mode); upstream is already on 7.x —
        # bump with the next nixpkgs pin update.
        ayugram-desktop

        # ayu <profile> — launch an isolated AyuGram instance. tdesktop proxy
        # settings are per-INSTANCE (not per-account), so each -workdir below
        # carries its own tdata (logins) AND its own proxy = one IP per login.
        #   ayu          → shared default instance
        #   ayu tobi     → ~/.local/share/ayugram/tobi
        (writeShellScriptBin "ayu" ''
          # ayu [profile] — isolated AyuGram instance: own sessions, own proxy
          app="$(find -L "$HOME/Applications" /Applications -maxdepth 3 -name AyuGram.app 2>/dev/null | head -1)"
          [ -z "$app" ] && { echo "AyuGram.app not found — is ayugram-desktop installed?" >&2; exit 1; }
          if [ $# -eq 0 ]; then
            exec "$app/Contents/MacOS/AyuGram"
          fi
          exec "$app/Contents/MacOS/AyuGram" -many -workdir "$HOME/.local/share/ayugram/$1"
        '')
      ]
    );

  # ── Config file symlinks (nix store, read-only) ───────────────────────
  # For configs managed by activation scripts (copy from nix store),
  # see config/programs/*/default.nix
  home.file = {
    # Tor Browser → contabo tor gateway. user.js is re-applied at every
    # browser startup (declaration wins over runtime pref drift).
    # Profile name (9z2hgjka) is assigned by the nixpkgs wrapper on first
    # launch — if it ever changes, update the path. nadir's entry below
    # shares the same source file.
    ".tor project/firefox/9z2hgjka.default/user.js" = lib.mkIf pkgs.stdenv.isLinux {
      source = ../../home/.config/tor-browser/user.js;
    };

    # nadir's WireGuard conf — the imperative half of the launchd daemon
    # org.nixos.wireguard-vps (darwin-configuration.nix): daemon is
    # flake-owned, and now so is the conf it brings up. Secret-free by
    # design (key injected via PostUp from sops), which is what makes it
    # safe for the world-readable store. nadir-only — zenith's tunnel is
    # system-level (networking.wireguard in configuration.nix).
    ".config/wireguard/vps.conf" = lib.mkIf pkgs.stdenv.isDarwin {
      source = ../../home/.config/wireguard/vps.conf;
    };

    # Arbora (GUI file manager) — symlink the .app from the store into
    # ~/Applications so Spotlight/Launchpad see it. nadir-only: zenith's
    # AppImage branch exposes a plain bin/arbora instead.
    "Applications/Arbora.app" = lib.mkIf pkgs.stdenv.isDarwin {
      source = "${arbora-pkg}/Applications/Arbora.app";
    };

    # Raycast script command — launches Thunderbird's anon profile (user2).
    # writeShellScript so the store path is executable (Raycast refuses
    # non-exec scripts; plain home.file sources come out read-only).
    # One-time manual step: add ~/.config/raycast/script-commands as a
    # Script Command directory in Raycast settings (not nix-manageable).
    ".config/raycast/script-commands/tb-anon.sh" = lib.mkIf pkgs.stdenv.isDarwin {
      source = pkgs.writeShellScript "tb-anon.sh" ''
        # @raycast.schemaVersion 1
        # @raycast.title TB Anon
        # @raycast.mode silent
        # @raycast.icon 🧅
        # @raycast.packageName Thunderbird
        # nohup+&: detach so Raycast doesn't wait for Thunderbird to exit
        nohup /Applications/Thunderbird.app/Contents/MacOS/thunderbird -P user2 >/dev/null 2>&1 &
      '';
    };

    # Raycast script command — launches the AyuGram "tobi" profile (isolated
    # tdata + proxied). Same detach pattern as tb-anon; find -L because HM
    # apps live behind the ~/Applications/Home Manager Apps symlink.
    ".config/raycast/script-commands/ayu-tobi.sh" = lib.mkIf pkgs.stdenv.isDarwin {
      source = pkgs.writeShellScript "ayu-tobi.sh" ''
        # @raycast.schemaVersion 1
        # @raycast.title AyuGram Tobi
        # @raycast.mode silent
        # @raycast.icon 💬
        # @raycast.packageName AyuGram
        app="$(find -L "$HOME/Applications" /Applications -maxdepth 3 -name AyuGram.app 2>/dev/null | head -1)"
        [ -z "$app" ] && exit 1
        nohup "$app/Contents/MacOS/AyuGram" -many -workdir "$HOME/.local/share/ayugram/tobi" >/dev/null 2>&1 &
      '';
    };

    # Scripts
    # ".local/bin/ytd" = {
    #   source = ../../.local/bin/ytd;
    #   executable = true;
    # };

    ".config/bottom".source = ../../home/.config/bottom;

    ".config/zellij".source = ../../home/.config/zellij;
    ".config/ghostty".source = ../../home/.config/ghostty;
    ".config/swaync".source = ../../home/.config/swaync;
    ".config/rust-analyzer".source = ../../home/.config/rust-analyzer;

    # end-4/dots-hyprland configs (pinned flake input)
    ".config/ags".source = "${end4dots}/.config/ags";
    ".config/foot".source = "${end4dots}/.config/foot";
    ".config/qt5ct".source = "${end4dots}/.config/qt5ct";
    ".config/zshrc.d".source = "${end4dots}/.config/zshrc.d";
    ".config/chrome-flags.conf".source = "${end4dots}/.config/chrome-flags.conf";
  };

  # ── Session variables ─────────────────────────────────────────────────
  home.sessionVariables = {
    # PLAYWRIGHT_BROWSERS_PATH = "${pkgs-unstable.playwright-driver.browsers}";
    # PLAYWRIGHT_SKIP_VALIDATE_HOST_REQUIREMENTS = "1";
    # PLAYWRIGHT_HOST_PLATFORM_OVERRIDE = "ubuntu-24.04";
    # STARSHIP_CONFIG is set in config/programs/starship/default.nix
    PNPM_HOME = "${config.home.homeDirectory}/.local/share/pnpm";
    # nadir's mysql server (launchd agent) listens on /tmp/mysql.sock; the
    # nixpkgs client's compiled-in default is the Linux path /run/mysqld.
    # darwin-only: zenith now runs services.mysql (client on PATH, socket
    # at /run/mysqld) — this var would misdirect its client to /tmp.
    MYSQL_UNIX_PORT = lib.mkIf pkgs.stdenv.isDarwin "/tmp/mysql.sock";
  };

  # Shell-agnostic PATH entries (bash/zsh/fish all source these via HM).
  # bun global bin (opencode) + pnpm global bin (pi, lark, ...).
  home.sessionPath = [
    "${config.home.homeDirectory}/.bun/bin"
    "${config.home.homeDirectory}/.local/share/pnpm/bin"
  ];

  # ── Home Manager self-management ──────────────────────────────────────
  programs.home-manager.enable = true;

  # Re-index home-manager apps into macOS Spotlight after each rebuild.
  # home-manager symlinks .app bundles into /nix/store, which Spotlight is slow
  # to index; this forces it so the apps (ghostty, firefox, …) appear in search.
  # No-op on Linux (no ~/Applications/Home Manager Apps there).
  home.activation.reindexSpotlight = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    for app in "$HOME/Applications/Home Manager Apps"/*.app; do
      [ -e "$app" ] && /usr/bin/mdimport "$app" 2>/dev/null || true
    done
  '';

  # Set Zen Browser as the default web browser on macOS (http/https handlers).
  # Runs as the user (Launch Services defaults are per-user), after the apps are
  # linked. Re-applied each rebuild since macOS can reset the default browser.
  # No-op on Linux (duti is macOS-only).
  home.activation.setZenDefaultBrowser = lib.hm.dag.entryAfter [ "writeBoundary" ] (
    lib.optionalString pkgs.stdenv.isDarwin ''
      # Register Zen with Launch Services first (home-manager's symlinked apps
      # aren't always auto-registered, which makes duti fail with error -54),
      # then set it as the default http/https handler. Steps are non-fatal so a
      # hiccup doesn't abort the whole activation.
      for zen in "$HOME/Applications/Home Manager Apps"/Zen*.app; do
        [ -e "$zen" ] || continue
        /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$zen" || true
        ${pkgs.duti}/bin/duti -s app.zen-browser.zen https || true
        ${pkgs.duti}/bin/duti -s app.zen-browser.zen http || true
      done
    ''
  );

  # Zen Browser config lives in config/programs/zen-browser/default.nix
  # (single source for both hosts; previously duplicated here).

  # Git config lives in config/programs/git/default.nix (single source for
  # both hosts; previously duplicated here).

  # ── Fish shell ────────────────────────────────────────────────────────
  # Uses builtins.readFile so fish can freely write fish_variables at runtime.
  programs.fish = {
    enable = true;
    shellInit = builtins.readFile ../../home/.config/fish/config.fish;
    # Wrap opencode so it always runs with the sops secrets loaded.
    # (with-secrets is a bash script, so no recursion — exec opencode finds
    # the real binary on PATH, bypassing this fish alias.)
    shellAliases.opencode = "with-secrets opencode";
    # Thunderbird profiles: bare launch (or Raycast "Thunderbird") = default
    # = real mail; tb-anon = user2 (the Tor'd profile).
    shellAliases.tb-anon = "/Applications/Thunderbird.app/Contents/MacOS/thunderbird -P user2";
  };

  # ── Desktop entries ───────────────────────────────────────────────────
  xdg.desktopEntries.scrcpy = lib.mkIf pkgs.stdenv.isLinux {
    name = "scrcpy";
    genericName = "Android Remote Control";
    exec = "scrcpy --render-driver=opengles2";
    icon = "scrcpy";
    terminal = false;
    categories = [
      "Utility"
      "RemoteAccess"
    ];
    settings = {
      StartupNotify = "false";
    };
  };

  # ── Services ──────────────────────────────────────────────────────────
  services.swayosd = lib.mkIf pkgs.stdenv.isLinux {
    enable = true;
    topMargin = 0.9;
    stylePath = "${config.home.homeDirectory}/.config/swayosd/style.css";
  };
  # services.hypridle is managed in config/programs/hypridle/default.nix

  sops = {
    # age.keyFile = "/home/adophilus/.age-key.txt";
    age.keyFile = "/var/lib/sops-nix/key.txt";
    secrets."adophilus/env" = {
      sopsFile = ./secrets/env;
      format = "dotenv";
    };
    # nadir's wireguard key — decrypted to
    # ~/.config/sops-nix/secrets/adophilus/wg-nadir-key and injected by the
    # PostUp hook in ~/.config/wireguard/vps.conf (no secret in the conf).
    secrets."adophilus/wg-nadir-key" = {
      sopsFile = ./secrets/wg-nadir-key;
      format = "binary";
    };
  };

  xdg.mimeApps = lib.mkIf pkgs.stdenv.isLinux {
    enable = true;
    defaultApplicationPackages = [ ];

    defaultApplications = {
      "text/html" = "zen-twilight.desktop";
      "x-scheme-handler/http" = "zen-twilight.desktop";
      "x-scheme-handler/https" = "zen-twilight.desktop";
      "x-scheme-handler/chrome" = "zen-twilight.desktop";
      "x-scheme-handler/about" = "zen-twilight.desktop";
      "x-scheme-handler/unknown" = "zen-twilight.desktop";
      "application/xhtml+xml" = "zen-twilight.desktop";
      "application/x-extension-htm" = "zen-twilight.desktop";
      "application/x-extension-html" = "zen-twilight.desktop";
      "application/x-extension-shtml" = "zen-twilight.desktop";
      "application/x-extension-xhtml" = "zen-twilight.desktop";
      "application/x-extension-xht" = "zen-twilight.desktop";

      "application/pdf" = "org.pwmt.zathura.desktop";

      "x-scheme-handler/tg" = "org.telegram.desktop.desktop";
      "x-scheme-handler/tonsite" = "org.telegram.desktop.desktop";
      # "x-scheme-handler/discord" = "legcord.desktop";  # legcord removed
      "x-scheme-handler/discord-1216669957799018608" = "discord-1216669957799018608.desktop";
      "x-scheme-handler/postman" = "Postman.desktop";
      "x-scheme-handler/figma" = "figma-linux.desktop";

      "x-scheme-handler/mailspring" = "Mailspring.desktop";
      "x-scheme-handler/mailto" = "userapp-Thunderbird-A9DVM3.desktop";
      "message/rfc822" = "userapp-Thunderbird-A9DVM3.desktop";
      "x-scheme-handler/mid" = "userapp-Thunderbird-A9DVM3.desktop";
      "x-scheme-handler/news" = "userapp-Thunderbird-CVXNM3.desktop";
      "x-scheme-handler/snews" = "userapp-Thunderbird-CVXNM3.desktop";
      "x-scheme-handler/nntp" = "userapp-Thunderbird-CVXNM3.desktop";
      "x-scheme-handler/feed" = "userapp-Thunderbird-OU2OM3.desktop";
      "application/rss+xml" = "userapp-Thunderbird-OU2OM3.desktop";
      "application/x-extension-rss" = "userapp-Thunderbird-OU2OM3.desktop";
      "x-scheme-handler/webcal" = "userapp-Thunderbird-EEW2M3.desktop";
      "text/calendar" = "userapp-Thunderbird-EEW2M3.desktop";
      "application/x-extension-ics" = "userapp-Thunderbird-EEW2M3.desktop";
      "x-scheme-handler/webcals" = "userapp-Thunderbird-EEW2M3.desktop";
    };

    associations.added = {
      "x-scheme-handler/tg" = "org.telegram.desktop.desktop";
      "x-scheme-handler/tonsite" = "org.telegram.desktop.desktop";
      "x-scheme-handler/mailto" = "userapp-Thunderbird-A9DVM3.desktop";
      "x-scheme-handler/mid" = "userapp-Thunderbird-A9DVM3.desktop";
      "x-scheme-handler/news" = "userapp-Thunderbird-CVXNM3.desktop";
      "x-scheme-handler/snews" = "userapp-Thunderbird-CVXNM3.desktop";
      "x-scheme-handler/nntp" = "userapp-Thunderbird-CVXNM3.desktop";
      "x-scheme-handler/feed" = "userapp-Thunderbird-OU2OM3.desktop";
      "application/rss+xml" = "userapp-Thunderbird-OU2OM3.desktop";
      "application/x-extension-rss" = "userapp-Thunderbird-OU2OM3.desktop";
      "x-scheme-handler/webcal" = "userapp-Thunderbird-EEW2M3.desktop";
      "x-scheme-handler/webcals" = "userapp-Thunderbird-EEW2M3.desktop";
      "x-scheme-handler/http" = "zen-twilight.desktop";
      "x-scheme-handler/https" = "zen-twilight.desktop";
      "x-scheme-handler/chrome" = "zen-twilight.desktop";
    };
  };

  # Tor Browser: enter the tor network via the mesh relay (microsocks on
  # contabo, 10.100.0.1:1080). user.js is the one profile file the browser
  # only ever READS (it rewrites torrc/prefs.js, never this) — prefs get
  # applied at every startup, then pushed to tor via the control port.
  # Pref names/types per TorSettings.sys.mjs (TorProxyType: Socks4=0,
  # Socks5=1, HTTPS=2) — verified working 2026-09-06 (lsof + GETCONF).
  # NOTE: profile dir is hash-named (gwe3nnhs.default) — a FRESH profile
  # needs this path repointed.
  home.file.".Library/Application Support/TorBrowser-Data/Browser/gwe3nnhs.default/user.js" =
    lib.mkIf pkgs.stdenv.isDarwin
      { source = ../../home/.config/tor-browser/user.js; };

  programs.opencode = {
    package = inputs.opencode.packages.${pkgs.stdenv.hostPlatform.system}.opencode;
    web.environmentFile = config.sops.secrets."adophilus/env".path;
    # nadir: bind all interfaces so `opencode attach http://nadir.vpn:4096`
    # reaches it over the wireguard mesh (module default is loopback-only).
    # 0.0.0.0 rather than the tunnel IP: survives the launchd/wireguard boot
    # race; still gated by the server password + home NAT. zenith keeps the
    # loopback default.
    web.extraArgs = lib.mkIf pkgs.stdenv.isDarwin (
      lib.mkForce [
        "--hostname"
        "0.0.0.0"
        "--port"
        "4096"
      ]
    );
  };
  services.opencode-a2a.enable = true; # zenith + nadir only

  # ── macOS: start the podman machine VM at login ─────────────────────
  # Upstream recipe: containers/podman docs/tutorials/macos_autostart.md.
  # home-manager declares launchd.agents on all platforms; the plist only
  # makes sense on darwin, so this evaluates to {} on zenith.
  launchd.agents = lib.mkIf pkgs.stdenv.isDarwin {
    podman-machine = {
      enable = true;
      config = {
        ProgramArguments = [
          "${config.home.profileDirectory}/bin/podman"
          "machine"
          "start"
          "podman-machine-default"
        ];
        # One-shot: boots the VM then exits. AbandonProcessGroup is required,
        # otherwise launchd kills the whole process group (VM included) when
        # the podman command exits. Do NOT add KeepAlive — restart loop.
        RunAtLoad = true;
        AbandonProcessGroup = true;
        StandardOutPath = "/tmp/podman-machine-start.log";
        StandardErrorPath = "/tmp/podman-machine-start.err.log";
      };
    };
  };

  # Managing hyprland from nixos config
  # wayland.windowManager.hyprland = {
  #     enable = true;
  #     plugins = [ inputs.hypr-dynamic-cursors.packages.${pkgs.system}.hypr-dynamic-cursors ];
  # };
}
