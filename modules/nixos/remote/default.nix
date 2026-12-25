# Your phone, from anywhere (4G, other Wi-Fi), over Tailscale. No port is open to the
# internet or the LAN: Tailscale connects the phone and the laptop directly (WireGuard),
# or through its relays when a network blocks that. No VPS needed.
#
#   https://legion.<tailnet>.ts.net        Open WebUI: chat with the local models, images
#   https://legion.<tailnet>.ts.net:8443   hub-remote: VMs, Ollama, GPU, "stay awake"
#   ssh admin@legion                        key-only  ->  `agent attach claude`
#
# Both web apps listen on 127.0.0.1 only; `tailscale serve` publishes them on the tailnet
# with a real HTTPS certificate (needed to install Open WebUI as an app on the phone).
# The agent VMs cannot reach any of it: their input chain (modules/agents) drops everything
# but the Ollama gateway, and 100.64.0.0/10 is in their forward drop list.
#
# Always on while the laptop is: Ollama and Open WebUI start at boot (idle, the dGPU stays
# asleep), ComfyUI starts on the first image request and stops after 15 idle minutes.
#
# One-time setup: see README, "Remote".
{ config, lib, pkgs, palette, ... }:
let
  inherit (lib) mkOption mkEnableOption mkIf types;
  cfg = config.hub.remote;
  ts = config.services.tailscale.interfaceName;
  c = palette.colors;

  server = pkgs.writers.writePython3Bin "hub-remote" { flakeIgnore = [ "E501" "W503" ]; }
    (builtins.readFile ./server.py);

  cssVars = lib.concatStrings (lib.mapAttrsToList (n: v: "--${n}:#${v};") c);
  page = pkgs.writeText "hub-remote.html"
    (builtins.replaceStrings [ "/*PALETTE*/" ] [ ":root{${cssVars}}" ] (builtins.readFile ./index.html));

  units = [ "open-webui.service" "hub-awake.service" "comfyui.service" "comfyui-proxy.service" ];
in
{
  imports = [ ./comfyui.nix ];

  options.hub.remote = {
    enable = mkEnableOption "phone access over Tailscale (sshd, hub-remote, Open WebUI, ComfyUI)";
    sshKeys = mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = "Extra public keys (your phone's) allowed to SSH in as admin, over Tailscale.";
    };
    controlPort = mkOption { type = types.port; default = 8800; description = "hub-remote, on 127.0.0.1."; };
    webuiPort = mkOption { type = types.port; default = 8080; description = "Open WebUI, on 127.0.0.1."; };
    stayAwakeOnAC = mkOption {
      type = types.bool;
      default = true;
      description = ''
        On AC power, do not suspend: closing the lid and idling only lock the screen.
        On battery the usual idle suspend applies; use "Stay awake" (page or SUPER+SHIFT+L).
      '';
    };
  };

  config = mkIf cfg.enable {
    warnings = lib.optional (cfg.sshKeys == [ ])
      "hub.remote: no phone SSH key (keys/phone.pub); sshd only accepts keys/admin.pub.";

    # ---- Tailscale ---------------------------------------------------------------------
    services.tailscale = {
      enable = true;
      openFirewall = true; # its UDP port, for direct (non-relayed) connections
    };
    # This system uses nftables only; without this tailscaled guesses and may pick iptables.
    systemd.services.tailscaled.environment.TS_DEBUG_FIREWALL_MODE = "nftables";

    networking.firewall.interfaces.${ts}.allowedTCPPorts = [ 22 443 8443 ];

    # Publish the two web apps on the tailnet, HTTPS. Waits for `sudo tailscale up` (once).
    # The serve config is kept by tailscaled; re-applying it at every boot is harmless.
    systemd.services.hub-tailscale-serve = {
      description = "Publish Open WebUI and hub-remote on the tailnet";
      wantedBy = [ "multi-user.target" ];
      wants = [ "tailscaled.service" ];
      after = [ "tailscaled.service" ];
      path = [ config.services.tailscale.package pkgs.jq ];
      serviceConfig = {
        Type = "simple"; # not oneshot: waiting for the login must not hold up boot
        RemainAfterExit = true;
        Restart = "on-failure";
        RestartSec = 30;
      };
      script = ''
        until tailscale status --json 2>/dev/null | jq -e '.BackendState == "Running"' >/dev/null; do
          sleep 10
        done
        # If HTTPS is off for the tailnet, this prints where to enable it and waits.
        tailscale serve --bg --https=443 http://127.0.0.1:${toString cfg.webuiPort}
        tailscale serve --bg --https=8443 http://127.0.0.1:${toString cfg.controlPort}
      '';
    };

    # ---- SSH (Tailscale only: the port is not opened anywhere else) ----------------------
    services.openssh = {
      enable = true;
      openFirewall = false;
      authorizedKeysInHomedir = false; # only the keys declared in this repo
      settings = {
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
        PermitRootLogin = "no";
        AllowUsers = [ "admin" ];
        X11Forwarding = false;
        AllowAgentForwarding = false;
        AllowTcpForwarding = "no";
      };
    };
    users.users.admin.openssh.authorizedKeys.keys = cfg.sshKeys;

    # ---- Open WebUI (always on) -------------------------------------------------------------
    services.open-webui = {
      enable = true;
      host = "127.0.0.1";
      port = cfg.webuiPort;
      openFirewall = false;
      environment = {
        OLLAMA_BASE_URL = "http://127.0.0.1:11434"; # full API: pull/delete from the phone
        ENABLE_OPENAI_API = "False";
        WEBUI_AUTH = "True"; # the FIRST account created becomes admin: create it right away
        SCARF_NO_ANALYTICS = "True";
        DO_NOT_TRACK = "True";
        ANONYMIZED_TELEMETRY = "False";
        # Built-in tools small local models call for no reason (a cyber question answered
        # with list_automations). Like everything here, only seeds a NEW database: on an
        # existing one, use Admin Settings, or per model: Capabilities > Builtin Tools.
        ENABLE_AUTOMATIONS = "False";
        ENABLE_CALENDAR = "False";

        # Images through ComfyUI (comfyui.nix). These only seed the first start; after that
        # Admin Settings > Images is the source of truth. Generation and editing stay off
        # until a workflow matching your models is pasted there (README, "Images").
        IMAGE_GENERATION_ENGINE = "comfyui";
        COMFYUI_BASE_URL = "http://127.0.0.1:${toString config.hub.comfyui.port}";
        IMAGE_EDIT_ENGINE = "comfyui";
        IMAGES_EDIT_COMFYUI_BASE_URL = "http://127.0.0.1:${toString config.hub.comfyui.port}";
      };
    };

    # ---- Stay awake ----------------------------------------------------------------------
    # Held by root, so it blocks your own `systemctl suspend` (hypridle) and the lid switch.
    # Started by the page, or by SUPER+SHIFT+L (lock without sleeping).
    systemd.services.hub-awake = {
      description = "Keep the laptop awake for remote use";
      serviceConfig.ExecStart = lib.escapeShellArgs [
        "${pkgs.systemd}/bin/systemd-inhibit"
        "--what=sleep:handle-lid-switch:handle-suspend-key"
        "--who=hub-remote"
        "--why=Stay awake"
        "--mode=block"
        "${pkgs.coreutils}/bin/sleep"
        "infinity"
      ];
    };
    services.logind.settings.Login = mkIf cfg.stayAwakeOnAC {
      HandleLidSwitchExternalPower = "ignore";
    };

    # ---- The control page ----------------------------------------------------------------
    systemd.services.hub-remote = {
      description = "Agent hub control page (phone)";
      wantedBy = [ "multi-user.target" ];
      after = [ "network.target" ];
      path = [ pkgs.systemd "/run/current-system/sw" ]; # the `agent` CLI
      environment = {
        HUB_REMOTE_PORT = toString cfg.controlPort;
        HUB_REMOTE_NAME = config.networking.hostName;
        HUB_REMOTE_PAGE = "${page}";
      };
      serviceConfig = {
        ExecStart = "${server}/bin/hub-remote";
        # Runs as you, so the polkit rules (agents module + below) let it start/stop units.
        User = "admin";
        Group = "users";
        Restart = "on-failure";
        UMask = "0077";
        NoNewPrivileges = true;
        CapabilityBoundingSet = "";
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
        PrivateDevices = true;
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectControlGroups = true;
        ProtectClock = true;
        RestrictNamespaces = true;
        RestrictRealtime = true;
        LockPersonality = true;
        MemoryDenyWriteExecute = true;
        SystemCallArchitectures = "native";
        RestrictAddressFamilies = [ "AF_INET" "AF_INET6" "AF_UNIX" ];
      };
    };

    security.polkit.extraConfig = ''
      polkit.addRule(function(action, subject) {
        if (action.id != "org.freedesktop.systemd1.manage-units") return;
        if (subject.user != "admin") return;
        var units = ${builtins.toJSON units};
        var verbs = ["start", "stop", "restart"];
        if (units.indexOf(action.lookup("unit")) >= 0 && verbs.indexOf(action.lookup("verb")) >= 0) {
          return polkit.Result.YES;
        }
      });
    '';
  };
}
