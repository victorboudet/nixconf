# Hourly btrfs snapshots of /home into /.snapshots (same filesystem, so they are instant).
# Restore a file:  ls /.snapshots/   then copy it back.
{
  services.btrbk.instances.home = {
    onCalendar = "hourly";
    settings = {
      timestamp_format = "long";
      snapshot_preserve_min = "6h";
      snapshot_preserve = "24h 7d 4w";
      volume."/" = {
        snapshot_dir = ".snapshots";
        subvolume = "home";
      };
    };
  };
}
