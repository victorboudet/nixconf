#!/usr/bin/env bash
# This script does not access the target disks directly. Nix may fetch inputs,
# populate its store and cache, or realise prerequisites during evaluation.
# Use from the root of a trusted nixconf checkout as your usual user.
set -euo pipefail

usage() {
  cat <<'HELP'
Run from the root of the nixconf clone on a Nix-equipped Linux system.
  bash /path/to/nixconf-preflight.sh [--plan | --build] [--strict]
Default    Check the flake and evaluate the host, battery profile and guests.
--plan     Also show the build plan, including the Disko script derivation.
--build    Also build those targets with no result symlink. Can be very large.
--strict   Exit 3 on review warnings after the requested checks finish.
Requires bash, jq and Nix with flake support. No sudo, switching, partitioning,
service control or boot changes. The generated Disko program is never run.
Warnings highlight the assumptions of the December 2026 Legion configuration.
They do not certify the effective firewall, hardware or backup recoverability.
HELP
}
mode=eval
strict=0
for flag in "$@"; do
  case "$flag" in
    --plan|--build)
      if [[ $mode != eval ]]; then usage >&2; exit 2; fi
      mode=${flag#--}
      ;;
    --strict) strict=1 ;;
    --help|-h) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
done
for file in flake.nix flake.lock hosts/legion/default.nix; do
  if [[ ! -f $file ]]; then
    printf 'Missing %s. Run this from the nixconf root.\n' "$file" >&2
    exit 2
  fi
done
for tool in nix jq; do
  if ! command -v "$tool" >/dev/null; then
    printf 'Required executable missing — %s\n' "$tool" >&2
    exit 2
  fi
done
nixcmd=(nix --extra-experimental-features 'nix-command flakes')
locked=(--no-update-lock-file --no-write-lock-file)
target='.#nixosConfigurations.legion.config'
printf '%s\n' 'Checking flake outputs and evaluating NixOS assertions'
"${nixcmd[@]}" flake check "${locked[@]}" --no-build --show-trace .
# Restrict the projection to configuration flags and derivation paths.
# Never serialise the complete NixOS config, password values or SSH keys.
projection=$(cat <<'NIX'
cfg:
let
  guestSummary = name: vm:
    let
      g = vm.config.config;
      storeShares = builtins.filter (s: s.source == "/nix/store") g.microvm.shares;
      work = builtins.filter (s: s.mountPoint == "/workspace") g.microvm.shares;
    in {
      derivation = g.system.build.toplevel.drvPath;
      homeKeys = g.services.openssh.authorizedKeysInHomedir;
      authorizedKeyCount = builtins.length g.users.users.agent.openssh.authorizedKeys.keys;
      uid = g.users.users.agent.uid;
      auto = vm.autostart;
      memoryMiB = g.microvm.mem;
      vcpu = g.microvm.vcpu;
      storeShareCount = builtins.length storeShares;
      storeExportsReadOnly = builtins.all (s: s.readOnly) storeShares;
      workspaceMatches = builtins.length work == 1
        && (builtins.head work).source == "/srv/agents/${name}";
      rootSsh = g.services.openssh.settings.PermitRootLogin;
      passwordAuth = g.services.openssh.settings.PasswordAuthentication;
      keyboardAuth = g.services.openssh.settings.KbdInteractiveAuthentication;
    };
in {
  system = cfg.system.build.toplevel.drvPath;
  battery = cfg.specialisation.battery-saver.configuration.system.build.toplevel.drvPath;
  diskProgram = cfg.system.build.destroyFormatMount.drvPath;
  uid = cfg.users.users.admin.uid;
  hasInitialPlaintext = cfg.users.users.admin.initialPassword != null;
  wheelTrusted = builtins.elem "@wheel" cfg.nix.settings.trusted-users;
  filterForward = cfg.networking.firewall.filterForward;
  ollamaWildcard = builtins.elem cfg.services.ollama.host [ "0.0.0.0" "::" "[::]" ];
  remote = cfg.hub.remote.enable;
  sshEnabled = cfg.services.openssh.enable;
  sshOpenFirewall = cfg.services.openssh.openFirewall;
  sshPasswordAuth = cfg.services.openssh.settings.PasswordAuthentication;
  globalTcpPorts = cfg.networking.firewall.allowedTCPPorts;
  guests = builtins.mapAttrs guestSummary cfg.microvm.vms;
}
NIX
)
summary=$("${nixcmd[@]}" eval "${locked[@]}" --show-trace --json "$target" --apply "$projection")
jq -e '(.system | type == "string") and (.battery | type == "string")
  and (.diskProgram | type == "string") and (.guests | type == "object")' <<<"$summary" >/dev/null
jq '.' <<<"$summary"
warnings=$(jq -r '
  . as $h |
  (if .hasInitialPlaintext then "Set the admin credential privately before first boot." else empty end),
  (if .wheelTrusted then "Review root-equivalent Nix trust for @wheel." else empty end),
  (if .uid == null then "Host admin UID is dynamically allocated." else empty end),
  (if .filterForward == false then "Review custom forwarding policy. NixOS forward filtering is off." else empty end),
  (if .ollamaWildcard then "Review wildcard Ollama listener and model management access." else empty end),
  (if .sshEnabled and .sshOpenFirewall then "sshd is open on every interface, not only Tailscale." else empty end),
  (if .sshEnabled and .sshPasswordAuth != false then "Host sshd accepts passwords." else empty end),
  (if .remote and (.globalTcpPorts | any(. == 22 or . == 443 or . == 8443 or . == 8080 or . == 8800 or . == 8188)) then "A remote port is open beyond Tailscale." else empty end),
  (if (.guests|length) == 0 then "No declarative agent VMs found." else empty end),
  (.guests | to_entries[] | .key as $vm | .value |
    (if .homeKeys then "\($vm) accepts user-managed SSH keys." else empty end),
    (if .authorizedKeyCount == 0 then "\($vm) has no literal declarative key. Verify other key sources." else empty end),
    (if .storeExportsReadOnly == false then "\($vm) lacks an explicit read-only store export." else empty end),
    (if .workspaceMatches == false then "\($vm) workspace differs from the hub layout." else empty end),
    (if .uid == null or ($h.uid != null and .uid != $h.uid) then "\($vm) needs a UID mapping check." else empty end),
    (if .auto then "\($vm) starts automatically." else empty end),
    (if .rootSsh != "no" or .passwordAuth != false or .keyboardAuth != false then "\($vm) SSH settings diverge from key-only, non-root access." else empty end)
  )
' <<<"$summary")
if [[ -n $warnings ]]; then
  printf '\nReview warnings\n%s\n' "$warnings" >&2
fi
if [[ $mode != eval ]]; then
  opts=(--no-link --show-trace)
  if [[ $mode == plan ]]; then opts+=(--dry-run); fi
  "${nixcmd[@]}" build "${locked[@]}" "${opts[@]}" \
    "$target.system.build.toplevel" "$target.system.build.destroyFormatMount"
fi
printf '\nRequested Nix checks finished (%s). No activation or disk operation was requested.\n' "$mode"
if [[ $strict == 1 && -n $warnings ]]; then exit 3; fi
