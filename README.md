# nixconf: legion, the agent hub

NixOS for a Lenovo Legion Pro 5 16IAX10H (Arrow Lake + RTX 5070 Ti Laptop).
The whole machine is this repo: system, dotfiles, theme, and the agent VMs.

| | |
|---|---|
| **Desktop** | Hyprland 0.57 (Lua config) on the Intel iGPU, 2560×1600 @ 240 Hz, scale 1.6 |
| **Shell UI** | Custom Quickshell: bar, app launcher, notifications, agent panel |
| **Look** | Minimal mono + Tokyo Night accents, one palette in `theme/palette.nix` |
| **Agents** | Claude Code / Codex in **microVMs** (own kernel, own disk, no LAN), on demand |
| **Local models** | Ollama on the RTX 5070 Ti (CUDA), started on demand; GPU sleeps otherwise |
| **Disk** | LUKS2 + btrfs (subvolumes), hourly snapshots of `/home` |
| **Terminal** | kitty + fish + starship (your Tokyo Night prompt) |

## Layout

```
flake.nix                 inputs: nixpkgs (unstable), nixos-hardware, home-manager, disko, microvm
theme/palette.nix         colors, fonts, gaps, radius: used everywhere
hosts/legion/
  default.nix             user, agent VM list, home-manager wiring
  disko.nix               disk layout (WIPES nvme0 at install)
  hardware.nix            kernel modules, microcode
modules/nixos/
  base.nix                nix settings, boot, network, audio, docker (rootless), nix-ld
  gpu.nix                 hybrid graphics, dGPU auto-sleep, battery-saver boot entry
  desktop.nix             Hyprland, greeter, fonts, portals, Thunar, Firefox
  ollama.nix              Ollama (CUDA), not started at boot
  snapshots.nix           btrbk snapshots of /home
modules/agents/
  default.nix             host side: VMs, isolated network, polkit, `agent` CLI
  guest.nix               inside each VM: user, sshd, tmux, tools
  agent.sh                the `agent` command
home/
  default.nix             apps, kitty, git, GTK/cursor, hypridle, scripts
  fish.nix                fish, starship, abbreviations
  hypr/                   hyprland.lua, hyprlock.conf (@placeholders@ = palette)
  quickshell/             the desktop shell (QML), linked live from this repo
keys/admin.pub            your public SSH key (to log into the agent VMs)
```

## Agents

Three VMs are defined in `hosts/legion/default.nix`:

| VM | What | Workspace (host) | In the VM |
|---|---|---|---|
| `claude` | Claude Code alone | `/srv/agents/claude` | `/workspace` |
| `codex` | Codex alone | `/srv/agents/codex` | `/workspace` |
| `team` | both, same machine and same `/workspace`, so they can collaborate (e.g. Claude calling `codex exec`) | `/srv/agents/team` | `/workspace` |

Isolation, for every VM:
- **Its own kernel** (cloud-hypervisor). A process escaping its sandbox is still inside the VM.
- **Sees one host folder**, its workspace (plus the read-only `/nix/store`). It can't see your home, keys, browser or the other VMs.
- **Network:** internet is allowed (needed for the APIs). LAN, the other VMs and IPv6 are dropped, and on the host only Ollama (`10.77.0.1:11434`) is reachable.
- **No sudo and no root login** inside the VM. Your SSH key is the only way in.
- **Persistent `/home` disk**, so the Claude/Codex logins survive reboots. Delete `/var/lib/microvms/<name>/home.img` to reset an agent.

Files the agents write in `/workspace` belong to you on the host (same uid 1000). `/srv/agents` is mounted `nosuid,nodev`.

```sh
agent ls                 # state of everything
agent attach claude      # boots it if needed, opens its tmux session
agent login codex        # first-time sign-in instructions, then attach
agent stop team
agent ollama start       # local models; dGPU wakes, then sleeps after 5 min idle
agent gpu                # suspended = asleep
```

Or **SUPER+A** for the panel (start/stop/attach/files, Ollama, GPU state).

**Add an agent:** add an entry under `hub.agents.vms` with a new `index`, then `rebuild`.
**Use a local model from an agent:** `OLLAMA_HOST` is already set in every VM (`curl $OLLAMA_HOST/api/tags`).

## Keybinds

Your previous binds are kept (SUPER+Q kitty, C close, E files, V float, J split, L lock, M exit, 1-0 workspaces, S scratchpad). New or changed:

| Keys | Action |
|---|---|
| SUPER+R | app launcher (Quickshell, replaces wofi) |
| SUPER+A | agent panel |
| SUPER+\` | toggle the `agents` scratchpad; SUPER+SHIFT+\` sends a window there |
| SUPER+SHIFT+S | send a window to the scratchpad (it used to *also* be bound to hyprshutdown; that bind is now SUPER+M only) |
| SUPER+SHIFT+W | new random wallpaper (`~/Pictures/Wallpapers` or `~/Pictures/Camera`) |
| Print / SHIFT+Print | screenshot region / full, copied and saved to `~/Pictures/Screenshots` |

## Customizing

- **Colors, fonts, gaps, rounding:** `theme/palette.nix`, then `rebuild`. Hyprland, hyprlock, kitty and Quickshell all follow it.
- **Bar, launcher, panels:** `home/quickshell/*.qml`. These are **linked live**: save a file and the shell reloads instantly, no rebuild needed. (This needs the repo at `~/nixconf`.)
- **Hyprland:** `home/hypr/hyprland.lua`, then `rebuild`.
- **Apps:** `home.packages` in `home/default.nix`.

fish abbreviations: `rebuild`, `rebuild-test` (try it without making it the boot default), `update` (bump all inputs), `clean`.

Every rebuild is a boot entry. If something breaks, pick the previous generation in the boot menu.

## GPU modes

- **Default boot entry:** the dGPU powers off when idle and wakes up for CUDA (Ollama, `docker run --device nvidia.com/gpu=all ...`) or `nvidia-offload <app>` (games, Blender...).
- **"battery-saver" boot entry:** the dGPU is removed completely, like your old envycontrol integrated mode.
- **External monitor on HDMI:** on Legions HDMI is usually wired to the dGPU. Change `AQ_DRM_DEVICES` in `modules/nixos/desktop.nix` to `/dev/dri/igpu:/dev/dri/dgpu` if a monitor stays black.

## Install

> **Wipes the first NVMe** (`...25100E4A9U12`, the current Arch disk). Windows on the other NVMe (`...25100E4A6Z01`) is not touched.

**0. Back up from Arch** (to an external drive):
- `~/.ssh` (the agent VMs trust `keys/admin.pub`, so keep the matching private key)
- GPG keys, if any
- projects, Obsidian vaults, `~/Documents`, `~/Pictures`
- this repo (also pushed to GitHub)
- browser profile, if it doesn't sync
- `pacman -Qqe > pkglist.txt` for reference

**1. Boot the installer:** the NixOS **unstable** minimal ISO on a USB stick, picked with F12. Connect Wi-Fi:

```sh
sudo systemctl start wpa_supplicant
wpa_cli    # > add_network, set_network 0 ssid "...", set_network 0 psk "...", enable_network 0
# or: nmtui, on the graphical ISO
```

**2. Get the repo and CHECK THE DISK:**

```sh
nix-shell -p git
git clone https://github.com/victorboudet/nixconf && cd nixconf
lsblk -f                      # the target must be the disk WITHOUT ntfs partitions
ls -l /dev/disk/by-id/ | grep nvme
# if the IDs differ from hosts/legion/disko.nix, fix `device =` there first
```

**3. Partition, encrypt, format** (asks for the LUKS passphrase):

```sh
sudo nix --experimental-features "nix-command flakes" run github:nix-community/disko/latest -- \
  --mode destroy,format,mount ./hosts/legion/disko.nix
```

**4. Compare the hardware detection** (optional):

```sh
nixos-generate-config --no-filesystems --show-hardware-config --root /mnt
# copy any extra boot.initrd.availableKernelModules into hosts/legion/hardware.nix
```

**5. Install:**

```sh
sudo nixos-install --flake .#legion --no-root-passwd
sudo cp -r ~/nixconf /mnt/home/admin/nixconf && sudo chown -R 1000:100 /mnt/home/admin/nixconf
reboot
```

**6. First boot:**
- Log in as `admin` with password `changeme`, then run `passwd` right away.
- Restore `~/.ssh` (`chmod 700 ~/.ssh; chmod 600 ~/.ssh/id_ed25519`) and your data.
- Sign the agents in: `agent login claude`, `agent login codex`, `agent login team`.
- Commit `flake.lock` so every future install is identical.

### Windows in the systemd-boot menu (optional)

For now, use F12 at power-on to boot Windows. To get an entry in the systemd-boot menu instead:
1. Pick "EFI Shell" in systemd-boot.
2. Run `map -c` and find the handle (e.g. `HD1b`) whose `ls HD1b:\EFI` shows `Microsoft`.
3. Add this to `modules/nixos/base.nix`, then `rebuild`:

```nix
boot.loader.systemd-boot.windows."11" = { title = "Windows 11"; efiDeviceHandle = "HD1b"; };
```

## Notes

- **CUDA binary caches** are configured in `base.nix` (nix-community, cuda-maintainers). If a cache key changes, Nix falls back to building locally. Check the keys if `rebuild` starts compiling CUDA.
- **claude-code / codex** come from nixpkgs (auto-update disabled). To get newer versions: `update` + `rebuild`.
- **Prebuilt binaries** (npm/pip native modules, random tools) work through `nix-ld`. For Python+CUDA, prefer `docker run --device nvidia.com/gpu=all` (rootless docker is set up).
