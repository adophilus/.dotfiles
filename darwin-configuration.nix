# macOS system-level config (nix-darwin) for the Intel Mac.
# Apply with: darwin-rebuild switch --flake .#nadir
{
  pkgs,
  ...
}:
{
  nixpkgs.hostPlatform = "x86_64-darwin";

  # Primary user — required by recent nix-darwin for homebrew.enable (and
  # other per-user system options).
  system.primaryUser = "adophilus";

  # nixpkgs config — system-level (home-manager uses global pkgs, so this
  # belongs here, not in home.nix). Mirrors configuration.nix on zenith.
  nixpkgs.config = {
    permittedInsecurePackages = [ "electron-37.10.3" ];
    allowUnfreePredicate =
      pkg:
      builtins.elem (pkgs.lib.getName pkg) [
        "postman"
        "spotify"
        "google-chrome"
        "zoom"
        "code"
        "vscode"
        "discord"
        "legcord"
        "obsidian"
        "arbora"
        "osu-lazar"
      ];
  };

  # Hostname — nadir (the celestial opposite of zenith). Sets HostName
  # (terminal/ssh prompt), LocalHostName (Bonjour .local), ComputerName (Finder).
  networking.hostName = "nadir";
  networking.localHostName = "nadir";
  networking.computerName = "Nadir";

  # /etc/hosts, replaced wholesale (nix-darwin has no networking.extraHosts).
  # Standard macOS entries + wireguard mesh names (mDNS can't cross wg — no
  # broadcast domain; and .local is reserved by mDNSResponder, hence .vpn).
  environment.etc.hosts.text = ''
    127.0.0.1 localhost
    255.255.255.255 broadcasthost
    ::1 localhost
    10.100.0.1 contabo.vpn
    10.100.0.2 zenith.vpn
    10.100.0.3 nadir.vpn
  '';

  # Set once, never change. 4 = Sonoma era. Verify on first `darwin-rebuild`.
  system.stateVersion = 4;

  # Determinate Nix manages the Nix installation itself — nix-darwin must not
  # fight it for the daemon / nix.conf. If you used upstream Nix instead, set
  # this to true (or remove it).
  nix.enable = false;

  # SSH (Remote Login) — key-only auth, mirroring zenith. macOS opens port 22
  # automatically when Remote Login is enabled (no separate firewall rule needed).
  services.openssh = {
    enable = true;
    extraConfig = ''
      PasswordAuthentication no
      KbdInteractiveAuthentication no
      # Let inbound sessions carry their locale — without this every ssh
      # drops to LANG=C and starship/fish draw glyphs (❯ etc) for 1970s
      # terminals. Client side sends LANG/LC_* by default (SendEnv).
      AcceptEnv LANG LC-*
    '';
  };

  # Fish shell — enabled at system level so it's on PATH for the login shell.
  programs.fish.enable = true;

  # WireGuard client (vps tunnel, conf at ~/.config/wireguard/vps.conf).
  # macOS has no kernel wireguard — wireguard-go is the userspace data plane,
  # wg-quick uses it to create a utun device. Bring up with:
  #   sudo wg-quick up ~/.config/wireguard/vps.conf
  # (from nixpkgs 26.05 — the last release supporting x86_64-darwin)
  environment.systemPackages = with pkgs; [
    wireguard-tools
    wireguard-go
    # mysql client CLI (server runs via launchd.user.agents.mysql below)
    mysql84
  ];

  # WireGuard tunnel at boot. macOS-native equivalent of the systemd unit the
  # Linux boxes get from networking.wireguard: wg-quick creates the utun
  # device via the userspace wireguard-go backend. The private key itself
  # lives in the sops-decrypted file (HM decrypts at darwin-rebuild; the file
  # persists across reboots on macOS, so the boot-time daemon can read it) —
  # vps.conf has no secret in it and injects the key via PostUp.
  launchd.daemons.wireguard-vps = {
    command = pkgs.writeShellScript "wireguard-vps" ''
      export PATH="${pkgs.wireguard-tools}/bin:${pkgs.wireguard-go}/bin:$PATH"
      exec ${pkgs.wireguard-tools}/bin/wg-quick up /Users/adophilus/.config/wireguard/vps.conf
    '';
    serviceConfig = {
      UserName = "root";
      RunAtLoad = true;
      # restart only on failure — a clean exit means the tunnel is
      # configured and wg-quick is done (re-running it would error).
      KeepAlive.SuccessfulExit = false;
    };
  };

  # chrome-cdp-forwarder — nadir's mirror of zenith's chrome-cdp-proxy
  # (configuration.nix): forwards utun4:9222 -> 127.0.0.1:9222 so agents
  # on other mesh hosts can drive this Mac's lazily-started hub Chrome
  # (pkgs/chrome-devtools-mcp). launchd has no systemd-socket-proxyd, so
  # a resident socat stands in (fork = one process per connection). Bind
  # is wg-IP-only — the tunnel is the ACL, CDP itself has zero auth.
  # KeepAlive covers the boot race: socat can't bind 10.100.0.3 until
  # wireguard-vps creates utun4 (no FreeBind equivalent on macOS), so it
  # exits non-clean and launchd relaunches it until the address exists.
  launchd.daemons.chrome-cdp-forwarder = {
    command = pkgs.writeShellScript "chrome-cdp-forwarder" ''
      exec ${pkgs.socat}/bin/socat TCP-LISTEN:9222,bind=10.100.0.3,fork,reuseaddr TCP:127.0.0.1:9222
    '';
    serviceConfig = {
      UserName = "adophilus";
      RunAtLoad = true;
      KeepAlive.SuccessfulExit = false;
    };
  };

  # MySQL — hand-rolled stand-in for NixOS's services.mysql: nix-darwin has no
  # mysql module, so this is a launchd user agent (starts at login, KeepAlive
  # resurrects on crash; clean stop stays stopped — same as the daemons above)
  # with first-run data-dir init inline, mirroring brew's plist wrapper.
  # pkgs.mysql has no alias on x86_64-darwin (26.05) — mysql84 is the LTS that
  # evaluates. Root is passwordless (`mysql -uroot`); socket /tmp/mysql.sock.
  launchd.user.agents.mysql = {
    command = pkgs.writeShellScript "mysql-agent" ''
      dataDir="/Users/adophilus/.local/share/mysql"
      # first run: initialize (passwordless root); stderr kept for debugging
      if [ ! -d "$dataDir/mysql" ]; then
        ${pkgs.mysql84}/bin/mysqld --initialize-insecure --datadir="$dataDir" \
          >/Users/adophilus/.local/share/mysql-init.log 2>&1
      fi
      exec ${pkgs.mysql84}/bin/mysqld --datadir="$dataDir" --socket=/tmp/mysql.sock
    '';
    serviceConfig = {
      RunAtLoad = true;
      KeepAlive.SuccessfulExit = false;
      # nixpkgs' compiled-in default socket is the Linux path /run/mysqld
      # (its parent dir doesn't exist on macOS → instant crash-loop); pin to
      # the macOS-conventional /tmp/mysql.sock. Client must match:
      # mysql -uroot -S /tmp/mysql.sock (or export MYSQL_UNIX_PORT). stderr
      # lands in mysql.err.log — this build writes no <host>.err in datadir.
      StandardErrorPath = "/Users/adophilus/.local/share/mysql.err.log";
    };
  };

  # Postgres — mirror of zenith's (configuration.nix); keep the two in step.
  # nix-darwin's module differs: it's a launchd user agent running as
  # adophilus (no postgres OS user, so no `sudo -u postgres`), and it doesn't
  # create dataDir — /var/lib isn't user-writable, hence $HOME. The identMap
  # stands in for zenith's postgres-peer line: `psql -U postgres` as me.
  services.postgresql = {
    enable = true;
    package = pkgs.postgresql_16;
    enableTCPIP = true;
    dataDir = "/Users/adophilus/.local/share/postgresql/16";
    identMap = ''
      # map    os-user    pg-role
      superuser adophilus  postgres
    '';
    authentication = pkgs.lib.mkOverride 10 ''
      # type db   user       address       method
      local  all  postgres                 peer map=superuser # superuser: psql -U postgres
      local  all  all                      peer          # dev via socket: OS user -> role
      host   all  all       127.0.0.1/32   scram-sha-256 # TCP loopback: password required
      host   all  all       ::1/128        scram-sha-256
    '';
  };

  # home-manager CANNOT set the login shell on macOS — only nix-darwin (or
  # manual `chsh`) can. This makes fish the login shell for adophilus.
  environment.shells = [ "${pkgs.fish}/bin/fish" ];
  users.users.adophilus = {
    shell = pkgs.fish;
    home = "/Users/adophilus";
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGMOszuqNs3PhCKOhCejkol4u4/vRgLP1s2vCT9nJo4D adophilus@nadir"
      # vps (root@contabo) — reaches nadir over the wireguard tunnel
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICv8JOH5fkPP8uxOud6DRRh1UsPkSj5xjKk8uo1VxLmv root@contabo"
    ];
  };

  # Fonts — installed so macOS CoreText (and ghostty) can see them.
  fonts.packages = [
    pkgs.nerd-fonts.hurmit
    pkgs.nerd-fonts.profont
    pkgs.nerd-fonts.space-mono
    pkgs.nerd-fonts.bigblue-terminal
    pkgs.nerd-fonts._3270
    pkgs.nerd-fonts.monofur
  ];

  # nix-homebrew — installs Homebrew ITSELF via Nix (into /usr/local on Intel),
  # so brew is declarative rather than curl|bash. Sits under nix-darwin's
  # homebrew module below (which manages casks/brews), and fixes the
  # "Homebrew doesn't seem to be installed" error.
  nix-homebrew = {
    enable = true;
    user = "adophilus"; # owner of the Homebrew prefix
    # NOTE: do NOT set enableRosetta on Intel (assertion fails).
    # enableFlakes does NOT exist (removed). mutableTaps defaults to true.

    # Personal tap, vendored in this repo at tap/homebrew-penpot. With
    # mutableTaps=true, activation rsyncs the derivation's content to
    # $HOMEBREW_LIBRARY/Taps/<key> — plain content copy, no git involved.
    # Key must be <user>/homebrew-<name>: brew resolves tap adophilus/penpot
    # to Taps/adophilus/homebrew-penpot (it strips the homebrew- prefix).
    # taps is attrsOf types.package, so the ./path needs a runCommand wrap.
    taps."adophilus/homebrew-penpot" = pkgs.runCommand "homebrew-penpot" { } ''
      cp -r ${./tap/homebrew-penpot} "$out"
    '';

    # Pinned Figma — see tap/homebrew-figma/Casks/figma.rb for why 126.11+
    # (Electron 44) is unusable on this Mac and why it must stay frozen.
    taps."adophilus/homebrew-figma" = pkgs.runCommand "homebrew-figma" { } ''
      cp -r ${./tap/homebrew-figma} "$out"
    '';

    # Homebrew 4.6+ tap trust: non-official taps need explicit trust before
    # their casks install. nix-homebrew runs `brew trust` at activation.
    # (Trust entries are NOT auto-removed — `brew untrust` to undo by hand.)
    trust.taps = [ "adophilus/penpot" "adophilus/figma" ];
  };

  # Homebrew cask/brew management — driven by the brew binary nix-homebrew
  # installs above.
  homebrew = {
    enable = true;
    onActivation = {
      cleanup = "uninstall"; # remove casks/brews not listed here (declarative reconcile)
      autoUpdate = false; # skip `brew update` on each activation (faster rebuilds)
      upgrade = false; # skip `brew upgrade` on each activation
    };
    taps = [
      "nikitabobko/homebrew-tap" # aerospace tiling WM
    ];
    # GUI apps (.app bundles)
    casks = [
      "legcord"
      "whatsapp"
      "telegram" # native Swift client (not telegram-desktop, the Qt one)
      # NOT upstream "figma" — pinned fork of the cask in our personal tap.
      # 126.11+ (Electron 44/Chromium 152) can't create WebGL contexts on
      # this Iris Pro/OCLP Mac; 126.10.13 (Electron 43) is the last good one.
      # The in-app updater is frozen via DisableUpdater below.
      "adophilus/figma/figma"
      # penpot — no cask upstream (unofficial Electron wrapper, Linux-only in
      # nixpkgs); self-hosted cask from the personal tap (nix-homebrew.taps)
      "adophilus/penpot/penpot"
      "open-design"
      "google-chrome"
      # email — cask not home-manager pkg so Spotlight indexes the .app
      "thunderbird"
      # media
      "vlc"
      "obsidian"
      "obs"
      "shotcut"
      "blender" # nixpkgs broken on x86_64-darwin — cask gives the .app
      "gimp" # image editing
      # games
      "epic-games"
      # private browsing
      "tor-browser"
      "mullvad-browser"
      "mullvadvpn" # Mullvad VPN app (VPN, unrelated to mullvad-browser)
      # crypto
      "monero-wallet"
      "electrum"
      # other
      "transmission"
      "gnucash"
      "claude" # Claude Desktop
      # todo/time-tracker — exists in nixpkgs, but cask keeps the .app
      # Spotlight-indexed (same reasoning as thunderbird above)
      "super-productivity"
      "scroll-reverser" # independent trackpad/mouse scroll direction
      # launcher — Spotlight can't index the symlinked .apps that nix/hm
      # drop into ~/Applications (mdworker doesn't follow symlinks into
      # /nix/store); Raycast enumerates app dirs itself, symlinks included.
      "raycast"
      # work
      "lark"
      "visual-studio-code" # Mercor "Application Users - VS Code on macOS" gig requires the real cask .app
      "zed" # Mercor Dawn task main app — cask ships x86_64 builds (Intel OK)
      # tiling window manager (i3-style, no SIP changes)
      "nikitabobko/homebrew-tap/aerospace"
      "ghostty" # cask, not nixpkgs — Intel-Mac nix build source-builds Zig+GTK forever (see home.nix)
      # opencode-desktop removed as cask — now from the opencode flake via
      # home-manager (users/adophilus/home.nix, cross-platform packages).
      "kdenlive"
    ];
    # CLI tools come from nix (home.packages); no Homebrew brews. opencode is
    # installed standalone so it doesn't pull a Homebrew node that shadows nix's.
    brews = [ ];
  };

  # ── Headless corner-machine behavior ─────────────────────────────────
  # Keep awake with the lid closed (macOS equivalent of zenith's
  # services.logind.lidSwitch = "ignore"). `disablesleep` — NOT `sleep 0`,
  # which only stops idle sleep, not lid-close sleep. Explicit Sleep from
  # the  menu still works when you want it. Keep the Mac plugged in:
  # with sleep disabled, a closed lid on battery just drains.
  # (pmset persists across boots; the activation script keeps it owned
  # by the flake.)
  system.activationScripts.postActivation.text = ''
    /usr/bin/pmset -a disablesleep 1
  '';

  # NOTE (tor gateway): Tor Browser's control-port manager overrides ALL
  # file-level config (torrc AND torrc-defaults) at launch — verified via
  # GETCONF: line present in file, option unset in the running tor.
  # The proxy is therefore set in the browser's own connection settings
  # (UI), which is the authoritative store the browser re-applies itself.

  # Dock — hidden for good; apps launch via Raycast instead. autohide alone
  # still reveals on edge-hover; the huge delay (seconds before reveal)
  # makes that effectively never happen.
  # re-enabled 2026-12-19: recording done, dock gone again
  system.defaults.dock.autohide = true;
  system.defaults.dock.autohide-delay = 1000.0;

  # Free up ⌘+Space from Spotlight so Raycast can take it (Raycast's own
  # hotkey is set inside the app, Preferences > General — not nix-managed).
  # No dedicated nix-darwin option for this; CustomUserPreferences just runs
  # `defaults write` as the primary user. Writing the plist alone doesn't
  # take effect live (symbolic hotkeys are cached in memory) — log out and
  # back in after `darwin-rebuild switch` for it to apply. No reboot needed.
  system.defaults.CustomUserPreferences."com.apple.symbolichotkeys" = {
    AppleSymbolicHotKeys."64" = {
      enabled = false;
      value = {
        type = "standard";
        parameters = [
          32
          49
          1048576
        ]; # space, keycode 49, cmd modifier
      };
    };
  };

  # Freeze Figma's in-app updater, or it silently reinstalls the Electron-44
  # generation that breaks WebGL on this machine (see tap/homebrew-figma).
  # Official key: help.figma.com article 17719332934167.
  system.defaults.CustomUserPreferences."com.figma.Desktop".DisableUpdater = true;

  # TODO (curate on the Mac): system.defaults.* (finder), more casks.
}
