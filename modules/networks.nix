{ config, lib, pkgs, spec ? {}, ... }:

let
  wifiSecretFile = ../secrets/wifi.yaml;
  hasWifiSecret = builtins.pathExists wifiSecretFile;
  wifiSecretPath = config.sops.secrets."wifi.yaml".path;
  python = pkgs.python3.withPackages (ps: [ ps.pyyaml ]);

  wifiProfileInstaller = pkgs.writeText "install-wifi-profiles.py" ''
    import configparser
    import hashlib
    import os
    import pathlib
    import subprocess
    import sys
    import tempfile
    import uuid

    import yaml

    secret_path = pathlib.Path(sys.argv[1])
    if not secret_path.is_file():
        print("Wi-Fi secret is unavailable; skipping profile installation", file=sys.stderr)
        raise SystemExit(0)

    with secret_path.open("r", encoding="utf-8") as stream:
        document = yaml.safe_load(stream) or {}

    networks = document.get("networks", [])
    if not isinstance(networks, list):
        raise SystemExit("Invalid Wi-Fi secret: networks must be a list")

    directory = pathlib.Path("/run/NetworkManager/system-connections")
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)

    for old_profile in directory.glob("nix-core-wifi-*.nmconnection"):
        old_profile.unlink(missing_ok=True)

    for network in networks:
        if not isinstance(network, dict):
            raise SystemExit("Invalid Wi-Fi secret: each network must be a mapping")

        ssid = network.get("ssid")
        password = network.get("password", "")
        name = network.get("name") or ssid
        priority = network.get("priority", 0)

        if not isinstance(ssid, str) or not ssid or len(ssid.encode("utf-8")) > 32:
            raise SystemExit("Invalid Wi-Fi secret: SSID must contain 1-32 UTF-8 bytes")
        if not isinstance(password, str) or not isinstance(name, str):
            raise SystemExit("Invalid Wi-Fi secret: name and password must be strings")
        if "\r" in ssid + password + name or "\n" in ssid + password + name:
            raise SystemExit("Invalid Wi-Fi secret: values must not contain line breaks")
        if not isinstance(priority, int):
            raise SystemExit("Invalid Wi-Fi secret: priority must be an integer")

        profile = configparser.RawConfigParser(interpolation=None)
        profile.optionxform = str
        profile["connection"] = {
            "id": name,
            "uuid": str(uuid.uuid5(uuid.NAMESPACE_DNS, "nix-core-wifi:" + ssid)),
            "type": "wifi",
            "autoconnect": "true",
            "autoconnect-priority": str(priority),
        }
        profile["wifi"] = {"mode": "infrastructure", "ssid": ssid}
        if password:
            profile["wifi-security"] = {"key-mgmt": "wpa-psk", "psk": password}
        profile["ipv4"] = {"method": "auto"}
        profile["ipv6"] = {"addr-gen-mode": "stable-privacy", "method": "auto"}

        filename = hashlib.sha256(ssid.encode("utf-8")).hexdigest()[:16]
        destination = directory / ("nix-core-wifi-" + filename + ".nmconnection")
        fd, temporary = tempfile.mkstemp(prefix=".wifi-", dir=directory, text=True)
        try:
            os.fchmod(fd, 0o600)
            with os.fdopen(fd, "w", encoding="utf-8") as stream:
                profile.write(stream, space_around_delimiters=False)
                stream.flush()
                os.fsync(stream.fileno())
            os.replace(temporary, destination)
        except Exception:
            try:
                os.unlink(temporary)
            except FileNotFoundError:
                pass
            raise

    subprocess.run(["nmcli", "connection", "reload"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
    print("Installed {} NetworkManager Wi-Fi profile(s)".format(len(networks)))
  '';

  bypassCfg = config.networking.bypass;

  v4Dns = builtins.filter (s: !lib.hasInfix ":" s) bypassCfg.dnsServers;
  v6Dns = builtins.filter (s: lib.hasInfix ":" s) bypassCfg.dnsServers;

  nftBypassCommands = ''
    ${pkgs.nftables}/bin/nft 'add table inet ${bypassCfg.nftablesTable}'
    ${pkgs.nftables}/bin/nft 'list set inet ${bypassCfg.nftablesTable} bypass_v4' >/dev/null 2>&1 || \
      ${pkgs.nftables}/bin/nft 'add set inet ${bypassCfg.nftablesTable} bypass_v4 { type ipv4_addr; flags timeout; timeout 1h; }'
    ${pkgs.nftables}/bin/nft 'list set inet ${bypassCfg.nftablesTable} bypass_v6' >/dev/null 2>&1 || \
      ${pkgs.nftables}/bin/nft 'add set inet ${bypassCfg.nftablesTable} bypass_v6 { type ipv6_addr; flags timeout; timeout 1h; }'
    ${pkgs.nftables}/bin/nft 'add chain inet ${bypassCfg.nftablesTable} output { type route hook output priority mangle; policy accept; }'
    ${pkgs.nftables}/bin/nft 'flush chain inet ${bypassCfg.nftablesTable} output'
    ${lib.optionalString (v4Dns != [ ]) ''
      ${pkgs.nftables}/bin/nft 'add rule inet ${bypassCfg.nftablesTable} output ip daddr { ${lib.concatStringsSep ", " v4Dns} } counter meta mark set ${toString bypassCfg.mark}'
    ''}
    ${lib.optionalString (v6Dns != [ ]) ''
      ${pkgs.nftables}/bin/nft 'add rule inet ${bypassCfg.nftablesTable} output ip6 daddr { ${lib.concatStringsSep ", " v6Dns} } counter meta mark set ${toString bypassCfg.mark}'
    ''}
    ${pkgs.nftables}/bin/nft 'add rule inet ${bypassCfg.nftablesTable} output ip daddr @bypass_v4 counter meta mark set ${toString bypassCfg.mark}'
    ${pkgs.nftables}/bin/nft 'add rule inet ${bypassCfg.nftablesTable} output ip6 daddr @bypass_v6 counter meta mark set ${toString bypassCfg.mark}'
    ${pkgs.nftables}/bin/nft 'add chain inet ${bypassCfg.nftablesTable} postrouting { type nat hook postrouting priority srcnat; policy accept; }'
    ${pkgs.nftables}/bin/nft 'flush chain inet ${bypassCfg.nftablesTable} postrouting'
    ${lib.optionalString (v4Dns != [ ]) ''
      ${pkgs.nftables}/bin/nft 'add rule inet ${bypassCfg.nftablesTable} postrouting ip daddr { ${lib.concatStringsSep ", " v4Dns} } counter masquerade'
    ''}
    ${lib.optionalString (v6Dns != [ ]) ''
      ${pkgs.nftables}/bin/nft 'add rule inet ${bypassCfg.nftablesTable} postrouting ip6 daddr { ${lib.concatStringsSep ", " v6Dns} } counter masquerade'
    ''}
    ${pkgs.nftables}/bin/nft 'add rule inet ${bypassCfg.nftablesTable} postrouting ip daddr @bypass_v4 counter masquerade'
    ${pkgs.nftables}/bin/nft 'add rule inet ${bypassCfg.nftablesTable} postrouting ip6 daddr @bypass_v6 counter masquerade'
  '';
in
{
  options.networking.bypass = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = spec.bypassEnable or spec.amneziaBypassEnable or true;
      description = "Enable DNS-based domain bypassing of VPN tunnel for direct internet access to specified domains.";
    };

    domains = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = spec.bypassDomains or spec.amneziaBypassDomains or [
        "nixos.org"
        "cachix.org"
        "flakehub.com"
        "garnix.io"
        "gitlab.com"
        "codeberg.org"
        "crates.io"
      ];
      description = "Domain suffixes to route directly via default gateway in bypass of VPN tunnel.";
    };

    dnsServers = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = spec.bypassDnsServers or spec.amneziaDnsServers or [
        "1.1.1.1"
        "1.0.0.1"
      ];
      description = "Upstream DNS servers that always bypass the VPN tunnel directly via default gateway.";
    };

    mark = lib.mkOption {
      type = lib.types.int;
      default = 51820;
      description = "Firewall mark (fwmark) used for bypassing the tunnel routing table.";
    };

    nftablesTable = lib.mkOption {
      type = lib.types.str;
      default = "awg_bypass";
      description = "Name of the nftables table used for bypass marks and sets.";
    };
  };

  config = lib.mkMerge [
    {
      # Firewall base configuration
      networking.firewall = {
        enable = lib.mkDefault true;
        # Loose reverse path prevents dropping bypass return packets arriving on physical interfaces
        checkReversePath = lib.mkDefault "loose";
      };

      # Essential kernel networking sysctls
      boot.kernel.sysctl = {
        "net.ipv4.conf.default.rp_filter" = lib.mkDefault 2;
        "net.ipv4.conf.all.rp_filter" = lib.mkDefault 2;
        "net.ipv4.ip_forward" = lib.mkDefault 1;
      };

      # Core networking tools for diagnostics and management
      environment.systemPackages = with pkgs; [
        iproute2
        nftables
        iptables
        dnsutils
        curl
        ethtool
        tcpdump
        traceroute
        conntrack-tools
      ];
    }

    (lib.mkIf (bypassCfg.enable && bypassCfg.domains != [ ]) {
      boot.kernelModules = [
        "nf_tables"
      ];

      networking.firewall.extraCommands = lib.mkAfter nftBypassCommands;

      networking.firewall.extraStopCommands = lib.mkAfter ''
        ${pkgs.nftables}/bin/nft 'delete table inet ${bypassCfg.nftablesTable}' 2>/dev/null || true
      '';

      services.dnsmasq = {
        enable = true;
        resolveLocalQueries = true;
        settings = {
          server = bypassCfg.dnsServers;
          nftset = map (domain: "/${domain}/4#inet#${bypassCfg.nftablesTable}#bypass_v4,6#inet#${bypassCfg.nftablesTable}#bypass_v6") bypassCfg.domains;
          # Ensure dnsmasq queries only the bypass upstream DNS servers and does not route queries into dead DHCP/tunnel resolvers
          no-resolv = true;
        };
      };

      systemd.services.dnsmasq = {
        after = [ "firewall.service" "network.target" ];
        wants = [ "firewall.service" ];
        preStart = lib.mkBefore nftBypassCommands;
        serviceConfig = {
          AmbientCapabilities = [ "CAP_NET_ADMIN" "CAP_NET_RAW" "CAP_NET_BIND_SERVICE" ];
        };
      };
    })

    (lib.mkIf hasWifiSecret {
      sops.secrets."wifi.yaml" = {
        sopsFile = wifiSecretFile;
        format = "yaml";
      };

      # Materialize decrypted profiles in /run, never in the Nix store.
      # This unit is pulled in by NetworkManager and runs before it starts.
      systemd.services.networkmanager-wifi-profiles = {
        description = "Install encrypted nix-core Wi-Fi profiles";
        wantedBy = [ "NetworkManager.service" ];
        before = [ "NetworkManager.service" ];
        wants = [ "sops-install-secrets.service" ];
        after = [ "sops-install-secrets.service" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = false;
          ExecStart = "${python}/bin/python ${wifiProfileInstaller} ${wifiSecretPath}";
        };
      };

      # If the YubiKey is inserted after boot, SOPS can decrypt the file and
      # this unit can materialize profiles without requiring a reboot.
      services.udev.extraRules = ''
        SUBSYSTEM=="usb", ATTR{idVendor}=="1050", TAG+="systemd", ENV{SYSTEMD_WANTS}+="networkmanager-wifi-profiles.service"
      '';
    })
  ];
}
