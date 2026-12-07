{ config, lib, ... }:

let
  wifiSecretFile = ../secrets/wifi.yaml;
in
{
  sops.secrets = {
    wifi_ssid = {
      sopsFile = wifiSecretFile;
      format = "yaml";
      key = "InitNetwork_ssid";
    };
    wifi_password = {
      sopsFile = wifiSecretFile;
      format = "yaml";
      key = "InitNetwork_password";
    };
  };

  sops.templates."networkmanager-wifi.env".content = ''
    WIFI_INITNETWORK_SSID="${config.sops.placeholder.wifi_ssid}"
    WIFI_INITNETWORK_PASSWORD="${config.sops.placeholder.wifi_password}"
  '';

  networking.networkmanager.ensureProfiles = {
    environmentFiles = [ config.sops.templates."networkmanager-wifi.env".path ];

    profiles.InitNetwork = {
      connection = {
        id = "InitNetwork";
        type = "wifi";
        autoconnect = true;
        autoconnect-priority = 100;
        permissions = "";
      };

      wifi = {
        mode = "infrastructure";
        ssid = "$WIFI_INITNETWORK_SSID";
      };

      wifi-security = {
        key-mgmt = "wpa-psk";
        psk = "$WIFI_INITNETWORK_PASSWORD";
      };

      ipv4.method = "auto";
      ipv6.method = "auto";
    };
  };

  # Wait for SOPS decryption before NetworkManager creates the profile.
  systemd.services.NetworkManager-ensure-profiles = {
    wants = [ "sops-install-secrets.service" ];
    after = [ "sops-install-secrets.service" ];
  };
}
