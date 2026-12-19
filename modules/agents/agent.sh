# agent: control the agent hub (microVMs, Ollama, dGPU state).
# Packaged by modules/agents/default.nix (writeShellApplication adds the shebang and `set -euo pipefail`).

REG=/etc/agent-hub/vms.json
GPU_DEV=/sys/bus/pci/devices/0000:02:00.0

usage() {
  cat <<'EOF'
agent: control the agent hub

  agent ls                   list agents and their state
  agent start   <name>       boot an agent VM
  agent stop    <name>       shut it down
  agent restart <name>
  agent attach  <name>       open its tmux session (boots it if needed)
  agent term    <name>       same, in a new kitty window
  agent ssh     <name> [cmd] plain ssh into it
  agent login   <name>       how to sign Claude / Codex in, then attach
  agent files   <name>       open its workspace (/srv/agents/<name>) in the file manager
  agent ollama  start|stop|toggle|status
  agent gpu                  dGPU power state (suspended = asleep)
  agent status --json        everything, for scripts and the bar
EOF
}

die() { echo "agent: $*" >&2; exit 1; }

NAMES=()
if [ -r "$REG" ]; then mapfile -t NAMES < <(jq -r 'keys[]' "$REG"); fi

need_vm() {
  local n=${1:-}
  [ -n "$n" ] || die "missing agent name (one of: ${NAMES[*]})"
  jq -e --arg n "$n" 'has($n)' "$REG" >/dev/null || die "unknown agent '$n' (one of: ${NAMES[*]})"
}

ip_of() { jq -r --arg n "$1" '.[$n].ip' "$REG"; }
state_of() { systemctl is-active "microvm@$1.service" 2>/dev/null || true; }
ollama_state() { systemctl is-active ollama.service 2>/dev/null || true; }

gpu_state() {
  if [ -r "$GPU_DEV/power/runtime_status" ]; then
    cat "$GPU_DEV/power/runtime_status"
  else
    echo "absent"
  fi
}

wait_ssh() {
  local ip=$1 i
  for i in $(seq 1 90); do
    if timeout 1 bash -c "exec 3<>/dev/tcp/$ip/22" 2>/dev/null; then
      return 0
    fi
    [ "$i" = 1 ] && echo "waiting for $ip to boot..." >&2
    sleep 1
  done
  die "VM at $ip did not come up (journalctl -u microvm@<name>)"
}

ensure_up() {
  if [ "$(state_of "$1")" != "active" ]; then
    systemctl start "microvm@$1.service"
  fi
  wait_ssh "$(ip_of "$1")"
}

status_json() {
  local vms='[]' n
  for n in "${NAMES[@]}"; do
    vms=$(jq -c --arg n "$n" --arg s "$(state_of "$n")" --slurpfile reg "$REG" \
      '. + [{name: $n, state: $s} + $reg[0][$n]]' <<<"$vms")
  done
  jq -nc --argjson vms "$vms" --arg ollama "$(ollama_state)" --arg gpu "$(gpu_state)" \
    '{vms: $vms, ollama: $ollama, gpu: $gpu}'
}

cmd=${1:-help}
name=${2:-}

case "$cmd" in
  ls | status)
    if [ "$name" = "--json" ]; then
      status_json
      exit 0
    fi
    printf '%-10s %-12s %-14s %s\n' AGENT STATE IP DESCRIPTION
    for n in "${NAMES[@]}"; do
      printf '%-10s %-12s %-14s %s\n' "$n" "$(state_of "$n")" "$(ip_of "$n")" \
        "$(jq -r --arg n "$n" '.[$n].description' "$REG")"
    done
    echo
    echo "ollama: $(ollama_state)    dGPU: $(gpu_state)"
    ;;
  start)
    need_vm "$name"
    systemctl start "microvm@$name.service"
    ;;
  stop)
    need_vm "$name"
    systemctl stop "microvm@$name.service"
    ;;
  restart)
    need_vm "$name"
    systemctl restart "microvm@$name.service"
    ;;
  attach)
    need_vm "$name"
    ensure_up "$name"
    exec ssh -t "agent-$name" "tmux new-session -A -s main -c /workspace"
    ;;
  term)
    need_vm "$name"
    exec kitty --class agent-term --title "agent / $name" agent attach "$name"
    ;;
  ssh)
    need_vm "$name"
    shift 2
    ensure_up "$name"
    exec ssh "agent-$name" "$@"
    ;;
  login)
    need_vm "$name"
    cat <<'EOF'
Sign in once per VM; the login is kept on the VM's /home disk.

  Claude Code:  run `claude`, choose your subscription, open the URL it prints
                in your browser on the host, paste the code back.
  Codex:        run `codex login --device-auth`, open the URL, enter the code.

Attaching now...
EOF
    ensure_up "$name"
    exec ssh -t "agent-$name" "tmux new-session -A -s main -c /workspace"
    ;;
  files)
    need_vm "$name"
    exec xdg-open "/srv/agents/$name"
    ;;
  ollama)
    case "$name" in
      start) systemctl start ollama.service ;;
      stop) systemctl stop ollama.service ;;
      toggle)
        if [ "$(ollama_state)" = "active" ]; then
          systemctl stop ollama.service
        else
          systemctl start ollama.service
        fi
        ;;
      status | "") ollama_state ;;
      *) die "agent ollama start|stop|toggle|status" ;;
    esac
    ;;
  gpu)
    gpu_state
    ;;
  help | -h | --help)
    usage
    ;;
  *)
    usage
    exit 1
    ;;
esac
