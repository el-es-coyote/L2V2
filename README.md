# L2V2 - L2TP to VLESS/V2Ray Bridge

A complete VPN bridge solution that connects to an L2TP/IPsec VPN server and provides VLESS/SOCKS5 proxy endpoints for clients.

```
┌─────────┐     ┌─────────────┐     ┌──────────────┐     ┌──────────┐
│ Client  │────▶│   L2V2      │────▶│ L2TP/IPsec   │────▶│ Internet │
│ (VLESS) │     │   Server    │     │ VPN Server   │     │          │
└─────────┘     └─────────────┘     └──────────────┘     └──────────┘
```

## Features

- **L2TP/IPsec VPN Client** - Connects to your VPN server (MikroTik, etc.)
- **Xray Server** - Provides VLESS + SOCKS5 proxy endpoints
- **Reality Encryption** - High security without domain requirement
- **Chain Mode** - Route through external server for additional privacy
- **Web Dashboard** - Monitor status with SSL & authentication
- **Auto-Reconnect** - Watchdog service for reliable connections
- **Easy Menu** - Interactive configuration interface

## Requirements

- Ubuntu 20.04/22.04/24.04 or Debian 11/12
- Root access
- L2TP/IPsec VPN server credentials

## Quick Install

```bash
# Download
curl -O https://raw.githubusercontent.com/el-es-coyote/l2v2/main/l2v2-setup.sh
chmod +x l2v2-setup.sh

# Run
sudo ./l2v2-setup.sh
```

## Usage

### First Installation

When you run the script for the first time, it will prompt you for:

1. **VPN Server Settings**
   - Server IP address
   - Pre-Shared Key (PSK)
   - Username
   - Password

2. **Proxy Settings**
   - VLESS port (default: 443)
   - SOCKS5 port (default: 1080)
   - SOCKS5 credentials

3. **Dashboard Settings**
   - Dashboard port (default: 8080)
   - Dashboard credentials

### Menu Options

After installation, run `sudo ./l2v2-setup.sh` to access the menu:

```
  ██╗     ██████╗ ██╗   ██╗██████╗ 
  ██║     ╚════██╗██║   ██║╚════██╗
  ██║      █████╔╝██║   ██║ █████╔╝
  ██║     ██╔═══╝ ╚██╗ ██╔╝██╔═══╝ 
  ███████╗███████╗ ╚████╔╝ ███████╗
  ╚══════╝╚══════╝  ╚═══╝  ╚══════╝

  Status: INSTALLED
  VPN: CONNECTED (PPP: 172.16.16.2, Exit: x.x.x.x)

  1) Status
  2) Restart Services
  3) Change VPN Credentials
  4) Change Ports
  5) Configure Xray (Reality/Chain)
  6) Add Let's Encrypt SSL
  7) Show Configuration
  8) Uninstall
  0) Exit
```

### Helper Commands

```bash
# Check status
l2tp-status.sh

# Manual VPN connect
l2tp-connect.sh

# Manual VPN disconnect
l2tp-disconnect.sh

# Test SOCKS5 proxy
curl -x socks5://user:pass@SERVER_IP:1080 https://api.ipify.org
```

## Configuration

### Reality Encryption (Recommended)

1. Run `l2v2-setup.sh`
2. Select **5) Configure Xray**
3. Select **1) VLESS + Reality**
4. Choose an SNI (e.g., www.google.com)
5. Copy the generated share link

### Chain Mode

Route traffic through an external server for additional privacy:

```
Client → L2V2 → External Server → Internet
```

1. Set up a VLESS+Reality server elsewhere (e.g., DigitalOcean, Vultr)
2. Run `l2v2-setup.sh`
3. Select **5) Configure Xray**
4. Select **3) Setup Chain Mode**
5. Enter external server details

### Let's Encrypt SSL

1. Point a domain to your server IP
2. Run `l2v2-setup.sh`
3. Select **6) Add Let's Encrypt SSL**
4. Enter your domain and email

## Files

| Path | Description |
|------|-------------|
| `/root/.l2v2.conf` | Main configuration file |
| `/root/l2v2-config.txt` | Human-readable config |
| `/usr/local/etc/xray/config.json` | Xray configuration |
| `/usr/local/bin/l2tp-*.sh` | Helper scripts |
| `/var/www/l2v2/` | Dashboard files |

## Troubleshooting

### VPN Won't Connect

```bash
# Check IPsec status
ipsec statusall

# Check xl2tpd
systemctl status xl2tpd

# View logs
journalctl -u xl2tpd -f

# Manual connect
/usr/local/bin/l2tp-connect.sh
```

### Verify Exit IP

```bash
# Direct check
curl https://api.ipify.org

# Through SOCKS5
curl -x socks5://user:pass@localhost:1080 https://api.ipify.org
```

### Services Not Starting

```bash
# Restart all services
systemctl restart ipsec xl2tpd xray nginx l2tp-watchdog

# Check service status
systemctl status xray
systemctl status l2tp-watchdog
```

## Security Notes

- All credentials are stored in `/root/.l2v2.conf` (chmod 600)
- Dashboard uses self-signed SSL by default
- Reality encryption provides strong security without domain
- **SSH Protection**: Policy routing ensures SSH connections are never dropped when VPN connects
  - Uses packet marking (fwmark) to route SSH traffic outside VPN tunnel
  - Automatic cleanup when VPN disconnects
  - Logs to `/var/log/l2v2-routing.log`

## License

MIT License - See [LICENSE](LICENSE) for details.

## Contributing

Pull requests are welcome. For major changes, please open an issue first.

## Acknowledgments

- [Xray-core](https://github.com/XTLS/Xray-core) - VLESS/Reality implementation
- [strongSwan](https://www.strongswan.org/) - IPsec implementation
