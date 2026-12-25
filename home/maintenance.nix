{ pkgs, osConfig, ... }:
# Weekly update, prepared but NOT applied.
# Once a week (checked daily, only on AC power) this bumps every flake input in
# ~/nixconf/flake.lock and builds the new system in the background. It never switches.
# If the build works, you get a notification: `updates` shows what changed, then the usual
# `preflight` → `rebuild-test` → `rebuild` is instant (everything is already built).
# Commit flake.lock once you are happy with it.
# If the build fails, flake.lock is put back as it was and the notification says so
# (`update-log` for the details). Nothing is retried until the next day.
# Run it now: `update-now`. Turn it off: drop ./maintenance.nix from home/default.nix.
let
  host = osConfig.networking.hostName;

  nixconfUpdate = pkgs.writeShellApplication {
    name = "nixconf-update";
    runtimeInputs = [ osConfig.nix.package pkgs.git pkgs.coreutils pkgs.diffutils pkgs.findutils pkgs.libnotify ];
    text = ''
      repo="$HOME/nixconf"
      state="''${XDG_STATE_HOME:-$HOME/.local/state}/nixconf-update"
      mkdir -p "$state"
      notify() { notify-send -a nixconf-update "$@" || true; }

      # Weekly: the timer fires daily so a day on battery or offline only delays it.
      if [ "''${1:-}" != "--force" ] && [ -n "$(find "$state/last-success" -mtime -6 2>/dev/null)" ]; then
        echo "Last successful run less than a week ago, nothing to do."
        exit 0
      fi

      cd "$repo"
      cp flake.lock "$state/flake.lock.before"

      if ! nix flake update --flake "$repo" 2>&1 | tee "$state/inputs.txt"; then
        cp "$state/flake.lock.before" flake.lock
        echo "flake update failed (offline?), retrying tomorrow."
        exit 0
      fi

      if cmp -s flake.lock "$state/flake.lock.before"; then
        echo "Already up to date."
        touch "$state/last-success"
        exit 0
      fi

      # The out-link is a GC root: the weekly GC keeps the prepared system.
      if ! nix build "$repo#nixosConfigurations.${host}.config.system.build.toplevel" \
            --out-link "$state/system" --print-build-logs; then
        cp "$state/flake.lock.before" flake.lock
        notify -u critical "NixOS update: build failed" \
          "flake.lock restored. Details: update-log. Retrying tomorrow."
        exit 1
      fi

      nix store diff-closures /run/current-system "$state/system" > "$state/changes.txt" || true
      touch "$state/last-success"
      n=$(grep -c "Updated input" "$state/inputs.txt" || true)
      notify "NixOS update ready" \
        "$n input(s) updated, built, not applied. See: updates. Then rebuild-test, rebuild."
    '';
  };
in
{
  home.packages = [ nixconfUpdate ];

  systemd.user.services.nixconf-update = {
    Unit = {
      Description = "Update flake.lock and build the new system (does not switch)";
      ConditionACPower = true;
    };
    Service = {
      Type = "oneshot";
      ExecStart = "${nixconfUpdate}/bin/nixconf-update";
      Nice = 19;
    };
  };

  systemd.user.timers.nixconf-update = {
    Unit.Description = "Weekly NixOS update preparation";
    Timer = {
      OnCalendar = "daily";
      Persistent = true;
      RandomizedDelaySec = "1h";
    };
    Install.WantedBy = [ "timers.target" ];
  };

  programs.fish.shellAbbrs = {
    updates = "cat ~/.local/state/nixconf-update/inputs.txt ~/.local/state/nixconf-update/changes.txt";
    update-log = "journalctl --user -u nixconf-update -e";
    update-now = "nixconf-update --force";
  };
}
