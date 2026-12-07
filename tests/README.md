# Historical Network Diagnostics

The scripts previously documented here tested the removed dnsmasq/nftables split-tunnel implementation and the kernel `awg-quick` interface. They are no longer part of the supported network setup and must not be used to validate the current configuration.

Current network components:
- NetworkManager manages Wi-Fi.
- `awg-wireproxy.service` provides a local SOCKS5 proxy at `127.0.0.1:25344`.
- Applications use the proxy explicitly; ordinary system traffic is not redirected.

Check the current service with:

```bash
systemctl status awg-wireproxy.service
journalctl -u awg-wireproxy.service -b
```

The dated directories in this folder are retained as historical diagnostic artifacts only.
