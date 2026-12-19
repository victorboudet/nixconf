# Hardware specifics for the Legion Pro 5 16IAX10H (Arrow Lake + RTX 5070 Ti Laptop).
# Most of the laptop quirks come from nixos-hardware (imported in default.nix).
#
# After booting the installer, compare with:
#   nixos-generate-config --no-filesystems --show-hardware-config
# and copy any extra initrd modules it lists into availableKernelModules below.
{ lib, modulesPath, ... }:
{
  imports = [ (modulesPath + "/installer/scan/not-detected.nix") ];

  nixpkgs.hostPlatform = "x86_64-linux";

  boot.initrd.availableKernelModules = [
    "xhci_pci" "thunderbolt" "vmd" "nvme" "usb_storage" "usbhid" "sd_mod"
  ];
  boot.kernelModules = [ "kvm-intel" ];

  hardware.cpu.intel.updateMicrocode = lib.mkDefault true;
  hardware.enableRedistributableFirmware = true;
}
