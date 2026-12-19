# Agent hub, host side.
#
# Every agent is a microVM (cloud-hypervisor): its own kernel, its own disks, its own login.
#
#   host <-> VM   : routed point-to-point link vm-<name>, host = 10.77.0.1, VM = 10.77.0.<index>
#   VM -> internet: allowed (NAT), so the agents can reach their APIs
#   VM -> LAN / other VMs / IPv6: dropped
#   VM -> host    : only Ollama (11434). SSH goes host -> VM, never the other way.
#   files         : /srv/agents/<name> on the host = /workspace in the VM (nothing else is shared,
#                   except the read-only /nix/store)
#
# Control everything with the `agent` command (or the Quickshell panel, SUPER+A).
{ config, lib, pkgs, inputs, ... }:
let
  inherit (lib) mkOption mkEnableOption mkIf types;
  cfg = config.hub.agents;
  hostIP = "10.77.0.1";
  ipOf = vm: "10.77.0.${toString vm.index}";
  hex2 = n: lib.fixedWidthString 2 "0" (lib.toLower (lib.toHexString n));
  macOf = vm: "02:00:00:77:00:${hex2 vm.index}";

  vmOptions = { name, ... }: {
    options = {
      index = mkOption {
        type = types.ints.between 2 254;
        description = "Last byte of the VM's IP (10.77.0.<index>). Unique per VM.";
      };
      description = mkOption { type = types.str; default = name; };
      tools = mkOption {
        type = types.listOf types.package;
        default = [ ];
        description = "Agent CLIs and extra packages installed in this VM.";
      };
      vcpu = mkOption { type = types.ints.positive; default = 4; };
      memory = mkOption { type = types.ints.positive; default = 6144; description = "RAM in MiB."; };
      homeSize = mkOption { type = types.ints.positive; default = 30720; description = "Persistent /home disk, MiB."; };
    };
  };

  registry = lib.mapAttrs (name: vm: {
    ip = ipOf vm;
    inherit (vm) description vcpu memory;
  }) cfg.vms;

  agentCli = pkgs.writeShellApplication {
    name = "agent";
    runtimeInputs = with pkgs; [ jq openssh coreutils systemd xdg-utils kitty ];
    text = builtins.readFile ./agent.sh;
  };
in
{
  imports = [ inputs.microvm.nixosModules.host ];

  options.hub.agents = {
    enable = mkEnableOption "the microVM agent hub";
    vms = mkOption {
      type = types.attrsOf (types.submodule vmOptions);
      default = { };
    };
    sshKeys = mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = "Public keys allowed to SSH into the agent VMs.";
    };
  };

  config = mkIf cfg.enable {
    assertions = [{
      assertion = lib.allUnique (lib.mapAttrsToList (_: vm: vm.index) cfg.vms);
      message = "hub.agents.vms: every VM needs a unique index.";
    }];

    nixpkgs.overlays = [ inputs.microvm.overlay ];

    # ---- The VMs -------------------------------------------------------------
    microvm.vms = lib.mapAttrs (name: vm: {
      autostart = false; # start on demand: `agent start <name>`
      specialArgs = {
        agent = {
          inherit name;
          inherit (vm) index vcpu memory homeSize tools;
          ip = ipOf vm;
          mac = macOf vm;
        };
        hub = { inherit hostIP; inherit (cfg) sshKeys; };
      };
      config = ./guest.nix;
    }) cfg.vms;

    # Workspaces (owned by you: uid 1000 = the `agent` user inside every VM).
    # VM disk images: no copy-on-write (better for disk images on btrfs).
    systemd.tmpfiles.rules =
      [
        "d /srv/agents 0755 admin users -"
        "h /var/lib/microvms - - - - +C"
      ]
      ++ lib.mapAttrsToList (name: _: "d /srv/agents/${name} 0755 admin users -") cfg.vms;

    # ---- Network ---------------------------------------------------------------
    systemd.network.enable = true;
    systemd.network.wait-online.enable = false;
    networking.networkmanager.unmanaged = [ "interface-name:vm-*" ];

    systemd.network.networks = lib.mapAttrs' (name: vm:
      lib.nameValuePair "30-vm-${name}" {
        matchConfig.Name = "vm-${name}";
        address = [ "${hostIP}/32" ];
        routes = [{ Destination = "${ipOf vm}/32"; }];
        networkConfig.ConfigureWithoutCarrier = true;
        linkConfig.RequiredForOnline = "no";
      }) cfg.vms;

    networking.nat = {
      enable = true;
      internalIPs = [ "10.77.0.0/24" ];
    };

    # VMs may talk to the host only on the Ollama port.
    networking.firewall.extraInputRules = ''
      iifname "vm-*" tcp dport 11434 accept
    '';

    # No LAN, no VM-to-VM, no IPv6 out of the VMs. Everything else (= internet) is NATed.
    networking.nftables.tables.agent-hub = {
      family = "inet";
      content = ''
        chain forward {
          type filter hook forward priority -10; policy accept;
          iifname "vm-*" oifname "vm-*" drop
          iifname "vm-*" meta nfproto ipv6 drop
          iifname "vm-*" ip daddr { 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16, 100.64.0.0/10, 169.254.0.0/16, 224.0.0.0/4 } drop
        }
      '';
    };

    # `ssh agent-<name>` from the host.
    programs.ssh.extraConfig = lib.concatStrings (lib.mapAttrsToList (name: vm: ''
      Host agent-${name}
        HostName ${ipOf vm}
        User agent
        StrictHostKeyChecking accept-new
        UserKnownHostsFile ~/.ssh/known_hosts.agents
    '') cfg.vms);

    # ---- Control without sudo ------------------------------------------------------
    # Lets your user start/stop the agent VMs and Ollama (and only those units) without a password.
    security.polkit.enable = true;
    security.polkit.extraConfig = ''
      polkit.addRule(function(action, subject) {
        if (action.id == "org.freedesktop.systemd1.manage-units" && subject.user == "admin") {
          var unit = action.lookup("unit") || "";
          if (unit == "ollama.service" || unit.indexOf("microvm@") == 0) {
            return polkit.Result.YES;
          }
        }
      });
    '';

    environment.etc."agent-hub/vms.json".text = builtins.toJSON registry;
    environment.systemPackages = [ agentCli ];
  };
}
