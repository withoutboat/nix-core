{ config, lib, pkgs, spec ? {}, ... }:

let
  cfg = config.services.awg-wireproxy;

  configName = spec.wireproxyConfig or spec.amneziaConfig or null;
  hasConfig = configName != null && configName != "";
  secretName = if hasConfig then builtins.baseNameOf configName else null;
  secretFile = if hasConfig then ../secrets + "/${secretName}" else null;

  wireproxy = pkgs.stdenvNoCC.mkDerivation {
    pname = "awg-wireproxy";
    version = "2.1.0";

    src = pkgs.fetchurl {
      url = "https://github.com/bropines/awg-wireproxy/releases/download/v2.1.0/awg-wireproxy_2.1.0_linux_amd64.tar.gz";
      hash = "sha256-qgXbxnGYtWQXM05KqL/Kc80jupRutw4ccgWyMZ1hgxE=";
    };

    dontUnpack = false;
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
    runtime_config="$2"

    ${pkgs.coreutils}/bin/install -m 0600 "$source_config" "$runtime_config"

    # Remove awg-quick-only DNS and empty optional parameters.
    ${pkgs.gnused}/bin/sed -i -E '/^[[:space:]]*[A-Za-z0-9_-]+[[:space:]]*=[[:space:]]*$/d; /^[[:space:]]*DNS[[:space:]]*=/d' "$runtime_config"

    if ${pkgs.gnugrep}/bin/grep -Eq '^[[:space:]]*\[Socks5\][[:space:]]*$' "$runtime_config"; then
      echo "The AmneziaWG config already contains a [Socks5] section; refusing to risk a non-loopback listener." >&2
      exit 1
    fi

    ${pkgs.coreutils}/bin/cat >> "$runtime_config" <<'EOF'

    [Socks5]
    BindAddress = ${cfg.proxyAddress}
    EOF

    "${wireproxy}/bin/wireproxy" -n -c "$runtime_config"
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
      services.awg-wireproxy.enable = lib.mkDefault hasConfig;
    }

    (lib.mkIf cfg.enable {
      assertions = [
        {
          assertion = cfg.configFile != null;
          message = "services.awg-wireproxy requires spec.wireproxyConfig (or legacy spec.amneziaConfig) pointing to an encrypted config in secrets/.";
        }
      ];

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
          LoadCredential = "awg.conf:${cfg.configFile}";
          ExecStartPre = "${prepareConfig} %d/awg.conf %t/wireproxy/config.conf";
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
