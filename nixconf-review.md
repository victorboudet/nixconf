# NixOS review for the Legion agent hub

[victorboudet/nixconf · 8122e1c1d8d3](https://github.com/victorboudet/nixconf/commit/8122e1c1d8d3f8cded03797622756a04456b245d) · master · 19 December 2026 · Read-only review of 31 tracked files and 2,890 lines

## Decision

**Keep the architecture. Hold the disk wipe until a pinned build and a restore test succeed.** The most consequential issue is on the laptop itself. The everyday desktop account has root-equivalent Nix privileges and can run a coding agent directly. The guest VMs do not protect work done with that host account.

I assessed the installation as a replacement for the existing Linux disk alongside Windows. I treated the three guests as places where tools may run untrusted project code, and used the isolation promises in [README.md L53–60](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/README.md#L53-L60) as the intended policy. The team guest deliberately shares one account between two tools. No repository changes, deployments, disk operations, logins or machine probes were performed on your equipment.

| Priority | What I would do | Reason |
|---|---|---|
| Before installing | Build the host and pinned Disko program, verify the disk by serial and test recovery | The documented procedure destroys data before it tests the full system |
| Before first login | Remove the fixed initial password and broad Nix trust | The administrator is also the everyday desktop user |
| Before giving agents credentials | Restrict guest SSH, forwarding, host API access and shared storage | Several promises in the README depend on defaults that do not enforce them |
| Before relying on the desktop | Verify the lock, GPU modes and agent status panel | I reproduced status, notification and CPU reporting errors |
| Next iteration | Add automated checks and a reproducible desktop fallback | A successful Nix rollback leaves live QML files and guest disks unchanged |

**Evidence labels** — “Reproduced” means a test ran in this review environment. “Confirmed” means the source or a pinned dependency establishes the behavior. “Conditional” identifies an effect that depends on a device, live configuration or network. Priorities reflect the damage a failure could do on this specific laptop.

## 1. Installation and recovery

### 1.1 Preflight comes too late · High · Confirmed

[README.md L126–162](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/README.md#L126-L162) uses the moving `github:nix-community/disko/latest` reference, then first requests the complete Legion system during installation. The flake already locks Disko at [flake.lock L3–21](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/flake.lock#L3-L21). The separate CLI might coincide with that revision today. An install from the same commit later can use different partitioning logic. There are no workflow files, recorded Actions runs or commit statuses for this revision.

The target in [hosts/legion/disko.nix L17–43](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/hosts/legion/disko.nix#L17-L43) is a persistent NVMe by-id path, a good choice. The actual partition plan targets that one disk. I cannot verify its physical identity or the Windows disk from GitHub. The EFI boot configuration can also change the machine’s UEFI variables. Keep a working firmware boot selection and recovery media for Windows.

**Safer sequence**

1. On a suitable x86-64 Linux builder, run the companion preflight and then its optional `--build` mode. The full build can need substantial space, especially with CUDA. Use the same reviewed commit and preserve the resulting closure or a trusted cache for installation. An earlier build on a different machine cannot guarantee the installer will be able to fetch it.
2. Replace the moving Disko invocation in the instructions. Use the reviewed flake's `config.system.build.destroyFormatMount` output to obtain the exact installer program. Building that derivation is safe for the target disks. Executing its program erases the selected drive. The [locked module](https://github.com/nix-community/disko/blob/a4a30114d91417e1cb2e211418eb8a952cbfd760/module.nix#L277-L311) exposes the build outputs and [the implementation](https://github.com/nix-community/disko/blob/a4a30114d91417e1cb2e211418eb8a952cbfd760/lib/default.nix#L832-L839) separates generating the executable from running it.
3. Check that the installer can access the private repository before losing the Arch environment. An authenticated clone or an offline Git bundle works. Keep credentials out of the remote URL and the copied checkout. Preserve the matching SSH private key separately and verify a recovery copy is usable.
4. Compare the output of the following read-only commands in the installer with the intended drive. Verify model, serial, partition map and filesystem contents independently. Device enumeration and the absence of an NTFS label are insufficient identifiers.

```bash
lsblk -o NAME,PATH,SIZE,MODEL,SERIAL,FSTYPE,LABEL,MOUNTPOINTS
ls -l /dev/disk/by-id/ | grep nvme
nix --extra-experimental-features 'nix-command flakes' eval --raw \
  --no-update-lock-file .#nixosConfigurations.legion.config.disko.devices.disk.main.device
```

5. Verify the installer’s substituters and trusted keys before fetching the system. The [installer](https://github.com/NixOS/nixpkgs/blob/23bf3288d87fd6d46b0f2ef6e7050b770839f5d6/pkgs/by-name/ni/nixos-install/nixos-install.sh#L247-L293) builds with its own Nix environment. The settings in [modules/nixos/base.nix L6–28](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/modules/nixos/base.nix#L6-L28) apply to the installed system. The two third-party public keys match the [Nix Community](https://nix-community.org/cache/) and [CUDA Maintainers](https://app.cachix.org/cache/cuda-maintainers) publications inspected for this review. A matching key says nothing about availability of any particular build.
6. Move hardware discovery ahead of the wipe and repeat it for the mounted target if needed. Confirm storage controller, VMD, NVMe, USB keyboard and LUKS input support against [hosts/legion/hardware.nix L11–19](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/hosts/legion/hardware.nix#L11-L19). If the build or the restore rehearsal fails, retain the current installation.

### 1.2 Snapshots miss the agent work · High · Confirmed

[hosts/legion/disko.nix L43–51](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/hosts/legion/disko.nix#L43-L51) and [modules/nixos/snapshots.nix L4–14](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/modules/nixos/snapshots.nix#L4-L14) define the following coverage.

| Data | Current protection | Recommended recovery test |
|---|---|---|
| `/home/admin`, including the live checkout and personal files | Hourly Btrbk policy on the same encrypted disk | Restore a sample file from a snapshot and from independent encrypted storage |
| `/srv/agents/{claude,codex,team}` | Separate subvolume outside the home policy | Add a workspace snapshot policy and off-device backup. Restore an uncommitted file |
| `/var/lib/microvms/<vm>/home.img` | Persistent per-VM image outside the home policy | Decide whether to reauthenticate or back up this sensitive state with guests stopped |
| `/var/lib/microvms/<vm>/var.img` | Separate persistent image with SSH identity and logs | Document key verification during restore or regeneration |
| Nix store, system and boot files | Rebuildable to the extent that pinned inputs and dependencies remain available | Boot the prior working generation and test access to the recovery media |

[Btrfs snapshots](https://btrfs.readthedocs.io/en/latest/Subvolumes.html) share the disk’s failure domain. No off-device backup job is defined here. A separate backup you already operate may cover some of this. Check `btrbk-home.timer`, its journal and the contents of `/.snapshots` after installation. Enable periodic Btrfs scrub and track both free space and metadata usage. A scrub can detect corruption on a single disk, while successful repair requires a good copy.

The [documented reset](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/README.md#L58) only replaces the guest home. It leaves `var.img`, workspace files and any active provider sessions elsewhere. Distinguish a home reset, full guest replacement, workspace cleanup and revocation of provider credentials. Stop the VM and preserve needed work before replacing state. Never remove an active disk image.

### 1.3 First login and host privilege · High · Confirmed

* [hosts/legion/default.nix L26–34](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/hosts/legion/default.nix#L26-L34) sets a known initial password for a wheel user. [NixOS](https://github.com/NixOS/nixpkgs/blob/23bf3288d87fd6d46b0f2ef6e7050b770839f5d6/nixos/modules/config/users-groups.nix#L413-L426) documents its visibility in the store and how it applies at account creation. With mutable users, a changed password persists across ordinary rebuilds. Removing the line alone does not rotate a password already in use.
* Remove the literal from the module and first-boot instructions. For an interactive fresh installation with mutable users, set the account password privately **after installation and before reboot**, while the target remains mounted, using `sudo nixos-enter --root /mnt -c '/nix/var/nix/profiles/system/sw/bin/passwd admin'`. Verify success and keep an installer recovery path. For unattended installs, arrange for a password hash file outside the store to exist at activation.
* [modules/nixos/base.nix L7–21](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/modules/nixos/base.nix#L7-L21) adds `@wheel` to Nix’s trusted users. The [Nix manual](https://nix.dev/manual/nix/2.35/command-ref/conf-file.html#conf-trusted-users) describes this as root-equivalent. Password-required sudo cannot contain a process that already has this separate authority. Remove the `trusted-users` assignment and rely on the [default root entry](https://github.com/NixOS/nixpkgs/blob/23bf3288d87fd6d46b0f2ef6e7050b770839f5d6/nixos/modules/config/nix.nix#L448-L451) unless a specific trusted operation requires it. Ordinary builds and use of configured caches do not require trusting the entire wheel group.
* The host also installs Claude Code in [home/default.nix L59–68](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/home/default.nix#L59-L68). Host sessions inherit the desktop user's file access. Keep untrusted projects and automated execution in guests. On the host, review the need for the `input` group and use the smallest group set that passes your device tests.

The [SSH asset](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/keys/admin.pub#L1) parsed as an Ed25519 public key. I found no private key or obvious token in the tracked snapshot with the checks described below. Host SSH is not enabled by these files. The comment at the top of [hosts/legion/default.nix L1–5](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/hosts/legion/default.nix#L1-L5) should distinguish authorizing a key from starting sshd.

## 2. Agent isolation and resource use

The VM registry is a good foundation. [hosts/legion/default.nix L41–65](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/hosts/legion/default.nix#L41-L65) defines each workload once. [modules/agents/default.nix L17–48](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/modules/agents/default.nix#L17-L48) derives the addressing and panel data, checks for duplicate indices and starts the guests on demand. The routed /32 layout follows the [locked upstream example](https://github.com/microvm-nix/microvm.nix/blob/030f2256cafaefee7b3545829b563a4ac86244dc/doc/src/routed-network.md#L18-L89). Each guest uses its own kernel and state. Treat both tools inside `team` as one trust domain. They use the same Unix account, home, workspace and accessible login state.

| Guest | IPv4 address | vCPUs | Memory | Persistent image capacities |
|---|---|---:|---:|---:|
| claude | 10.77.0.10 | 4 | 6 GiB | 30 + 4 GiB |
| codex | 10.77.0.11 | 4 | 6 GiB | 30 + 4 GiB |
| team | 10.77.0.12 | 6 | 8 GiB | 30 + 4 GiB |
| All running | | 14 | 20 GiB | 102 GiB |

These are configured guest values. [Images are created sparsely](https://github.com/microvm-nix/microvm.nix/blob/030f2256cafaefee7b3545829b563a4ac86244dc/lib/volumes.nix#L59-L66), so 102 GiB is their combined logical capacity. Host workspaces and model files have separate growth paths outside that limit. On a 32 GiB machine, all three guests together leave roughly 12 GiB before host overhead, desktop applications, filesystem cache and Ollama CPU memory. Keep the on-demand default, prefer `team` alone for collaboration, and size guests from actual peak demand. With a 12 GiB GPU, check CPU offload and context memory under a realistic workload. Zram does not reserve extra physical RAM. Limit workspace growth and concurrent model requests first.

### 2.1 Enforce SSH key ownership · High · Confirmed

[modules/agents/guest.nix L67–85](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/modules/agents/guest.nix#L67-L85) disables SSH password, interactive and root login, and installs the declared public key. The pinned [SSHD module](https://github.com/NixOS/nixpkgs/blob/23bf3288d87fd6d46b0f2ef6e7050b770839f5d6/nixos/modules/services/networking/ssh/sshd.nix#L448-L455) also enables user-maintained keys by default. Its [generated key file list](https://github.com/NixOS/nixpkgs/blob/23bf3288d87fd6d46b0f2ef6e7050b770839f5d6/nixos/modules/services/networking/ssh/sshd.nix#L889-L891) accepts keys from the writable home as well as the NixOS-managed location. Code running as `agent` can therefore change which keys sshd accepts for that account. A connection still needs a network path to the VM.

Add this option to the existing guest SSH block and consider limiting logins to the intended account.

```nix
services.openssh.authorizedKeysInHomedir = false;
services.openssh.settings.AllowUsers = [ "agent" ];
```

Verify the effective key sources with `sshd -T` from a trusted guest administrative context in testing. Existing declared access should work and a separate test key placed only in a disposable guest’s home should be refused. Review any existing home-managed keys before changing access. Keep SSH agent forwarding off for these aliases.

[modules/agents/default.nix L136–143](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/modules/agents/default.nix#L136-L143) uses `accept-new`. This retains protection against subsequent key changes but trusts first contact. The host key persists under `/var`. After recreating that disk, verify the new fingerprint through a trusted channel before updating the single matching known-hosts entry. Do not clear the whole file.

### 2.2 Enforce the network policy in both directions · High · Confirmed rules, conditional reachability

[modules/agents/default.nix L99–134](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/modules/agents/default.nix#L99-L134) turns on NAT, routes each guest, adds a host input allowance and defines a forward chain whose default is accept. These controls have different jobs. The [nftables packet path](https://wiki.nftables.org/wiki-nftables/index.php/Configuring_chains) and the pinned [NixOS forward default](https://github.com/NixOS/nixpkgs/blob/23bf3288d87fd6d46b0f2ef6e7050b770839f5d6/nixos/modules/services/networking/firewall.nix#L235-L243) explain the distinction.

| Flow | What the reviewed rules do | What to change or prove |
|---|---|---|
| Guest to another active guest | Traffic going from one `vm-*` interface to another is dropped | Keep this explicit denial and test more than one VM |
| Guest to common private destinations | Drops the listed private, shared, link-local and multicast IPv4 ranges | Include actual on-link public prefixes, VPN and other local routes in the policy. A list of private ranges cannot identify every LAN |
| Guest to public IPv4 | NAT applies by source subnet, with no external interface selected | Check source IP against the assigned tap and restrict egress to intended uplinks. Handle Wi-Fi, Ethernet and VPN changes deliberately |
| Guest to host | TCP 11434 is allowed on matching taps. Existing global input allowances still apply, including control traffic | Place a VM-specific input guard ahead of general allows. Preserve replies to host SSH and necessary control traffic. Scope the API to the intended destination and address family |
| IPv6 | The forward hook drops guest IPv6. Host-local traffic traverses input | If the intent is IPv4 only, disable unwanted link-local IPv6 on both sides or filter it explicitly while preserving any required control traffic |
| External network to guest | No explicit drop for new connections leaving toward a VM. [NAT enables IPv4 forwarding](https://github.com/NixOS/nixpkgs/blob/23bf3288d87fd6d46b0f2ef6e7050b770839f5d6/nixos/modules/services/networking/nat.nix#L197-L201). Guest sshd [opens its port by default](https://github.com/NixOS/nixpkgs/blob/23bf3288d87fd6d46b0f2ef6e7050b770839f5d6/nixos/modules/services/networking/ssh/sshd.nix#L312-L317) | A separate machine would need a route and viable return path. I found no public port-forward. Reject unsolicited forwarded connections to the guest taps and test from a controlled routed peer |

**Recommended implementation.** Enable `networking.firewall.filterForward = true;` as a starting point. Keep the early guest isolation drops, reject new forwarded traffic **toward** guests, and constrain each tap’s source before broad accepts. Review the [NAT module’s generated accepts](https://github.com/NixOS/nixpkgs/blob/23bf3288d87fd6d46b0f2ef6e7050b770839f5d6/nixos/modules/services/networking/nat-nftables.nix#L163-L173) when doing this. It can allow the whole internal source range when filtering is enabled. Account for all other forwarding use on the laptop. For host input, preserve established and related packets so replies to host-initiated SSH work. A final `drop` appended to `extraInputRules` cannot revoke an earlier [global input accept](https://github.com/NixOS/nixpkgs/blob/23bf3288d87fd6d46b0f2ef6e7050b770839f5d6/nixos/modules/services/networking/firewall-nftables.nix#L113-L180). Validate the final composed ruleset in a disposable environment. No live connectivity or external exposure was established by this review.

### 2.3 Limit the host API to what guests need · High if guests run untrusted code · Confirmed

[modules/nixos/ollama.nix L9–19](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/modules/nixos/ollama.nix#L9-L19) binds the server on all IPv4 interfaces. The NixOS module [defaults to a closed firewall](https://github.com/NixOS/nixpkgs/blob/23bf3288d87fd6d46b0f2ef6e7050b770839f5d6/nixos/modules/services/misc/ollama.nix#L192-L202) and the explicit TCP allowance is tied to the VM interfaces. I found no blanket Wi-Fi opening. The problem is the authority granted to an allowed client. Ollama’s [local API](https://docs.ollama.com/api/authentication) and the [pinned server routes](https://github.com/ollama/ollama/blob/v0.40.22/server/routes.go#L2426-L2473) expose model management on the same listener as inference. A guest can request downloads or remove shared models, affecting other sessions and disk space.

Bind the full service to loopback. Put a small gateway on a stable guest-facing address and allow only the methods and paths the clients actually use. Start with model discovery, chat and generation, then add specific compatibility or embeddings routes when required. Apply concurrency, request-size, timeout and model limits. Deny management by default. If needed, put the gateway address on a stable host interface so it can start before the first VM. Keep guest `OLLAMA_HOST` consistent with the new endpoint. Verify management rejection with a mock backend so no real models change. If local inference must remain local, consider `OLLAMA_NO_CLOUD=1` separately. The agents themselves still have internet access.

### 2.4 Make the store export explicitly read-only · Medium · Confirmed omission

[modules/agents/guest.nix L20–35](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/modules/agents/guest.nix#L20-L35) sets `tag = "ro-store"` and mounts the underlying share at `/nix/.ro-store`. The pinned [share option](https://github.com/microvm-nix/microvm.nix/blob/030f2256cafaefee7b3545829b563a4ac86244dc/nixos-modules/microvm/options.nix#L435-L439) defaults to false. [VirtioFS startup](https://github.com/microvm-nix/microvm.nix/blob/030f2256cafaefee7b3545829b563a4ac86244dc/nixos-modules/microvm/virtiofsd/default.nix#L48-L66) adds `--readonly` only when explicitly enabled. The [guest’s second bind](https://github.com/microvm-nix/microvm.nix/blob/030f2256cafaefee7b3545829b563a4ac86244dc/nixos-modules/microvm/mounts.nix#L53-L66) is read-only and the [host Nix store](https://github.com/NixOS/nixpkgs/blob/23bf3288d87fd6d46b0f2ef6e7050b770839f5d6/nixos/modules/system/boot/stage-2.nix#L63-L78) also defaults to a read-only mount. These are meaningful protections. I have **no evidence that the agent can write the host store**.

Set `readOnly = true;` on the store share only. Inspect the daemon arguments and both guest mount points. The writable workspace must remain usable. For stronger confidentiality, consider a guest-specific store disk containing the guest closure. A read-only share still exposes readable host store contents, including configuration sources. Keep secrets out of store-bound inputs.

### 2.5 Workspace ownership and trust · Medium · Confirmed assumptions

* [modules/agents/guest.nix L78–82](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/modules/agents/guest.nix#L78-L82) fixes the guest UID at 1000, and [README.md L150–160](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/README.md#L150-L160) assumes 1000 for the checkout copy. Host `admin` has no explicit UID. [NixOS assigns a free UID](https://github.com/NixOS/nixpkgs/blob/23bf3288d87fd6d46b0f2ef6e7050b770839f5d6/nixos/modules/config/users-groups.nix#L169-L175) when unset. A clean single-user install will often work. Pin `users.users.admin.uid = 1000;` on a new install and derive guest/installation ownership from the same value. On an existing machine check `id admin` and ownership first. Do not renumber an existing account casually.
* [modules/agents/default.nix L90–97](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/modules/agents/default.nix#L90-L97) declares workspace directories with mode 0755. [Upstream](https://github.com/microvm-nix/microvm.nix/blob/030f2256cafaefee7b3545829b563a4ac86244dc/nixos-modules/host/default.nix#L37-L90) also generates creation entries. I recreated the two sets of rules with numeric IDs under a temporary root. A systemd 257 dry run reported three duplicate paths and ignored the later entries. The earlier [00-nixos.conf](https://github.com/NixOS/nixpkgs/blob/23bf3288d87fd6d46b0f2ef6e7050b770839f5d6/nixos/modules/system/boot/systemd/tmpfiles.nix#L335-L349) entries win under [tmpfiles ordering](https://www.freedesktop.org/software/systemd/man/latest/tmpfiles.d.html). This warning alone does not establish a guest boot failure. Define one owner per directory, for example by overriding each matching `10-microvm` settings entry and removing the redundant per-VM `d` line. Test 0700 or a dedicated group against real VirtioFS access.
* Workspace files intentionally carry host-user ownership. `nosuid,nodev` helps with device and set-ID behavior. A project can still contain executable scripts, Git hooks, editor tasks or environment loaders. Review agent changes before running them under `admin`. Keep credentials and trusted builds outside guest-writable paths.

### 2.6 Narrow service control and validate new names · Medium · Confirmed

[modules/agents/default.nix L145–157](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/modules/agents/default.nix#L145-L157) authorizes the administrator for any unit beginning with `microvm@` and does not check the operation. [systemd’s manage-units permission](https://man7.org/linux/man-pages/man5/org.freedesktop.systemd1.5.html) covers more than the panel needs. Generate the list of exact `microvm@<name>.service` units from `cfg.vms` plus `ollama.service`. Restrict verbs to start, stop and restart, and verify those operations on the target system. Require a local active session only if remote management is unnecessary.

Retain the unique-index assertion. Add an assertion for at least one key when guests exist, and constrain VM names to a simple hostname-safe subset. A `vm-` prefix leaves 12 bytes within the [15-byte interface limit](https://github.com/microvm-nix/microvm.nix/blob/030f2256cafaefee7b3545829b563a4ac86244dc/nixos-modules/microvm/asserts.nix#L69-L75). The current names pass. Consider setting `microvm.host.enable = cfg.enable;` outside the conditional block if this module is the only user of the host integration. Importing the upstream module alone [enables the host by default](https://github.com/microvm-nix/microvm.nix/blob/030f2256cafaefee7b3545829b563a4ac86244dc/nixos-modules/host/options.nix#L4-L15).

## 3. CLI, desktop and hardware

### 3.1 Accurate status when something goes wrong · Medium · Reproduced

I ran [modules/agents/agent.sh L26–75](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/modules/agents/agent.sh#L26-L75) with Bash strict mode, a registry fixture, real `jq` and simulated services. [home/quickshell/Hub.qml L34–56](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/home/quickshell/Hub.qml#L34-L56) consumes the output and [home/quickshell/AgentPanel.qml L86–137](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/home/quickshell/AgentPanel.qml#L86-L137) uses it to choose actions.

| Reproduced input | Current result | Correction |
|---|---|---|
| Registry absent | Exit 0, empty VM list | Report a missing file and exit nonzero for registry-dependent commands |
| Malformed JSON | `jq` emits an error, CLI still exits 0 with an empty list | Validate in the parent shell. A failed process substitution does not make `mapfile` fail |
| systemd bus unavailable | Exit 0, blank service states | Preserve valid inactive and failed states even when `is-active` exits nonzero. Surface transport errors separately |
| Unreachable SSH port | 90 connection attempts and 90 sleeps | Use one deadline. A one-second probe plus a one-second sleep can approach three minutes, in addition to unit startup |
| Cancelled screenshot | The script passed an empty geometry to the simulated capture tool | Store the selection first and return cleanly on cancellation |

Validate the registry before reading names. Distinguish a valid empty object from unreadable or malformed data. One possible Bash pattern inside the existing command is below.

```bash
[[ -r "$REG" ]] || die "cannot read VM registry"
names=$(jq -er '
  if type == "object" then keys | join("\n")
  else error("invalid VM registry") end
' "$REG") || die "invalid VM registry"
NAMES=()
if [[ -n $names ]]; then mapfile -t NAMES <<<"$names"; fi
```

Keep help, GPU status and Ollama controls usable when the registry fails. Validate entry fields too. Capture command exit status and stderr in Quickshell, display a stale or unknown state, and avoid offering a start action based on a failed read. The panel currently launches actions detached and ignores parse failures. Replace repeated refresh processes with a single batched service query or systemd D-Bus updates. A normal three-guest poll invokes four `systemctl` and five `jq` commands every five seconds when closed, every 1.5 seconds when open.

For [home/default.nix L37–46](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/home/default.nix#L37-L46), use `geometry=$(slurp) || exit 0`, guard empty results and then pass `"$geometry"` to `grim`. Use unique filenames for rapid captures. This prevents a command being issued after cancellation. I did not observe a real screenshot being taken.

### 3.2 Webcam capture and desktop rollback · High privacy impact if unintended · Confirmed

[home/hypr/hyprland.lua L40–45](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/home/hypr/hyprland.lua#L40-L45) attempts a photo every time Hyprland starts, including session restarts. [home/default.nix L6–35](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/home/default.nix#L6-L35) uses a fixed camera path, silently skips an absent device, saves a local JPEG if capture succeeds and includes camera photos in the random wallpaper pool. This can put a personal image on a screen during sharing or a presentation. Saved images can persist in home snapshots. I found no upload routine in these scripts.

Make capture opt-in, independent from wallpaper startup. Select only curated wallpapers by default, give the camera directory private permissions, and define retention if keeping the feature. Run the wallpaper independently so a busy camera cannot hold up the desktop background.

[home/default.nix L78–81](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/home/default.nix#L78-L81) points the **running** Quickshell instance directly at the writable checkout. Editing or switching a branch changes code that runs with the desktop account’s permissions. Moving the repo breaks the path. Rolling back a boot entry cannot restore these live files. I would make the installed profile use the following store-backed source, with the current live path reserved for a deliberate development mode.

```nix
xdg.configFile."quickshell".source = ./quickshell;
```

Keep the palette, VM registry and separation of UI components. If palette edits should also apply to tmux, replace the hardcoded colors in [modules/agents/guest.nix L102–110](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/modules/agents/guest.nix#L102-L110) with selected values passed into the guest. The current [palette comment](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/theme/palette.nix#L1-L3) overstates that integration.

### 3.3 UI correctness · Reproduced with isolated JavaScript

| Component | Evidence | Fix |
|---|---|---|
| [home/quickshell/Bar.qml L81–100](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/home/quickshell/Bar.qml#L81-L100) | Linux already counts guest and guest-nice time inside user and nice. A sample with 25 guest ticks and 75 idle ticks displayed **40%** for **25%** actual use | Sum only `f.slice(0, 8)` through steal time. Preserve idle + iowait if that is the desired display convention. [Kernel accounting](https://github.com/torvalds/linux/blob/master/kernel/sched/cputime.c) |
| [home/quickshell/Notifications.qml L51–60](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/home/quickshell/Notifications.qml#L51-L60) | A noncritical timeout of 0 expired after 6 seconds. A 50 ms request became 15 seconds. The pinned [server](https://github.com/quickshell-mirror/quickshell/blob/v0.3.2/src/services/notifications/server.cpp#L180-L195) and [property setter](https://github.com/quickshell-mirror/quickshell/blob/v0.3.2/src/services/notifications/notification.cpp#L108-L116) pass through the raw value | Follow the [notification specification](https://specifications.freedesktop.org/notification/latest-single/). Use the default for negative timeouts, keep 0 until dismissal, and treat positive values as milliseconds. Make any cap explicit. Remove `imageSupported` until an image is rendered |
| [home/quickshell/AgentPanel.qml L176–191](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/home/quickshell/AgentPanel.qml#L176-L191) | Simulated `resuming`, `suspending` and `unsupported` all displayed battery-saver mode. The script reads only PCI runtime state | Display the actual transition or unknown state. Use a separate boot marker for battery-saver. Remove the 0 W claim. [NVIDIA](https://download.nvidia.com/XFree86/Linux-x86_64/610.43.03/README/dynamicpowermanagement.html) documents separate video-memory power states |

Additional improvements from inspection

* [home/quickshell/shell.qml L32–50](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/home/quickshell/shell.qml#L32-L50) rechecks thresholds only on percentage changes. When the battery arrives already below 5%, the loop can emit the 20% category first. Evaluate on ready, discharging and percentage changes, choose the most urgent crossed threshold, and reset on charge.
* [home/quickshell/Bar.qml L102–107](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/home/quickshell/Bar.qml#L102-L107) polls Wi-Fi separately per monitor. The label “offline” can be wrong on Ethernet. Use NetworkManager connection state, avoid scans for a status display, and constrain long SSIDs so the center clock remains legible.
* The launcher’s extracted scoring logic passed the case, hidden-app, ordering and no-result tests. Centralize launcher and agent toggles in [home/quickshell/Ui.qml L5–9](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/home/quickshell/Ui.qml#L5-L9) so bar clicks enforce the same mutual exclusion as the IPC handlers. Bound the notification stack so long-lived messages cannot push controls off screen.

### 3.4 Session, lock and GPU · Mixed evidence

* The locked nixpkgs packages are [Hyprland 0.57.2](https://github.com/NixOS/nixpkgs/blob/23bf3288d87fd6d46b0f2ef6e7050b770839f5d6/pkgs/by-name/hy/hyprland/package.nix#L94), [Hyprlock 0.9.7](https://github.com/NixOS/nixpkgs/blob/23bf3288d87fd6d46b0f2ef6e7050b770839f5d6/pkgs/by-name/hy/hyprlock/package.nix#L25) and [Quickshell 0.3.2](https://github.com/NixOS/nixpkgs/blob/23bf3288d87fd6d46b0f2ef6e7050b770839f5d6/pkgs/by-name/qu/quickshell/package.nix#L26-L37). The Lua format is appropriate. After palette substitution, Lua loaded with stubbed Hyprland calls and produced 55 unique binding strings. All 18 animation names exist in the [animation tree](https://github.com/hyprwm/Hyprland/blob/v0.57.2/src/config/shared/animation/AnimationTree.cpp#L15-L60). The 36 `hl.config` settings matched the source's option names after normalizing the two nested [border keys](https://github.com/hyprwm/Hyprland/blob/v0.57.2/example/hyprland.lua#L90-L97). These checks do not run the compositor.
* [home/hypr/hyprlock.conf L3–6](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/home/hypr/hyprlock.conf#L3-L6) sets `general.grace`. That key is absent from the pinned [config registry](https://github.com/hyprwm/hyprlock/blob/v0.9.7/src/config/ConfigManager.cpp#L243-L252). Grace is a [command-line option](https://github.com/hyprwm/hyprlock/blob/v0.9.7/src/main.cpp#L29-L62) with a zero default. Remove the obsolete line. The parser [logs invalid entries and continues](https://github.com/hyprwm/hyprlock/blob/v0.9.7/src/config/ConfigManager.cpp#L388-L392), so this alone does not demonstrate a failed lock.
* [modules/nixos/desktop.nix L18–20](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/modules/nixos/desktop.nix#L18-L20) activates [system Hypridle](https://github.com/NixOS/nixpkgs/blob/23bf3288d87fd6d46b0f2ef6e7050b770839f5d6/nixos/modules/programs/wayland/hyprlock.nix#L17-L26) via Hyprlock. [home/default.nix L154–177](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/home/default.nix#L154-L177) also defines a [Home Manager user unit](https://github.com/nix-community/home-manager/blob/3c830b3ed879d0919da958ec9f3e30ab54e736bc/modules/services/hypridle.nix#L85-L114) of the same name. User unit precedence can mask one definition. Do not assume two running daemons. Choose one service owner. For example, keep the NixOS unit and set `services.hypridle.package = null;` in Home Manager to generate only the config. Verify the resulting PATH for `brightnessctl`, the active unit and the actual resume lock. The [pinned idle daemon](https://github.com/hyprwm/hypridle/blob/v0.1.8/src/core/Hypridle.cpp#L109-L130) recognizes the existing sleep and lock commands when the lock notifier is available.
* [modules/nixos/desktop.nix L26–39](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/modules/nixos/desktop.nix#L26-L39) uses tuigreet. Set `services.greetd.useTextGreeter = true;` for [TTY handling](https://github.com/NixOS/nixpkgs/blob/23bf3288d87fd6d46b0f2ef6e7050b770839f5d6/nixos/modules/services/display-managers/greetd.nix#L64-L72). Test login, logout and a second login. Verify keyring unlock, portals and the user services after each. Consider a supervised Quickshell user service with restart-on-failure so a crash does not remove the launcher and notifications for the whole session.
* The [Legion hardware module](https://github.com/NixOS/nixos-hardware/blob/30df15cf202a5afb53eb10139ae6b8dc7ab2c920/lenovo/legion/16iax10h/default.nix#L7-L37) exists and supplies the same PCI addresses as [modules/nixos/gpu.nix L20–39](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/modules/nixos/gpu.nix#L20-L39). [PRIME](https://github.com/NixOS/nixos-hardware/blob/30df15cf202a5afb53eb10139ae6b8dc7ab2c920/common/gpu/nvidia/prime.nix#L12-L34) supplies the offload command and battery specialization. The [toolkit module](https://github.com/NixOS/nixpkgs/blob/23bf3288d87fd6d46b0f2ef6e7050b770839f5d6/nixos/modules/services/hardware/nvidia-container-toolkit/default.nix#L235-L253) already requests CDI for supported Docker versions. The extra explicit flag is redundant on that path. Confirm the GPU addresses, DRM links, HDMI routing, suspend, 240 Hz mode, offload and CUDA from rootless Docker on the actual laptop. Keep a working boot generation before updating the newest kernel and its out-of-tree drivers.
* Ollama starts on demand. A five-minute model keep-alive controls residency. It does not stop the daemon or guarantee runtime suspension after exactly five minutes. With battery-saver selected, the CUDA package and start action remain present even though the GPU is removed. Decide whether to hide the action or offer explicit CPU operation.
* [modules/agents/agent.sh L107–120](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/modules/agents/agent.sh#L107-L120) connects using plain SSH from Kitty. Verify `infocmp xterm-kitty` in the guest before depending on tmux. If missing, add `pkgs.kitty.terminfo` to guest packages. The [Kitty documentation](https://sw.kovidgoyal.net/kitty/kittens/ssh/) explains the remote terminal requirement. Actual guest terminal support remains unverified.

## 4. Verification and rollout

### Evidence from this review

| Check | Result and boundary |
|---|---|
| Repository | Entire default-branch tree at [victorboudet/nixconf · 8122e1c1d8d3](https://github.com/victorboudet/nixconf/commit/8122e1c1d8d3f8cded03797622756a04456b245d). Every one of the 31 downloaded blobs matched its Git object hash. No repository write. No Actions runs or commit statuses returned at review time |
| Nix and lock | All 15 Nix files parsed with Tree-sitter. Static relative paths resolved. JSON, node references and hash lengths passed. Upstream modules were checked using the exact GitHub revisions in the lock. No NAR hash recomputation, Nix evaluation or derivation builds |
| Desktop | All eight QML files parsed with Tree-sitter. Starship TOML parsed. Hyprland templates rendered using the palette values and loaded in Lua with stub APIs. The four PipeWire device tokens remained intentionally. JavaScript samples exercised launcher, CPU, notification and GPU code. No Qt type-loading, Wayland session or hardware test |
| CLI and identity | Bash syntax passed for the CLI and three extracted helpers. Three reconstructed aliases passed `ssh -G`. Public key format passed `ssh-keygen`. The simulated CLI covered status, start, stop, restart, attach, files, shell, login, Ollama toggling, missing arguments, permission denial, timeout and missing data. Services, SSH and capture tools were stubbed. ShellCheck was unavailable |
| Storage | Dry-run reconstruction of duplicate tmpfiles entries. No live partitioning, encryption, guest disks, recovery or Btrbk jobs tested |
| Secret review | Targeted checks for common private-key headers, common token forms and literal credentials found the initial password. This does not cover untracked files, external secrets or all token formats |

The root Nixpkgs input is `nixpkgs_2` in [flake.lock L95–118](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/flake.lock#L95-L118). The separate tarball node feeds `nixos-hardware`. This adds a second source pin. Whether any runtime packages are duplicated depends on the built closure. Disko, Home Manager and microvm.nix follow the root Nixpkgs input. Retain the checked-in lock. [README.md L158–162](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/README.md#L158-L162) still says to commit it. The state versions describe compatibility behavior and should remain unchanged during routine input updates.

### Run the companion preflight

Use a trusted checkout on a Nix-equipped x86-64 Linux system with Bash and jq. Run the desired mode from its root, substituting the path to the downloaded script. No sudo is needed.

```bash
bash /path/to/nixconf-preflight.sh
bash /path/to/nixconf-preflight.sh --plan
bash /path/to/nixconf-preflight.sh --build
```

The default runs [flake checks](https://nix.dev/manual/nix/2.35/command-ref/new-cli/nix3-flake-check.html) without building the checks and then projects the evaluated host, battery specialization, pinned Disko derivation and declarative guests into a small JSON summary. `--plan` adds a dry run. `--build` actually builds the system and the Disko program without creating a result link. The host pulls in the [specialization](https://github.com/NixOS/nixpkgs/blob/23bf3288d87fd6d46b0f2ef6e7050b770839f5d6/nixos/modules/system/activation/specialisation.nix#L27-L29) and [guest closures](https://github.com/microvm-nix/microvm.nix/blob/030f2256cafaefee7b3545829b563a4ac86244dc/nixos-modules/host/default.nix#L115-L149). These commands can use the network, Nix store and cache. None activates the system, starts VMs or executes the Disko program. If checks fail, resolve the first evaluation or build error before proceeding.

Review warnings are advisory unless `--strict` is supplied. Strict mode exits 3 for warnings after successful requested checks. The current configuration is expected to produce warnings. The script assumes the current host name, battery profile and declarative guest layout. It cannot prove the live firewall or recovery policy. I tested the shell and jq paths in nine simulated runs and parsed the embedded Nix expression. This review environment lacks the Nix executable. An actual Nix run remains outstanding.

### Acceptance tests on the target

| Area | Evidence to collect |
|---|---|
| Boot and LUKS | Boot normally and into battery-saver, verify unlock and Windows boot selection. Inspect `findmnt` for `/home`, `/srv/agents` and `/var/lib/microvms`. Monitor `df -h /boot` because 15 generations and a 1 GiB ESP leave variable headroom |
| Guest lifecycle | Confirm guests are initially stopped. Start each, then two at once. Check SSH, a fresh tmux attach, UID ownership in both directions and persisted files after restart. Check the two store paths and a writable workspace |
| Network policy | Inspect `sudo nft list ruleset`, `ip route` and `ss -lnt`. In a controlled network test DNS and HTTPS, permitted inference, denied peer and local services, and denied unsolicited inbound connections. Repeat after changing uplinks. Use owned test endpoints only |
| Login and lock | Check `hyprctl configerrors`, `systemctl --user cat hypridle.service` and `systemctl --user --failed`. Test manual lock, inactivity, lid close, resume, logout and a second login |
| GPU | Check `lspci -nnk` and DRM links, then `agent gpu` before, during and after a known GPU workload. Verify CUDA from a rootless container, external display behavior and battery-saver availability. Avoid continuous GPU polling that can wake the device |
| Recovery | Confirm scheduled snapshots, restore a sample home file and an uncommitted workspace file from independent storage, and verify an older boot generation starts. Confirm a guest home reset leaves workspace data as intended |

### Maintenance changes worth making

1. **Every change** — Run the default preflight, CLI fixtures and syntax checks on a trusted Linux runner. Keep credentialed jobs separate from untrusted changes. Make status and CPU test fixtures part of the repository.
2. **Before an update** — Replace the one-step all-input habit in [home/fish.nix L9–14](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/home/fish.nix#L9-L14) with small, reviewable updates when diagnosing regressions. Use the same commit for planning, building and installing. Run the optional [Disko install test](https://github.com/nix-community/disko/blob/a4a30114d91417e1cb2e211418eb8a952cbfd760/module.nix#L300-L312) in a disposable, KVM-capable test environment, adapting machine-specific assumptions there.
3. **After a successful build** — Use `rebuild-test` with local recovery access, then switch only once the desktop and guest checks pass. A test activation does not set the new boot default. Amend [README.md L96–98](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/README.md#L96-L98) accordingly. Keep one known-good generation until both boot profiles and recovery work.
4. **Before sharing the repository** — Review the personal identity, email, drive identifiers, public-key comment and camera path. Keep passwords, private keys, provider logins and plaintext environment files outside tracked paths. Expand [.gitignore L1–5](https://github.com/victorboudet/nixconf/blob/8122e1c1d8d3f8cded03797622756a04456b245d/.gitignore#L1-L5) for accidental local secret files while retaining the public key and lockfile.

The existing split into host, hardware, guest, user and theme modules is suitable for a single laptop. The changes above address concrete reliability and isolation problems without introducing another framework.
