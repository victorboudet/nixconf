# Disk layout, applied by disko at install time. THIS WIPES THE DISK BELOW.
#
# nvme0 (the Linux disk) = WD SN8000S ...9U12.  Windows lives on ...6Z01 (nvme1) and is NOT touched.
# Check in the installer with `lsblk -f` + `ls -l /dev/disk/by-id/` before running disko:
# the target must be the disk that is NOT holding the ntfs partitions.
#
#   ESP 1G (vfat, /boot)
#   LUKS2 "cryptroot" -> btrfs with subvolumes:
#     @root /   @home /home   @nix /nix   @log /var/log
#     @microvms /var/lib/microvms   (agent VM disk images)
#     @agents   /srv/agents         (agent workspaces shared into the VMs; nosuid,nodev)
#     @snapshots /.snapshots        (btrbk snapshots of /home)
let
  opts = [ "compress=zstd:1" "noatime" ];
in
{
  disko.devices.disk.main = {
    type = "disk";
    device = "/dev/disk/by-id/nvme-WD_PC_SN8000S_SDEPNRK-1T00-1101_25100E4A9U12";
    content = {
      type = "gpt";
      partitions = {
        ESP = {
          size = "1G";
          type = "EF00";
          content = {
            type = "filesystem";
            format = "vfat";
            mountpoint = "/boot";
            mountOptions = [ "umask=0077" ];
          };
        };
        luks = {
          size = "100%";
          content = {
            type = "luks";
            name = "cryptroot";
            # disko asks for the passphrase interactively during install.
            settings.allowDiscards = true;
            content = {
              type = "btrfs";
              extraArgs = [ "-f" "-L" "nixos" ];
              subvolumes = {
                "@root" = { mountpoint = "/"; mountOptions = opts; };
                "@home" = { mountpoint = "/home"; mountOptions = opts; };
                "@nix" = { mountpoint = "/nix"; mountOptions = opts; };
                "@log" = { mountpoint = "/var/log"; mountOptions = opts; };
                "@microvms" = { mountpoint = "/var/lib/microvms"; mountOptions = opts; };
                "@agents" = { mountpoint = "/srv/agents"; mountOptions = opts ++ [ "nosuid" "nodev" ]; };
                "@snapshots" = { mountpoint = "/.snapshots"; mountOptions = opts; };
              };
            };
          };
        };
      };
    };
  };
}
