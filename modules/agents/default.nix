# Agent hub, host side.
#
# Every agent is a microVM (cloud-hypervisor): its own kernel, its own disks, its own login.
#
#   host <-> VM   : routed point-to-point link vm-<name>, host = 10.77.0.1, VM = 10.77.0.<index>
#   VM -> internet: allowed (NAT), so the agents can reach their APIs
#   VM -> LAN / other VMs / IPv6: dropped; a VM can only send from its own IP
#   VM -> host    : only the Ollama gateway (10.77.0.1:11434). SSH goes host -> VM, never back.
#   outside -> VM : dropped (forward filtering is on; nothing is port-forwarded)
#   files         : /srv/agents/<name> on the host = /workspace in the VM (nothing else is shared,
#                   except the read-only /nix/store)
#
# Control everything with the `agent` command (or the Quickshell panel, SUPER+A).
{ config, lib, pkgs, inputs, palette, ... }:
let
  inherit (lib) mkOption mkEnableOption mkIf types;
  cfg = config.hub.agents;
  hostIP = "10.77.0.1";
  ipOf = vm: "10.77.0.${toString vm.index}";
  hex2 = n: lib.fixedWidthString 2 "0" (lib.toLower (lib.toHexString n));
  macOf = vm: "02:00:00:77:00:${hex2 vm.index}";
  admin = config.users.users.admin;
  vmSrc = lib.concatStringsSep ", " (lib.mapAttrsToList (name: vm: ''${ipOf vm} . "vm-${name}"'') cfg.vms);
  units = map (name: "microvm@${name}.service") (lib.attrNames cfg.vms) ++ [ "ollama.service" ];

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
    blockedNets = mkOption {
      type = types.listOf types.str;
      default = [ ];
      example = [ "193.48.0.0/16" ];
      description = ''
        Extra IPv4 prefixes the VMs must not reach, on top of the private, shared,
        link-local and multicast ranges that are always dropped. Put public LAN or VPN
        prefixes here (a campus or office network that uses public addresses).
      '';
    };
    sshKeys = mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = "Public keys allowed to SSH into the agent VMs.";
    };
  };

  # Importing the upstream host module enables it by default: follow hub.agents.enable.
  config = lib.mkMerge [ { microvm.host.enable = cfg.enable; } (mkIf cfg.enable {
    assertions = [
      {
        assertion = lib.allUnique (lib.mapAttrsToList (_: vm: vm.index) cfg.vms);
        message = "hub.agents.vms: every VM needs a unique index.";
      }
      {
        assertion = cfg.vms == { } || cfg.sshKeys != [ ];
        message = "hub.agents.sshKeys: at least one key is needed to reach the VMs.";
      }
      {
        # vm-<name> must fit the 15-byte interface name limit, and be a valid hostname.
        assertion = lib.all (n: builtins.match "[a-z][a-z0-9-]{0,11}" n != null) (lib.attrNames cfg.vms);
        message = "hub.agents.vms: names must be 1-12 chars of a-z, 0-9 and '-', starting with a letter.";
      }
      {
        assertion = admin.uid != null;
        message = "hub.agents: set users.users.admin.uid; the VMs reuse it for /workspace ownership.";
      }
    ];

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
        hub = { inherit hostIP palette; inherit (cfg) sshKeys; uid = admin.uid; };
      };
      config = ./guest.nix;
    }) cfg.vms;

    # Workspaces: owned by you (same uid as the `agent` user inside every VM), private.
    # microvm.nix already declares each share source in 10-microvm; override that entry
    # instead of adding a second, conflicting one.
    systemd.tmpfiles.settings."10-microvm" = lib.mapAttrs' (name: _:
      lib.nameValuePair "/srv/agents/${name}" {
        d = {
          user = lib.mkForce "admin";
          group = lib.mkForce "users";
          mode = lib.mkForce "0700";
        };
      }) cfg.vms;
    # VM disk images: no copy-on-write (better for disk images on btrfs).
    systemd.tmpfiles.rules = [
      "d /srv/agents 0755 root root -"
      "h /var/lib/microvms - - - - +C"
    ];

    # ---- Network ---------------------------------------------------------------
    systemd.network.enable = true;
    systemd.network.wait-online.enable = false;
    networking.networkmanager.unmanaged = [ "interface-name:vm-*" ];

    systemd.network.networks = lib.mapAttrs' (name: vm:
      lib.nameValuePair "30-vm-${name}" {
        matchConfig.Name = "vm-${name}";
        address = [ "${hostIP}/32" ];
        routes = [{ Destination = "${ipOf vm}/32"; }];
        networkConfig = {
          ConfigureWithoutCarrier = true;
          LinkLocalAddressing = "no"; # IPv4 only: no fe80:: on the host side of the link
          IPv6AcceptRA = false;
        };
        linkConfig.RequiredForOnline = "no";
      }) cfg.vms;

    networking.nat = {
      enable = true;
      internalIPs = [ "10.77.0.0/24" ];
    };

    # Default-drop forwarding: only replies and what the rules allow get through.
    # The NAT module then accepts new traffic *from* 10.77.0.0/24; nothing accepts new
    # traffic *towards* the VMs, so the outside cannot open connections to them.
    networking.firewall.filterForward = true;

    # Opened in the NixOS input chain for the VM interfaces (the guard below already
    # limits VMs to this one destination).
    networking.firewall.extraInputRules = ''
      iifname "vm-*" ip daddr ${hostIP} tcp dport 11434 accept
    '';

    # Runs before the NixOS firewall (priority -10). A drop here is final, whatever the
    # later chains accept; `accept` here only means "not refused by this table".
    networking.nftables.tables.agent-hub = {
      family = "inet";
      content = ''
        # Each tap may only carry its own VM's address.
        set vm_src {
          type ipv4_addr . ifname
          ${lib.optionalString (cfg.vms != { }) "elements = { ${vmSrc} }"}
        }

        chain forward {
          type filter hook forward priority -10; policy accept;
          # Nothing from outside may open a connection to a VM (replies are fine).
          oifname "vm-*" ct state new drop
          iifname != "vm-*" accept
          meta nfproto ipv6 drop
          ip saddr . iifname != @vm_src drop
          oifname "vm-*" drop
          ip daddr { 0.0.0.0/8, 10.0.0.0/8, 100.64.0.0/10, 127.0.0.0/8, 169.254.0.0/16, 172.16.0.0/12, 192.0.0.0/24, 192.168.0.0/16, 198.18.0.0/15, 224.0.0.0/3 } drop
          ${lib.optionalString (cfg.blockedNets != [ ]) "ip daddr { ${lib.concatStringsSep ", " cfg.blockedNets} } drop"}
        }

        # VMs reach the host only for the Ollama gateway; everything else they send to
        # the host (SSH, DNS, other services, IPv6) is dropped here, before the NixOS
        # firewall's general allows. Replies to host -> VM SSH are kept.
        chain input {
          type filter hook input priority -10; policy accept;
          iifname != "vm-*" accept
          ct state { established, related } accept
          meta nfproto ipv6 drop
          ip saddr . iifname != @vm_src drop
          ip daddr ${hostIP} tcp dport 11434 accept
          icmp type { echo-request, destination-unreachable, time-exceeded } ip daddr ${hostIP} accept
          drop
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
        ForwardAgent no
        ForwardX11 no
    '') cfg.vms);

    systemd.services = lib.concatMapAttrs (name: _: { "microvm@${name}".serviceConfig.Type = lib.mkForce "simple"; }) cfg.vms;

    # ---- Control without sudo ------------------------------------------------------
    # Lets your user start/stop/restart the declared agent VMs and Ollama (exactly those
    # units, only those verbs) without a password. No local/active-session check: the panel
    # runs as a user service, outside the login session, where polkit may not see one.
    security.polkit.enable = true;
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

    environment.etc."agent-hub/vms.json".text = builtins.toJSON registry;
    environment.systemPackages = [ agentCli ];
  }) ];
}
