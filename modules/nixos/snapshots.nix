# Hourly btrfs snapshots of /home and of the agent workspaces (/srv/agents) into
# /.snapshots (same filesystem, so they are instant).
# Restore a file:  ls /.snapshots/   then copy it back.
#
# These snapshots share the disk's failure domain: they protect against `rm` and
# bad agent edits, not against a dead or stolen disk. Keep an off-device backup
# of /home and /srv/agents as well (see README, "Backups").
{
  services.btrbk.instances.local = {
    onCalendar = "hourly";
    settings = {
      timestamp_format = "long";
      snapshot_preserve_min = "6h";
      snapshot_preserve = "24h 7d 4w";
      volume."/" = {
        snapshot_dir = ".snapshots";
        # Snapshot names are <basename>.<timestamp>: home.* and agents.*
        subvolume = {
          "home" = { };
          "srv/agents" = { };
        };
      };
    };
  };
}
