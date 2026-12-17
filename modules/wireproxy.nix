{ config, lib, pkgs, spec ? {}, ... }:

let
  cfg = config.services.awg-wireproxy;
  configName = spec.wireproxyConfig or null;
  hasConfig = configName != null && configName != "";
  secretName = if hasConfig then builtins.baseNameOf configName else null;
  secretFile = if hasConfig then ../secrets + "/${secretName}" else null;
  domainsSecretFile = ../secrets/awg-domains.txt;
  hasDomainsFile = builtins.pathExists domainsSecretFile;
  domainsCredential = if hasDomainsFile then "%d/domains.txt" else "/dev/null";

  wireproxy = pkgs.stdenvNoCC.mkDerivation {
    pname = "awg-wireproxy";
    version = "2.1.0";
    src = pkgs.fetchurl {
      url = "https://github.com/bropines/awg-wireproxy/releases/download/v2.1.0/awg-wireproxy_2.1.0_linux_amd64.tar.gz";
      hash = "sha256-qgXbxnGYtWQXM05KqL/Kc80jupRutw4ccgWyMZ1hgxE=";
    };
    dontBuild = true;
    installPhase = ''
      runHook preInstall
      install -Dm755 wireproxy $out/bin/wireproxy
      runHook postInstall
    '';
    meta = {
      description = "Userspace AmneziaWG/WireGuard SOCKS5 proxy";
      homepage = "https://github.com/bropines/awg-wireproxy";
      license = lib.licenses.isc;
      mainProgram = "wireproxy";
      platforms = [ "x86_64-linux" ];
    };
  };

  prepareConfig = pkgs.writeShellScript "awg-wireproxy-prepare-config" ''
    set -euo pipefail
    source_config="$1"
    domains_file="$2"
    runtime_config="$3"

    ${pkgs.coreutils}/bin/install -m 0600 "$source_config" "$runtime_config"

    {
      printf '\n[Socks5]\n'
      printf 'BindAddress = %s\n' '${cfg.proxyAddress}'
      count=0

      if [ -f "$domains_file" ]; then
        while IFS= read -r domain || [ -n "$domain" ]; do
          domain="$(printf '%s' "$domain" | ${pkgs.gnused}/bin/sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//')"
          case "$domain" in
            ""|\#*) continue ;;
          esac

          if ! printf '%s\n' "$domain" | ${pkgs.gnugrep}/bin/grep -Eq '^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)+
    } >> "$runtime_config"
  '';
in
{
  options.services.awg-wireproxy = {
    enable = lib.mkEnableOption "AmneziaWG userspace SOCKS5 proxy";
    configFile = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = if hasConfig then config.sops.secrets.${secretName}.path else null;
      description = "SOPS-decrypted AmneziaWG configuration.";
    };
    proxyAddress = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.1:25344";
      readOnly = true;
      description = "Local SOCKS5 listener address.";
    };
  };

  config = lib.mkMerge [
    (lib.mkIf hasConfig {
      sops.secrets.${secretName} = {
        format = "binary";
        sopsFile = secretFile;
        mode = "0400";
        owner = "root";
        restartUnits = [ "awg-wireproxy.service" ];
      };
    })
    (lib.mkIf hasDomainsFile {
      sops.secrets."awg-domains.txt" = {
        format = "binary";
        sopsFile = domainsSecretFile;
        mode = "0400";
        owner = "root";
        restartUnits = [ "awg-wireproxy.service" ];
      };
    })
    {
      services.awg-wireproxy.enable = lib.mkDefault hasConfig;
    }
    (lib.mkIf cfg.enable {
      assertions = [{
        assertion = cfg.configFile != null;
        message = "services.awg-wireproxy requires spec.wireproxyConfig pointing to an encrypted config in secrets/.";
      }];
      environment.systemPackages = [ wireproxy ];
      systemd.services.awg-wireproxy = {
        description = "AmneziaWG userspace SOCKS5 proxy";
        documentation = [ "https://github.com/bropines/awg-wireproxy" ];
        wantedBy = [ "multi-user.target" ];
        wants = [ "network-online.target" "sops-install-secrets.service" ];
        after = [ "network-online.target" "sops-install-secrets.service" ];
        serviceConfig = {
          Type = "simple";
          DynamicUser = true;
          RuntimeDirectory = "wireproxy";
          RuntimeDirectoryMode = "0700";
          LoadCredential = [ "awg.conf:${cfg.configFile}" ]
            ++ lib.optional hasDomainsFile "domains.txt:${config.sops.secrets."awg-domains.txt".path}";
          ExecStartPre = "${prepareConfig} %d/awg.conf ${domainsCredential} %t/wireproxy/config.conf";
          ExecStart = "${wireproxy}/bin/wireproxy -c %t/wireproxy/config.conf";
          Restart = "on-failure";
          RestartSec = "5s";
          NoNewPrivileges = true;
          PrivateTmp = true;
          PrivateDevices = true;
          ProtectHome = true;
          ProtectSystem = "strict";
          ProtectClock = true;
          ProtectControlGroups = true;
          ProtectKernelLogs = true;
          ProtectKernelModules = true;
          ProtectKernelTunables = true;
          RestrictAddressFamilies = [ "AF_INET" "AF_INET6" "AF_UNIX" ];
          LockPersonality = true;
        };
      };
    })
  ];
}
; then
            echo "Invalid domain in awg-domains.txt: $domain" >&2
            exit 1
          fi

          domain="$(printf '%s' "$domain" | ${pkgs.coreutils}/bin/tr '[:upper:]' '[:lower:]')"
          escaped_domain="$(printf '%s' "$domain" | ${pkgs.gnused}/bin/sed 's/\./\\./g')"
          printf 'TunnelDomains = ^(.*\\.)?%s$\n' "$escaped_domain"
          count=$((count + 1))
        done < "$domains_file"
      fi
    } >> "$runtime_config"
  '';
in
{
  options.services.awg-wireproxy = {
    enable = lib.mkEnableOption "AmneziaWG userspace SOCKS5 proxy";
    configFile = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = if hasConfig then config.sops.secrets.${secretName}.path else null;
      description = "SOPS-decrypted AmneziaWG configuration.";
    };
    proxyAddress = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.1:25344";
      readOnly = true;
      description = "Local SOCKS5 listener address.";
    };
  };

  config = lib.mkMerge [
    (lib.mkIf hasConfig {
      sops.secrets.${secretName} = {
        format = "binary";
        sopsFile = secretFile;
        mode = "0400";
        owner = "root";
        restartUnits = [ "awg-wireproxy.service" ];
      };
    })
    {
      sops.secrets."awg-domains.txt" = {
        format = "binary";
        sopsFile = domainsSecretFile;
        mode = "0400";
        owner = "root";
        restartUnits = [ "awg-wireproxy.service" ];
      };
      services.awg-wireproxy.enable = lib.mkDefault hasConfig;
    }
    (lib.mkIf cfg.enable {
      assertions = [{
        assertion = cfg.configFile != null;
        message = "services.awg-wireproxy requires spec.wireproxyConfig pointing to an encrypted config in secrets/.";
      }];
      environment.systemPackages = [ wireproxy ];
      systemd.services.awg-wireproxy = {
        description = "AmneziaWG userspace SOCKS5 proxy";
        documentation = [ "https://github.com/bropines/awg-wireproxy" ];
        wantedBy = [ "multi-user.target" ];
        wants = [ "network-online.target" "sops-install-secrets.service" ];
        after = [ "network-online.target" "sops-install-secrets.service" ];
        serviceConfig = {
          Type = "simple";
          DynamicUser = true;
          RuntimeDirectory = "wireproxy";
          RuntimeDirectoryMode = "0700";
          LoadCredential = [
            "awg.conf:${cfg.configFile}"
            "domains.txt:${config.sops.secrets."awg-domains.txt".path}"
          ];
          ExecStartPre = "${prepareConfig} %d/awg.conf %d/domains.txt %t/wireproxy/config.conf";
          ExecStart = "${wireproxy}/bin/wireproxy -c %t/wireproxy/config.conf";
          Restart = "on-failure";
          RestartSec = "5s";
          NoNewPrivileges = true;
          PrivateTmp = true;
          PrivateDevices = true;
          ProtectHome = true;
          ProtectSystem = "strict";
          ProtectClock = true;
          ProtectControlGroups = true;
          ProtectKernelLogs = true;
          ProtectKernelModules = true;
          ProtectKernelTunables = true;
          RestrictAddressFamilies = [ "AF_INET" "AF_INET6" "AF_UNIX" ];
          LockPersonality = true;
        };
      };
    })
  ];
}
