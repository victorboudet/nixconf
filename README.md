# nixconf: legion, the agent hub

NixOS for a Lenovo Legion Pro 5 16IAX10H (Arrow Lake + RTX 5070 Ti Laptop).
The whole machine is this repo: system, dotfiles, theme, and the agent VMs.

| | |
|---|---|
| **Desktop** | Hyprland 0.57 (Lua config) on the Intel iGPU, 2560×1600 @ 240 Hz, scale 1.6 |
| **Shell UI** | Custom Quickshell: bar, app launcher, notifications, agent panel |
| **Look** | Minimal mono + Tokyo Night accents, one palette in `theme/palette.nix` |
| **Agents** | Claude Code / Codex in **microVMs** (own kernel, own disk, no LAN), on demand |
| **Local models** | Ollama + ComfyUI on the RTX 5070 Ti (CUDA), Open WebUI on your phone; GPU sleeps when idle |
| **Disk** | LUKS2 + btrfs (subvolumes), hourly snapshots of `/home` and `/srv/agents` |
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
  ollama.nix              Ollama (CUDA), + filtering gateway for the VMs
  snapshots.nix           btrbk snapshots of /home and /srv/agents
  remote/                 phone access over Tailscale: sshd, control page, Open WebUI, ComfyUI
modules/agents/
  default.nix             host side: VMs, isolated network, polkit, `agent` CLI
  guest.nix               inside each VM: user, sshd, tmux, tools
  agent.sh                the `agent` command
home/
  default.nix             apps, kitty, git, GTK/cursor, hypridle, scripts
  fish.nix                fish, starship, abbreviations
  hypr/                   hyprland.lua, hyprlock.conf (@placeholders@ = palette)
  quickshell/             the desktop shell (QML), installed from the store
keys/admin.pub            your public SSH key (to log into the agent VMs)
scripts/preflight.sh      evaluate / build everything without touching a disk (run before installing)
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
- **Sees one host folder**, its workspace (plus the `/nix/store`, exported read-only). It can't see your home, keys, browser or the other VMs. The store is readable, so never put secrets in anything Nix builds.
- **Network:** internet is allowed (needed for the APIs). LAN, the other VMs and IPv6 are dropped, a VM can only send from its own IP, and nothing from outside can open a connection to a VM. If your LAN or VPN uses *public* addresses, list them in `hub.agents.blockedNets`.
- **Host access:** only the Ollama gateway (`10.77.0.1:11434`): list models, chat, generate, embed. Pulling, deleting or creating models is refused; do that on the host (`ollama pull ...`, which talks to `127.0.0.1:11434`).
- **No sudo and no root login** inside the VM. Only the key in `keys/admin.pub` is accepted (keys an agent writes to its own `~/.ssh` are ignored). No agent or port forwarding.
- **Persistent disks:** `home.img` (`/home`: Claude/Codex logins, caches) and `var.img` (`/var`: SSH host key, logs).

`team` runs both CLIs as the same user with the same home and workspace: treat it as one trust domain.

Files the agents write in `/workspace` belong to you on the host (same uid, 1000). `/srv/agents` is mounted `nosuid,nodev`, but a project can still contain scripts, git hooks or editor tasks: **review agent changes before running them on the host**, and keep credentials out of `/srv/agents`.

`claude-code` is also installed on the host, for working on this repo. A host session has all of your files: keep untrusted projects and unattended runs in the VMs.

**Resetting an agent** (stop it first: `agent stop <name>`, and copy out anything you need):

| To... | Do |
|---|---|
| sign it out / fresh `/home` | revoke the session at the provider, then `sudo rm /var/lib/microvms/<name>/home.img` |
| replace the whole VM | also `sudo rm /var/lib/microvms/<name>/var.img` (new SSH host key, see below) |
| clean its workspace | empty `/srv/agents/<name>` yourself (snapshots keep the old files for a while) |

Never delete an image while the VM runs. After `var.img` is recreated the VM has a new SSH host key and `ssh` refuses to connect. The link is a tap that only this laptop can reach, so accepting the new key is reasonable, but only for that VM: `ssh-keygen -R 10.77.0.<index> -f ~/.ssh/known_hosts.agents`. Never clear the whole file: a key change you did *not* cause is worth investigating.

**Memory:** the three VMs together take 20 GiB of the 32. Run `team` alone when you can, and keep an eye on Ollama's CPU memory when several VMs are up.

```sh
agent ls                 # state of everything
agent attach claude      # boots it if needed, opens its tmux session
agent login codex        # first-time sign-in instructions, then attach
agent stop team
agent ollama start       # local models; dGPU wakes, then sleeps after 5 min idle
agent gpu                # suspended = asleep
```

Or **SUPER+A** for the panel (start/stop/attach/files, Ollama, GPU state).

**Add an agent:** add an entry under `hub.agents.vms` with a new `index` and a short name (up to 12 chars of `a-z0-9-`), then `rebuild`.
**Use a local model from an agent:** `OLLAMA_HOST` is already set in every VM (`curl $OLLAMA_HOST/api/tags`).

## Remote (phone)

`modules/nixos/remote` (`hub.remote` in `hosts/legion/default.nix`). It works **from anywhere** (4G, any Wi-Fi) over Tailscale: the phone and the laptop connect directly (WireGuard), or through Tailscale's relays when a network blocks that. No port is open to the internet or the LAN, no VPS is needed, and the agent VMs can't reach any of it.

Whenever the laptop is on, everything is up: Ollama and Open WebUI start at boot (idle, the dGPU stays asleep), and ComfyUI starts on the first image request, then stops after 15 idle minutes.

| From the phone | What |
|---|---|
| `https://legion.<tailnet>.ts.net` | **Open WebUI**: chat with the local models, generate and edit images, pull and delete models. "Add to Home Screen" makes it an app |
| `https://legion.<tailnet>.ts.net:8443` | **control page**: start/stop the VMs, Ollama, Open WebUI, **Stay awake**; the models on the GPU (unload them), ComfyUI (stop it to free VRAM) |
| `ssh admin@legion` | then `agent attach claude`; detach with `Ctrl-b d`, the agent keeps working |

`<tailnet>` is your tailnet's name: `tailscale status --json | jq -r .MagicDNSSuffix`.

**One-time setup:**
1. `rebuild`, then `sudo tailscale up` and open the URL it prints.
2. In the Tailscale admin console, under DNS: keep **MagicDNS** on and turn on **HTTPS Certificates**. `hub-tailscale-serve` waits for it, then publishes both pages (`journalctl -u hub-tailscale-serve`).
3. Install Tailscale on the phone, same account. Leave the VPN on (or "on demand").
4. **SSH key for the phone:** create one in the SSH app (Termius, Blink...), save its public key as `keys/phone.pub`, `git add keys/phone.pub`, `rebuild`. Only keys declared in this repo are accepted (no `~/.ssh/authorized_keys`, no passwords).
5. Open WebUI: open it and **create your account right away**. The first account becomes admin. Later sign-ups wait for your approval.

**Sleep:** a sleeping laptop can't be reached.
- On AC (`stayAwakeOnAC`) it never suspends when idle or when the lid closes: it just locks.
- On battery it suspends as usual. Use **SUPER+SHIFT+L** before leaving it (it locks, and stays awake until you unlock), or **Stay awake** on the page (on until you turn it off). Both block suspend, the lid switch and the suspend key. A critically low battery still shuts it down.

Anyone on your tailnet reaches the control page and Open WebUI's login screen. Keep the tailnet to your own devices, or restrict `legion` ports 22, 443 and 8443 with a Tailscale ACL.

### Images

Open WebUI talks to ComfyUI (CUDA, on demand). Image generation and editing stay **off** until a model and a workflow are set up:
1. Put the model files in `/var/lib/comfyui/models/<kind>/` (`diffusion_models`, `text_encoders`, `vae`...), as root.
2. Admin Settings > Images in Open WebUI: paste the ComfyUI workflow (API format) for generation and for editing, map its nodes, turn them on.

VRAM (12 GiB) is shared with the chat model. ComfyUI moves to RAM when it has to, Ollama doesn't: if an image fails with "out of memory", unload the chat model from the control page.

## Keybinds

Your previous binds are kept (SUPER+Q kitty, C close, E files, V float, J split, L lock, M exit, 1-0 workspaces, S scratchpad). New or changed:

| Keys | Action |
|---|---|
| SUPER+R | app launcher (Quickshell, replaces wofi) |
| SUPER+A | agent panel |
| SUPER+\` | toggle the `agents` scratchpad; SUPER+SHIFT+\` sends a window there |
| SUPER+SHIFT+L | lock, but stay awake until you unlock (to use it from the phone, see Remote) |
| SUPER+SHIFT+S | send a window to the scratchpad (it used to *also* be bound to hyprshutdown; that bind is now SUPER+M only) |
| SUPER+SHIFT+W | new random wallpaper from `~/Pictures/Wallpapers` |
| Print / SHIFT+Print | screenshot region / full, copied and saved to `~/Pictures/Screenshots` |

## Customizing

- **Colors, fonts, gaps, rounding:** `theme/palette.nix`, then `rebuild`. Hyprland, hyprlock, kitty and Quickshell all follow it.
- **Bar, launcher, panels:** `home/quickshell/*.qml`, then `rebuild` (the shell is a user service and restarts itself). To iterate live without rebuilding: `systemctl --user stop quickshell; qs -p ~/nixconf/home/quickshell`, then `rebuild` when happy.
- **Webcam shot at login** (your old `picture.sh`): off. Set `selfieAtLogin = true` in `home/default.nix`, or run `hub-selfie`. Shots go to `~/Pictures/Camera` (private, deleted after 30 days) and are never used as wallpapers.
- **Hyprland:** `home/hypr/hyprland.lua`, then `rebuild`.
- **Apps:** `home.packages` in `home/default.nix`.

fish abbreviations: `rebuild`, `rebuild-test`, `preflight`, `update <input>` (one input), `update-all`, `clean`, `updates`, `update-log`, `update-now`.

Automatic maintenance: GC weekly (14 days), `auto-optimise-store`, 15 boot entries max, monthly btrfs scrub, fstrim, hourly btrbk snapshots. Once a week (on AC power), `home/maintenance.nix` runs `update-all` and builds the new system **without applying it**. A notification tells you when it is ready: `updates` shows what changed, then `preflight` → `rebuild-test` → `rebuild` (instant, already built), then commit `flake.lock`. If the build fails, `flake.lock` is put back as it was.

Safer update loop: `update nixpkgs` → `preflight` → `rebuild-test` (live now, but **not** the boot default: a reboot brings back the previous system) → check the desktop and an agent → `rebuild`. Keep one known-good generation around until both boot entries work.

Every `rebuild` is a boot entry: if something breaks, pick the previous generation in the boot menu. That restores the system and the Quickshell config, but not data: VM disks, workspaces and `/home` stay as they are.

## GPU modes

- **Default boot entry:** the dGPU powers off when idle and wakes up for CUDA (Ollama, `docker run --device nvidia.com/gpu=all ...`) or `nvidia-offload <app>` (games, Blender...).
- **"battery-saver" boot entry:** the dGPU is removed completely, like your old envycontrol integrated mode. Ollama then runs on the CPU (slow, but it works).
- `agent gpu` shows the PCI power state (`suspended` = asleep, `active` = awake, `resuming`/`suspending` in between). That is the runtime PM state, not a power measurement.
- **External monitor on HDMI:** on Legions HDMI is usually wired to the dGPU. Change `AQ_DRM_DEVICES` in `modules/nixos/desktop.nix` to `/dev/dri/igpu:/dev/dri/dgpu` if a monitor stays black.

## Install

> **Wipes one NVMe** (`...25100E4A9U12`, the current Arch disk). Windows on the other NVMe (`...25100E4A6Z01`) is not touched. Do not wipe anything until step 2 passes: if the build or the restore test fails, keep Arch.

**0. Back up from Arch** (to an external drive), then **check that you can restore from it** (open a few files from the backup on another machine):
- `~/.ssh`, especially the private key matching `keys/admin.pub` (the agent VMs accept nothing else)
- GPG keys, if any
- projects, Obsidian vaults, `~/Documents`, `~/Pictures`
- this repo: pushed to GitHub **and** as an offline bundle: `git bundle create /backup/nixconf.bundle --all`
- browser profile, if it doesn't sync
- `pacman -Qqe > pkglist.txt` for reference

Also have a Windows recovery USB and know how to pick Windows from F12: installing writes a UEFI boot entry.

**1. Build first, on Arch** (Nix installed, no sudo needed). From the commit you will install:

```sh
bash scripts/preflight.sh            # flake check + evaluate host, battery-saver, disko, VMs
bash scripts/preflight.sh --build    # build all of it (large: CUDA). Nothing is activated or run.
```

Fix any error before going further. Note the commit (`git rev-parse HEAD`): plan, build and install from that same one. The installer downloads the build again from the caches, so it must have network access.

**2. Boot the installer:** the NixOS **unstable** minimal ISO on a USB stick, picked with F12. Connect Wi-Fi:

```sh
sudo systemctl start wpa_supplicant
wpa_cli    # > add_network, set_network 0 ssid "...", set_network 0 psk "...", enable_network 0
# or: nmtui, on the graphical ISO
```

Get the repo (the clone must work *before* the wipe: if it is private, use the bundle from step 0, or an authenticated clone; never put a token in the URL):

```sh
nix-shell -p git
git clone https://github.com/victorboudet/nixconf && cd nixconf    # or: git clone /media/backup/nixconf.bundle nixconf
git checkout <the commit from step 1>
```

**CHECK THE DISK**, read-only. Check model, **serial**, partitions and contents: device names (`nvme0`/`nvme1`) can swap between boots.

```sh
lsblk -o NAME,PATH,SIZE,MODEL,SERIAL,FSTYPE,LABEL,MOUNTPOINTS
ls -l /dev/disk/by-id/ | grep nvme
nix --extra-experimental-features 'nix-command flakes' eval --raw \
  --no-update-lock-file .#nixosConfigurations.legion.config.disko.devices.disk.main.device
# the last line must be the by-id path of the Arch disk (serial ...9U12), NOT the one with Windows
```

Check the hardware before the wipe too (VMD/NVMe/USB keyboard modules needed to type the LUKS passphrase):

```sh
nixos-generate-config --no-filesystems --show-hardware-config | grep -A3 availableKernelModules
# anything missing from hosts/legion/hardware.nix? add it, commit, start again from step 1
```

**3. Partition, encrypt, format** (asks for the LUKS passphrase). This uses the disko version pinned in `flake.lock`, not whatever is newest:

```sh
nix --extra-experimental-features 'nix-command flakes' build --no-update-lock-file \
  .#nixosConfigurations.legion.config.system.build.destroyFormatMount   # building is harmless
sudo ./result/bin/disko-destroy-format-mount                            # THIS erases the disk checked above
```

**4. Install, and set your password before rebooting** (there is no password in this repo):

```sh
sudo nixos-install --flake .#legion --no-root-passwd
sudo nixos-enter --root /mnt -c '/nix/var/nix/profiles/system/sw/bin/passwd admin'   # check it says "updated successfully"
sudo cp -r ~/nixconf /mnt/home/admin/nixconf && sudo chown -R 1000:100 /mnt/home/admin/nixconf
reboot
```

If `passwd` failed, do not reboot: run it again (you would have no way to log in).

**5. First boot:**
- Log in as `admin` with the password from step 4.
- Restore `~/.ssh` (`chmod 700 ~/.ssh; chmod 600 ~/.ssh/id_ed25519`) and your data.
- Sign the agents in: `agent login claude`, `agent login codex`, `agent login team`.
- Run the checks below.

### After installing: check it

| Area | Check |
|---|---|
| Boot | both boot entries (default, battery-saver) unlock LUKS and start; Windows still boots from F12; `findmnt /home /srv/agents /var/lib/microvms`; `df -h /boot` (1 GiB ESP, 15 generations) |
| Snapshots | `systemctl list-timers btrbk-local.timer`, `ls /.snapshots`, restore one file from `home.*` and one from `agents.*` |
| Agents | all stopped after boot; start one, then two; `agent attach`, `infocmp xterm-kitty` inside; a file created in `/workspace` is yours on the host and survives a VM restart |
| Network | `sudo nft list ruleset`, `ip route`, `ss -lnt`. From a VM: HTTPS works, `curl $OLLAMA_HOST/api/tags` works, `curl -X DELETE $OLLAMA_HOST/api/delete` gets 403, the other VM, your router and `10.77.0.1:22` do not answer |
| SSH keys | inside a VM: `sshd -T \| grep -i authorizedkeysfile` lists only `/etc/ssh/authorized_keys.d/%u` |
| Desktop | `hyprctl configerrors`, `systemctl --user --failed`, `systemctl --user status hypridle quickshell`; lock (SUPER+L), idle lock, lid close and resume, log out and in again |
| GPU | `lspci -nnk`, `ls -l /dev/dri/{igpu,dgpu}`, `agent gpu` before/during/after a CUDA job, `docker run --device nvidia.com/gpu=all ...` (rootless), HDMI monitor, 240 Hz |

### Backups

Snapshots (hourly, `/.snapshots`) are on the same disk: they help with mistakes, not with a dead or stolen laptop. Back up `/home/admin` and `/srv/agents` to another device (restic or borg to an external drive or a server), and test a restore. `/var/lib/microvms/*.img` holds agent logins: easier to sign in again than to back up.

### Windows in the systemd-boot menu (optional)

For now, use F12 at power-on to boot Windows. To get an entry in the systemd-boot menu instead:
1. Pick "EFI Shell" in systemd-boot.
2. Run `map -c` and find the handle (e.g. `HD1b`) whose `ls HD1b:\EFI` shows `Microsoft`.
3. Add this to `modules/nixos/base.nix`, then `rebuild`:

```nix
boot.loader.systemd-boot.windows."11" = { title = "Windows 11"; efiDeviceHandle = "HD1b"; };
```

## Notes

- **CUDA binary caches** are configured in `base.nix` (nix-community, cuda-maintainers). If a cache key changes, Nix falls back to building locally. Check the keys if `rebuild` starts compiling CUDA. These settings apply to the installed system; the installer uses its own (the build from step 1 tells you whether everything is cached).
- **Nix trust:** `@wheel` is not a Nix trusted user (that would be root-equivalent for your desktop account). Use `sudo` for anything that needs it.
- **`flake.lock` is committed**: every install and rebuild uses the same inputs until you `update`.
- **claude-code / codex** come from nixpkgs (auto-update disabled). To get newer versions: `update` + `rebuild`.
- **Prebuilt binaries** (npm/pip native modules, random tools) work through `nix-ld`. For Python+CUDA, prefer `docker run --device nvidia.com/gpu=all` (rootless docker is set up).
