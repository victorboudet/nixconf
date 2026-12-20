# Hybrid graphics: Intel iGPU drives the desktop, the RTX 5070 Ti sleeps until something needs it.
#
# nixos-hardware (lenovo-legion-16iax10h) already sets: NVIDIA open driver (Blackwell),
# PRIME offload with the right bus IDs (iGPU 00:02.0, dGPU 02:00.0), the Legion module, thermald.
#
#  - Hyprland is pinned to the iGPU (AQ_DRM_DEVICES=/dev/dri/igpu, see desktop.nix),
#    so the compositor never wakes the dGPU.
#  - fine-grained power management = RTD3: the dGPU powers off (D3cold) when idle and
#    wakes up by itself when a CUDA program (Ollama, PyTorch...) or `nvidia-offload <app>` starts.
#  - Boot entry "battery-saver" removes the dGPU entirely (like envycontrol integrated).
#
# Check the dGPU state any time:  agent gpu   (suspended = asleep, active = awake)
{ lib, ... }:
{
  hardware.graphics = {
    enable = true;
    enable32Bit = true;
  };

  hardware.nvidia = {
    modesetting.enable = true;
    powerManagement.enable = true;
    powerManagement.finegrained = true;
    nvidiaSettings = false;
  };

  hardware.nvidia.primeBatterySaverSpecialisation = true;

  # CUDA in rootless docker (CDI). Disabled in battery-saver, where there is no driver.
  hardware.nvidia-container-toolkit.enable = true;
  specialisation.battery-saver.configuration = {
    hardware.nvidia-container-toolkit.enable = lib.mkForce false;
    environment.etc."agent-hub/profile".text = lib.mkForce "battery-saver";
  };

  # Which boot entry is running, for `agent gpu` and the panel.
  environment.etc."agent-hub/profile".text = "default";

  # Stable names for the two GPUs: /dev/dri/igpu and /dev/dri/dgpu.
  # (by-path names contain ':' which breaks AQ_DRM_DEVICES.)
  services.udev.extraRules = ''
    SUBSYSTEM=="drm", KERNEL=="card*", KERNELS=="0000:00:02.0", SYMLINK+="dri/igpu"
    SUBSYSTEM=="drm", KERNEL=="card*", KERNELS=="0000:02:00.0", SYMLINK+="dri/dgpu"
  '';
}
