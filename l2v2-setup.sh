#!/bin/bash
#===============================================================================
#
#  L2V2 Setup - L2TP to VLESS/V2Ray Bridge
#  
#  A complete VPN bridge solution that connects to an L2TP/IPsec VPN server
#  and provides VLESS/SOCKS5 proxy endpoints for clients.
#
#  Features:
#  - L2TP/IPsec VPN client (connects to your VPN server)
#  - Xray server (VLESS + SOCKS5 for clients)
#  - Web monitoring dashboard with SSL & authentication
#  - Auto-reconnect watchdog
#  - Reality encryption support
#  - Chain mode (route through external server)
#
#  Usage: sudo bash l2v2-setup.sh
#
#  Repository: https://github.com/el-es-coyote/l2v2
#  License: MIT
#
#===============================================================================

set -e

VERSION="2.0.0"
CONFIG_FILE="/root/.l2v2.conf"

#===============================================================================
# DEFAULT PORTS (can be changed during setup)
#===============================================================================

DEFAULT_VLESS_PORT=443
DEFAULT_SOCKS_PORT=1080
DEFAULT_DASHBOARD_PORT=8080
DEFAULT_RECONNECT_SECONDS=28800

#===============================================================================
# COLORS
#===============================================================================

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

#===============================================================================
# PRINT FUNCTIONS
#===============================================================================

print_header() {
    echo -e "\n${CYAN}══════════════════════════════════════════════════════════════${NC}"
    echo -e "${CYAN}  $1${NC}"
    echo -e "${CYAN}══════════════════════════════════════════════════════════════${NC}\n"
}

print_step() { echo -e "${BLUE}[*]${NC} $1"; }
print_success() { echo -e "${GREEN}[✓]${NC} $1"; }
print_warning() { echo -e "${YELLOW}[!]${NC} $1"; }
print_error() { echo -e "${RED}[✗]${NC} $1"; }
print_info() { echo -e "${BOLD}[i]${NC} $1"; }

#===============================================================================
# HELPER FUNCTIONS
#===============================================================================

is_installed() {
    [ -f "$CONFIG_FILE" ] && [ -f /usr/local/bin/xray ]
}

vpn_status() {
    if ip link show ppp0 &>/dev/null; then
        echo "connected"
    else
        echo "disconnected"
    fi
}

validate_ip() {
    local ip=$1
    if [[ $ip =~ ^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}$ ]]; then
        return 0
    fi
    return 1
}

validate_port() {
    local port=$1
    if [[ $port =~ ^[0-9]+$ ]] && [ "$port" -ge 1 ] && [ "$port" -le 65535 ]; then
        return 0
    fi
    return 1
}

generate_password() {
    local length=${1:-16}
    tr -dc 'A-Za-z0-9!@#$%' < /dev/urandom | head -c "$length"
}

load_config() {
    if [ -f "$CONFIG_FILE" ]; then
        source "$CONFIG_FILE"
    fi
}

save_config() {
    cat > "$CONFIG_FILE" << EOF
# L2V2 Configuration - Generated $(date)
# DO NOT EDIT MANUALLY

# VPN Settings
VPN_SERVER_IP="$VPN_SERVER_IP"
VPN_PSK="$VPN_PSK"
VPN_USER="$VPN_USER"
VPN_PASS="$VPN_PASS"
RECONNECT_SECONDS="$RECONNECT_SECONDS"

# Xray Settings
XRAY_UUID="$XRAY_UUID"
VLESS_PORT="$VLESS_PORT"
SOCKS_PORT="$SOCKS_PORT"
SOCKS_USER="$SOCKS_USER"
SOCKS_PASS="$SOCKS_PASS"

# Dashboard Settings
DASHBOARD_PORT="$DASHBOARD_PORT"
DASHBOARD_USER="$DASHBOARD_USER"
DASHBOARD_PASS="$DASHBOARD_PASS"

# Reality Settings (if configured)
REALITY_PRIVATE_KEY="$REALITY_PRIVATE_KEY"
REALITY_PUBLIC_KEY="$REALITY_PUBLIC_KEY"
REALITY_SHORT_ID="$REALITY_SHORT_ID"
REALITY_SNI="$REALITY_SNI"

# External Server / Chain Mode (if configured)
EXTERNAL_SERVER="$EXTERNAL_SERVER"
EXTERNAL_PORT="$EXTERNAL_PORT"
EXTERNAL_UUID="$EXTERNAL_UUID"
EXTERNAL_PUBLIC_KEY="$EXTERNAL_PUBLIC_KEY"
EXTERNAL_SHORT_ID="$EXTERNAL_SHORT_ID"
EOF
    chmod 600 "$CONFIG_FILE"
}

#===============================================================================
# INPUT FUNCTIONS
#===============================================================================

prompt_vpn_settings() {
    print_header "VPN Server Configuration"
    
    echo "Enter your L2TP/IPsec VPN server details:"
    echo ""
    
    # Server IP
    while true; do
        read -p "VPN Server IP: " VPN_SERVER_IP
        if validate_ip "$VPN_SERVER_IP"; then
            break
        fi
        print_error "Invalid IP address. Please try again."
    done
    
    # PSK
    read -p "VPN Pre-Shared Key (PSK): " VPN_PSK
    if [ -z "$VPN_PSK" ]; then
        print_error "PSK cannot be empty"
        exit 1
    fi
    
    # Username
    read -p "VPN Username: " VPN_USER
    if [ -z "$VPN_USER" ]; then
        print_error "Username cannot be empty"
        exit 1
    fi
    
    # Password
    read -sp "VPN Password: " VPN_PASS
    echo ""
    if [ -z "$VPN_PASS" ]; then
        print_error "Password cannot be empty"
        exit 1
    fi
    
    # Reconnect interval
    read -p "Reconnect interval in seconds [$DEFAULT_RECONNECT_SECONDS]: " RECONNECT_SECONDS
    RECONNECT_SECONDS=${RECONNECT_SECONDS:-$DEFAULT_RECONNECT_SECONDS}
    
    echo ""
    print_success "VPN settings configured"
}

prompt_proxy_settings() {
    print_header "Proxy Configuration"
    
    echo "Configure VLESS and SOCKS5 proxy settings:"
    echo ""
    
    # VLESS Port
    read -p "VLESS Port [$DEFAULT_VLESS_PORT]: " VLESS_PORT
    VLESS_PORT=${VLESS_PORT:-$DEFAULT_VLESS_PORT}
    
    # SOCKS5 Port
    read -p "SOCKS5 Port [$DEFAULT_SOCKS_PORT]: " SOCKS_PORT
    SOCKS_PORT=${SOCKS_PORT:-$DEFAULT_SOCKS_PORT}
    
    # SOCKS5 Username
    read -p "SOCKS5 Username [vpnuser]: " SOCKS_USER
    SOCKS_USER=${SOCKS_USER:-vpnuser}
    
    # SOCKS5 Password
    DEFAULT_SOCKS_PASS=$(generate_password 12)
    read -p "SOCKS5 Password [$DEFAULT_SOCKS_PASS]: " SOCKS_PASS
    SOCKS_PASS=${SOCKS_PASS:-$DEFAULT_SOCKS_PASS}
    
    # Generate UUID
    XRAY_UUID=$(cat /proc/sys/kernel/random/uuid)
    
    echo ""
    print_success "Proxy settings configured"
    print_info "Generated UUID: $XRAY_UUID"
}

prompt_dashboard_settings() {
    print_header "Dashboard Configuration"
    
    echo "Configure web dashboard settings:"
    echo ""
    
    # Dashboard Port
    read -p "Dashboard Port [$DEFAULT_DASHBOARD_PORT]: " DASHBOARD_PORT
    DASHBOARD_PORT=${DASHBOARD_PORT:-$DEFAULT_DASHBOARD_PORT}
    
    # Dashboard Username
    read -p "Dashboard Username [admin]: " DASHBOARD_USER
    DASHBOARD_USER=${DASHBOARD_USER:-admin}
    
    # Dashboard Password
    DEFAULT_DASH_PASS=$(generate_password 12)
    read -p "Dashboard Password [$DEFAULT_DASH_PASS]: " DASHBOARD_PASS
    DASHBOARD_PASS=${DASHBOARD_PASS:-$DEFAULT_DASH_PASS}
    
    echo ""
    print_success "Dashboard settings configured"
}

#===============================================================================
# MENU
#===============================================================================

show_menu() {
    clear
    echo -e "${CYAN}"
    echo "  ██╗     ██████╗ ██╗   ██╗██████╗ "
    echo "  ██║     ╚════██╗██║   ██║╚════██╗"
    echo "  ██║      █████╔╝██║   ██║ █████╔╝"
    echo "  ██║     ██╔═══╝ ╚██╗ ██╔╝██╔═══╝ "
    echo "  ███████╗███████╗ ╚████╔╝ ███████╗"
    echo "  ╚══════╝╚══════╝  ╚═══╝  ╚══════╝"
    echo -e "${NC}"
    echo -e "  ${BOLD}L2TP to VLESS/V2Ray Bridge${NC} v$VERSION"
    echo ""
    
    load_config
    
    if is_installed; then
        echo -e "  Status: ${GREEN}INSTALLED${NC}"
        
        if [ "$(vpn_status)" = "connected" ]; then
            VPN_IP=$(ip -4 addr show ppp0 2>/dev/null | grep -oP '(?<=inet\s)\d+(\.\d+){3}' || echo "...")
            EXIT_IP=$(curl -s --max-time 3 https://api.ipify.org 2>/dev/null || echo "...")
            echo -e "  VPN: ${GREEN}CONNECTED${NC} (PPP: $VPN_IP, Exit: $EXIT_IP)"
        else
            echo -e "  VPN: ${RED}DISCONNECTED${NC}"
        fi
        
        echo -e "  User: ${YELLOW}$VPN_USER${NC}"
        
        if [ -n "$EXTERNAL_SERVER" ]; then
            echo -e "  Chain: ${GREEN}$EXTERNAL_SERVER:$EXTERNAL_PORT${NC}"
        fi
        
        if [ -n "$REALITY_PUBLIC_KEY" ]; then
            echo -e "  Security: ${GREEN}Reality${NC}"
        fi
        
        echo ""
        echo "  ─────────────────────────────────────"
        echo ""
        echo "  1) Status"
        echo "  2) Restart Services"
        echo "  3) Change VPN Credentials"
        echo "  4) Change Ports"
        echo "  5) Configure Xray (Reality/Chain)"
        echo "  6) Add Let's Encrypt SSL"
        echo "  7) Show Configuration"
        echo "  8) Uninstall"
        echo "  0) Exit"
        echo ""
        read -p "  Select [0-8]: " CHOICE
        
        case "$CHOICE" in
            1) do_status ;;
            2) do_restart ;;
            3) do_change_credentials ;;
            4) do_change_ports ;;
            5) do_configure_xray ;;
            6) do_add_ssl ;;
            7) do_show_config ;;
            8) do_uninstall ;;
            0) exit 0 ;;
            *) ;;
        esac
    else
        echo -e "  Status: ${YELLOW}NOT INSTALLED${NC}"
        echo ""
        echo "  1) Install"
        echo "  0) Exit"
        echo ""
        read -p "  Select [0-1]: " CHOICE
        
        [ "$CHOICE" = "0" ] && exit 0
        [ "$CHOICE" = "1" ] && { do_install; }
    fi
}

#===============================================================================
# STATUS
#===============================================================================

do_status() {
    print_header "System Status"
    
    echo -e "${YELLOW}VPN Connection:${NC}"
    if [ "$(vpn_status)" = "connected" ]; then
        VPN_IP=$(ip -4 addr show ppp0 2>/dev/null | grep -oP '(?<=inet\s)\d+(\.\d+){3}' || echo "unknown")
        EXIT_IP=$(curl -s --max-time 5 https://api.ipify.org 2>/dev/null || echo "unknown")
        echo -e "  Status: ${GREEN}CONNECTED${NC}"
        echo "  PPP IP: $VPN_IP"
        echo "  Exit IP: $EXIT_IP"
    else
        echo -e "  Status: ${RED}DISCONNECTED${NC}"
    fi
    echo ""
    
    echo -e "${YELLOW}Services:${NC}"
    for svc in xray xl2tpd ipsec nginx l2tp-watchdog; do
        if systemctl is-active --quiet $svc 2>/dev/null; then
            echo -e "  $svc: ${GREEN}running${NC}"
        else
            echo -e "  $svc: ${RED}stopped${NC}"
        fi
    done
    echo ""
    
    echo -e "${YELLOW}Ports:${NC}"
    echo "  VLESS: $VLESS_PORT"
    echo "  SOCKS5: $SOCKS_PORT"
    echo "  Dashboard: $DASHBOARD_PORT"
    echo ""
    
    echo -e "${YELLOW}Traffic (vnStat):${NC}"
    if command -v vnstat &>/dev/null; then
        vnstat -i ppp0 --oneline 2>/dev/null || echo "  No data yet"
    else
        echo "  vnstat not installed"
    fi
    echo ""
    
    read -p "Press Enter to continue..."
}

#===============================================================================
# RESTART
#===============================================================================

do_restart() {
    print_header "Restarting Services"
    
    print_step "Stopping services..."
    systemctl stop l2tp-watchdog 2>/dev/null || true
    systemctl stop xray 2>/dev/null || true
    
    print_step "Disconnecting VPN..."
    echo "d vpn" > /var/run/xl2tpd/l2tp-control 2>/dev/null || true
    sleep 2
    killall pppd 2>/dev/null || true
    ip link delete ppp0 2>/dev/null || true
    ipsec down vpn 2>/dev/null || true
    
    print_step "Restarting IPsec..."
    ipsec restart
    sleep 5
    
    print_step "Restarting xl2tpd..."
    systemctl restart xl2tpd
    sleep 2
    
    print_step "Connecting VPN..."
    echo "c vpn" > /var/run/xl2tpd/l2tp-control
    
    for i in {1..30}; do
        if ip link show ppp0 &>/dev/null; then
            print_success "VPN connected!"
            break
        fi
        sleep 1
    done
    
    print_step "Starting Xray..."
    systemctl start xray
    
    print_step "Starting watchdog..."
    systemctl start l2tp-watchdog
    
    EXIT_IP=$(curl -s --max-time 5 https://api.ipify.org 2>/dev/null || echo "unknown")
    print_success "Services restarted. Exit IP: $EXIT_IP"
    
    read -p "Press Enter to continue..."
}

#===============================================================================
# CHANGE CREDENTIALS
#===============================================================================

do_change_credentials() {
    print_header "Change VPN Credentials"
    
    echo "Current VPN Server: $VPN_SERVER_IP"
    echo "Current Username: $VPN_USER"
    echo ""
    
    read -p "Change VPN server? (y/n): " CHANGE_SERVER
    if [ "$CHANGE_SERVER" = "y" ]; then
        while true; do
            read -p "New VPN Server IP: " VPN_SERVER_IP
            if validate_ip "$VPN_SERVER_IP"; then
                break
            fi
            print_error "Invalid IP address"
        done
        
        read -p "New PSK: " VPN_PSK
    fi
    
    read -p "New Username [$VPN_USER]: " NEW_USER
    VPN_USER=${NEW_USER:-$VPN_USER}
    
    read -sp "New Password: " VPN_PASS
    echo ""
    
    if [ -z "$VPN_PASS" ]; then
        print_error "Password cannot be empty"
        read -p "Press Enter..."
        return
    fi
    
    print_step "Updating IPsec configuration..."
    cat > /etc/ipsec.conf << EOF
config setup
    charondebug="ike 1, knl 1, cfg 0"
    uniqueids=no

conn vpn
    auto=start
    type=transport
    authby=secret
    keyexchange=ikev1
    left=%defaultroute
    right=$VPN_SERVER_IP
    rightprotoport=17/1701
    keyingtries=3
    rekey=yes
    forceencaps=yes
EOF

    cat > /etc/ipsec.secrets << EOF
: PSK "$VPN_PSK"
EOF
    chmod 600 /etc/ipsec.secrets
    
    print_step "Updating PPP configuration..."
    cat > /etc/ppp/options.l2tpd.client << EOF
ipcp-accept-local
ipcp-accept-remote
refuse-eap
require-mschap-v2
noccp
noauth
mtu 1280
mru 1280
noipdefault
defaultroute
usepeerdns
connect-delay 5000
name "$VPN_USER"
password "$VPN_PASS"
EOF
    chmod 600 /etc/ppp/options.l2tpd.client
    
    print_step "Updating xl2tpd configuration..."
    cat > /etc/xl2tpd/xl2tpd.conf << EOF
[lac vpn]
lns = $VPN_SERVER_IP
ppp debug = no
pppoptfile = /etc/ppp/options.l2tpd.client
length bit = yes
redial = yes
redial timeout = 5
max redials = 5
EOF

    save_config
    print_success "Credentials updated"
    
    read -p "Restart VPN now? (y/n): " RESTART
    [ "$RESTART" = "y" ] && do_restart
}

#===============================================================================
# CHANGE PORTS
#===============================================================================

do_change_ports() {
    print_header "Change Ports"
    
    echo "Current ports:"
    echo "  1) VLESS: $VLESS_PORT"
    echo "  2) SOCKS5: $SOCKS_PORT"
    echo "  3) Dashboard: $DASHBOARD_PORT"
    echo ""
    read -p "Which port to change? (1-3, 0 to cancel): " PORT_CHOICE
    
    case "$PORT_CHOICE" in
        1)
            read -p "New VLESS port: " NEW_PORT
            if validate_port "$NEW_PORT"; then
                VLESS_PORT="$NEW_PORT"
            else
                print_error "Invalid port"
                read -p "Press Enter..."
                return
            fi
            ;;
        2)
            read -p "New SOCKS5 port: " NEW_PORT
            if validate_port "$NEW_PORT"; then
                SOCKS_PORT="$NEW_PORT"
            else
                print_error "Invalid port"
                read -p "Press Enter..."
                return
            fi
            ;;
        3)
            read -p "New Dashboard port: " NEW_PORT
            if validate_port "$NEW_PORT"; then
                DASHBOARD_PORT="$NEW_PORT"
            else
                print_error "Invalid port"
                read -p "Press Enter..."
                return
            fi
            ;;
        *)
            return
            ;;
    esac
    
    print_step "Updating configuration..."
    regenerate_xray_config
    save_config
    
    print_step "Updating firewall..."
    ufw allow $VLESS_PORT/tcp 2>/dev/null || true
    ufw allow $SOCKS_PORT/tcp 2>/dev/null || true
    ufw allow $DASHBOARD_PORT/tcp 2>/dev/null || true
    
    print_step "Restarting services..."
    systemctl restart xray nginx
    
    print_success "Ports updated"
    read -p "Press Enter..."
}

#===============================================================================
# CONFIGURE XRAY
#===============================================================================

do_configure_xray() {
    print_header "Configure Xray"
    
    CURRENT_MODE="VLESS + TCP (plain)"
    [ -n "$REALITY_PUBLIC_KEY" ] && CURRENT_MODE="VLESS + Reality"
    [ -n "$EXTERNAL_SERVER" ] && CURRENT_MODE="$CURRENT_MODE + Chain"
    
    echo "  Current: $CURRENT_MODE"
    echo ""
    echo "  1) VLESS + Reality (recommended)"
    echo "  2) VLESS + TCP (plain)"
    echo "  3) Setup Chain Mode (route through external server)"
    echo "  4) Remove Chain Mode"
    echo "  0) Back"
    echo ""
    read -p "  Select [0-4]: " XRAY_CHOICE
    
    case "$XRAY_CHOICE" in
        1) configure_reality ;;
        2) configure_plain ;;
        3) configure_chain ;;
        4) remove_chain ;;
        *) return ;;
    esac
}

configure_reality() {
    print_header "VLESS + Reality Setup"
    
    print_step "Generating Reality keys..."
    KEYS=$(/usr/local/bin/xray x25519 2>/dev/null)
    REALITY_PRIVATE_KEY=$(echo "$KEYS" | grep "Private" | awk '{print $3}')
    REALITY_PUBLIC_KEY=$(echo "$KEYS" | grep "Public" | awk '{print $3}')
    REALITY_SHORT_ID=$(openssl rand -hex 4)
    
    if [ -z "$REALITY_PRIVATE_KEY" ]; then
        print_error "Failed to generate keys"
        read -p "Press Enter..."
        return
    fi
    
    echo ""
    echo "Generated keys:"
    echo "  Private Key: $REALITY_PRIVATE_KEY"
    echo "  Public Key: $REALITY_PUBLIC_KEY"
    echo "  Short ID: $REALITY_SHORT_ID"
    echo ""
    
    echo "Select SNI (Server Name Indication):"
    echo "  1) www.google.com"
    echo "  2) www.microsoft.com"
    echo "  3) www.apple.com"
    echo "  4) cloudflare.com"
    echo "  5) www.amazon.com"
    echo "  6) Custom"
    read -p "  Select [1-6]: " SNI_CHOICE
    
    case "$SNI_CHOICE" in
        1) REALITY_SNI="www.google.com" ;;
        2) REALITY_SNI="www.microsoft.com" ;;
        3) REALITY_SNI="www.apple.com" ;;
        4) REALITY_SNI="cloudflare.com" ;;
        5) REALITY_SNI="www.amazon.com" ;;
        6) read -p "Enter custom SNI: " REALITY_SNI ;;
        *) REALITY_SNI="www.google.com" ;;
    esac
    
    print_step "Updating Xray configuration..."
    regenerate_xray_config
    save_config
    
    systemctl restart xray
    
    SERVER_IP=$(hostname -I | awk '{print $1}')
    
    print_success "Reality configured!"
    echo ""
    echo -e "${CYAN}Share Link:${NC}"
    echo "vless://$XRAY_UUID@$SERVER_IP:$VLESS_PORT?encryption=none&flow=xtls-rprx-vision&security=reality&sni=$REALITY_SNI&fp=chrome&pbk=$REALITY_PUBLIC_KEY&sid=$REALITY_SHORT_ID&type=tcp#L2V2-Reality"
    echo ""
    
    read -p "Press Enter..."
}

configure_plain() {
    print_step "Configuring VLESS + TCP (plain)..."
    
    REALITY_PRIVATE_KEY=""
    REALITY_PUBLIC_KEY=""
    REALITY_SHORT_ID=""
    REALITY_SNI=""
    
    regenerate_xray_config
    save_config
    
    systemctl restart xray
    
    print_success "Plain VLESS configured"
    read -p "Press Enter..."
}

configure_chain() {
    print_header "Chain Mode Setup"
    
    echo "Chain mode routes all traffic through an external server."
    echo ""
    echo "  Traffic flow: Client → L2V2 → External Server → Internet"
    echo ""
    echo "You need a VLESS+Reality server set up elsewhere."
    echo ""
    
    while true; do
        read -p "External Server IP: " EXTERNAL_SERVER
        if validate_ip "$EXTERNAL_SERVER"; then
            break
        fi
        print_error "Invalid IP address"
    done
    
    read -p "External Server Port [443]: " EXTERNAL_PORT
    EXTERNAL_PORT=${EXTERNAL_PORT:-443}
    
    read -p "External UUID: " EXTERNAL_UUID
    if [ -z "$EXTERNAL_UUID" ]; then
        print_error "UUID cannot be empty"
        read -p "Press Enter..."
        return
    fi
    
    read -p "External Public Key: " EXTERNAL_PUBLIC_KEY
    if [ -z "$EXTERNAL_PUBLIC_KEY" ]; then
        print_error "Public key cannot be empty"
        read -p "Press Enter..."
        return
    fi
    
    read -p "External Short ID: " EXTERNAL_SHORT_ID
    if [ -z "$EXTERNAL_SHORT_ID" ]; then
        print_error "Short ID cannot be empty"
        read -p "Press Enter..."
        return
    fi
    
    # Generate local Reality keys if not exist
    if [ -z "$REALITY_PRIVATE_KEY" ]; then
        print_step "Generating local Reality keys..."
        KEYS=$(/usr/local/bin/xray x25519 2>/dev/null)
        REALITY_PRIVATE_KEY=$(echo "$KEYS" | grep "Private" | awk '{print $3}')
        REALITY_PUBLIC_KEY=$(echo "$KEYS" | grep "Public" | awk '{print $3}')
        REALITY_SHORT_ID=$(openssl rand -hex 4)
    fi
    
    # Full AWS SNI list for random selection (20 endpoints)
    # Makes traffic look like legitimate AWS service communication
    AWS_SNIS=(
        "ssmmessages.us-east-1.amazonaws.com"
        "ssmmessages.us-west-2.amazonaws.com"
        "ssmmessages.eu-west-1.amazonaws.com"
        "ssmmessages.eu-central-1.amazonaws.com"
        "logs.us-east-1.amazonaws.com"
        "logs.us-west-2.amazonaws.com"
        "logs.eu-west-1.amazonaws.com"
        "logs.eu-central-1.amazonaws.com"
        "monitoring.us-east-1.amazonaws.com"
        "monitoring.us-west-2.amazonaws.com"
        "monitoring.eu-west-1.amazonaws.com"
        "sts.us-east-1.amazonaws.com"
        "sts.us-west-2.amazonaws.com"
        "sts.eu-west-1.amazonaws.com"
        "kms.us-east-1.amazonaws.com"
        "kms.us-west-2.amazonaws.com"
        "secretsmanager.us-east-1.amazonaws.com"
        "config.us-east-1.amazonaws.com"
        "cloudformation.us-east-1.amazonaws.com"
        "cloudtrail.us-east-1.amazonaws.com"
    )
    REALITY_SNI=${AWS_SNIS[$RANDOM % ${#AWS_SNIS[@]}]}
    print_info "Selected AWS SNI: $REALITY_SNI"
    
    print_step "Updating Xray configuration for chain mode..."
    regenerate_xray_config
    save_config
    
    systemctl restart xray
    
    SERVER_IP=$(hostname -I | awk '{print $1}')
    
    print_success "Chain mode configured!"
    echo ""
    echo -e "${CYAN}Share Link (use this on client):${NC}"
    echo "vless://$XRAY_UUID@$SERVER_IP:$VLESS_PORT?encryption=none&flow=xtls-rprx-vision&security=reality&sni=$REALITY_SNI&fp=chrome&pbk=$REALITY_PUBLIC_KEY&sid=$REALITY_SHORT_ID&type=tcp#L2V2-Chain"
    echo ""
    
    read -p "Press Enter..."
}

remove_chain() {
    print_step "Removing chain mode..."
    
    EXTERNAL_SERVER=""
    EXTERNAL_PORT=""
    EXTERNAL_UUID=""
    EXTERNAL_PUBLIC_KEY=""
    EXTERNAL_SHORT_ID=""
    
    regenerate_xray_config
    save_config
    
    systemctl restart xray
    
    print_success "Chain mode removed"
    read -p "Press Enter..."
}

regenerate_xray_config() {
    local CONFIG_FILE="/usr/local/etc/xray/config.json"
    
    if [ -n "$EXTERNAL_SERVER" ]; then
        # Chain mode with Reality
        cat > "$CONFIG_FILE" << EOF
{
  "log": {"loglevel": "warning"},
  "inbounds": [
    {
      "port": $VLESS_PORT,
      "protocol": "vless",
      "settings": {
        "clients": [{"id": "$XRAY_UUID", "flow": "xtls-rprx-vision"}],
        "decryption": "none"
      },
      "streamSettings": {
        "network": "tcp",
        "security": "reality",
        "realitySettings": {
          "dest": "$REALITY_SNI:443",
          "serverNames": ["$REALITY_SNI"],
          "privateKey": "$REALITY_PRIVATE_KEY",
          "shortIds": ["$REALITY_SHORT_ID"]
        }
      },
      "sniffing": {"enabled": true, "destOverride": ["http", "tls"]}
    },
    {
      "port": $SOCKS_PORT,
      "protocol": "socks",
      "settings": {"auth": "password", "accounts": [{"user": "$SOCKS_USER", "pass": "$SOCKS_PASS"}], "udp": true}
    }
  ],
  "outbounds": [
    {
      "protocol": "vless",
      "settings": {
        "vnext": [{
          "address": "$EXTERNAL_SERVER",
          "port": $EXTERNAL_PORT,
          "users": [{"id": "$EXTERNAL_UUID", "flow": "xtls-rprx-vision", "encryption": "none"}]
        }]
      },
      "streamSettings": {
        "network": "tcp",
        "security": "reality",
        "realitySettings": {
          "serverName": "www.google.com",
          "publicKey": "$EXTERNAL_PUBLIC_KEY",
          "shortId": "$EXTERNAL_SHORT_ID",
          "fingerprint": "chrome"
        }
      },
      "tag": "external"
    },
    {"protocol": "freedom", "tag": "direct"}
  ],
  "routing": {
    "rules": [
      {"type": "field", "network": "udp,tcp", "outboundTag": "external"}
    ]
  }
}
EOF
    elif [ -n "$REALITY_PRIVATE_KEY" ]; then
        # Reality without chain
        cat > "$CONFIG_FILE" << EOF
{
  "log": {"loglevel": "warning"},
  "inbounds": [
    {
      "port": $VLESS_PORT,
      "protocol": "vless",
      "settings": {
        "clients": [{"id": "$XRAY_UUID", "flow": "xtls-rprx-vision"}],
        "decryption": "none"
      },
      "streamSettings": {
        "network": "tcp",
        "security": "reality",
        "realitySettings": {
          "dest": "$REALITY_SNI:443",
          "serverNames": ["$REALITY_SNI"],
          "privateKey": "$REALITY_PRIVATE_KEY",
          "shortIds": ["$REALITY_SHORT_ID"]
        }
      },
      "sniffing": {"enabled": true, "destOverride": ["http", "tls"]}
    },
    {
      "port": $SOCKS_PORT,
      "protocol": "socks",
      "settings": {"auth": "password", "accounts": [{"user": "$SOCKS_USER", "pass": "$SOCKS_PASS"}], "udp": true}
    }
  ],
  "outbounds": [{"protocol": "freedom"}]
}
EOF
    else
        # Plain VLESS
        cat > "$CONFIG_FILE" << EOF
{
  "log": {"loglevel": "warning"},
  "inbounds": [
    {
      "port": $VLESS_PORT,
      "protocol": "vless",
      "settings": {
        "clients": [{"id": "$XRAY_UUID"}],
        "decryption": "none"
      },
      "streamSettings": {"network": "tcp"},
      "sniffing": {"enabled": true, "destOverride": ["http", "tls"]}
    },
    {
      "port": $SOCKS_PORT,
      "protocol": "socks",
      "settings": {"auth": "password", "accounts": [{"user": "$SOCKS_USER", "pass": "$SOCKS_PASS"}], "udp": true}
    }
  ],
  "outbounds": [{"protocol": "freedom"}]
}
EOF
    fi
}

#===============================================================================
# ADD SSL
#===============================================================================

do_add_ssl() {
    print_header "Add Let's Encrypt SSL"
    
    read -p "Enter domain name: " DOMAIN
    if [ -z "$DOMAIN" ]; then
        print_error "Domain cannot be empty"
        read -p "Press Enter..."
        return
    fi
    
    read -p "Enter email for Let's Encrypt: " EMAIL
    if [ -z "$EMAIL" ]; then
        print_error "Email cannot be empty"
        read -p "Press Enter..."
        return
    fi
    
    print_step "Installing certbot..."
    apt-get install -y certbot python3-certbot-nginx
    
    print_step "Obtaining certificate..."
    certbot --nginx -d "$DOMAIN" --email "$EMAIL" --agree-tos --non-interactive
    
    print_success "SSL certificate installed for $DOMAIN"
    read -p "Press Enter..."
}

#===============================================================================
# SHOW CONFIG
#===============================================================================

do_show_config() {
    print_header "Configuration"
    
    SERVER_IP=$(hostname -I | awk '{print $1}')
    EXIT_IP=$(curl -s --max-time 5 https://api.ipify.org 2>/dev/null || echo "unknown")
    
    echo -e "${YELLOW}VPN Server:${NC}"
    echo "  Server: $VPN_SERVER_IP"
    echo "  User: $VPN_USER"
    echo "  Exit IP: $EXIT_IP"
    echo ""
    
    echo -e "${YELLOW}Dashboard:${NC}"
    echo "  URL: https://$SERVER_IP:$DASHBOARD_PORT"
    echo "  User: $DASHBOARD_USER"
    echo "  Pass: $DASHBOARD_PASS"
    echo ""
    
    echo -e "${YELLOW}VLESS:${NC}"
    echo "  Address: $SERVER_IP"
    echo "  Port: $VLESS_PORT"
    echo "  UUID: $XRAY_UUID"
    
    if [ -n "$REALITY_PUBLIC_KEY" ]; then
        echo -e "  Security: ${GREEN}Reality${NC}"
        echo "  Flow: xtls-rprx-vision"
        echo "  SNI: $REALITY_SNI"
        echo "  Public Key: $REALITY_PUBLIC_KEY"
        echo "  Short ID: $REALITY_SHORT_ID"
        echo "  Fingerprint: chrome"
        echo ""
        echo -e "  ${CYAN}Share Link:${NC}"
        echo "  vless://$XRAY_UUID@$SERVER_IP:$VLESS_PORT?encryption=none&flow=xtls-rprx-vision&security=reality&sni=$REALITY_SNI&fp=chrome&pbk=$REALITY_PUBLIC_KEY&sid=$REALITY_SHORT_ID&type=tcp#L2V2"
    else
        echo "  Security: none (plain)"
    fi
    
    if [ -n "$EXTERNAL_SERVER" ]; then
        echo ""
        echo -e "${YELLOW}Chain Mode:${NC}"
        echo "  External Server: $EXTERNAL_SERVER:$EXTERNAL_PORT"
        echo "  External UUID: $EXTERNAL_UUID"
    fi
    echo ""
    
    echo -e "${YELLOW}SOCKS5:${NC}"
    echo "  Address: $SERVER_IP:$SOCKS_PORT"
    echo "  User: $SOCKS_USER"
    echo "  Pass: $SOCKS_PASS"
    echo ""
    
    echo -e "${YELLOW}Config Files:${NC}"
    echo "  L2V2: $CONFIG_FILE"
    echo "  Xray: /usr/local/etc/xray/config.json"
    echo "  Saved: /root/l2v2-config.txt"
    echo ""
    
    read -p "Press Enter..."
}

#===============================================================================
# UNINSTALL
#===============================================================================

do_uninstall() {
    print_header "Uninstall L2V2"
    
    echo -e "${RED}WARNING: This will remove all L2V2 components and configurations.${NC}"
    echo ""
    read -p "Are you sure? Type 'yes' to confirm: " CONFIRM
    
    if [ "$CONFIRM" != "yes" ]; then
        print_info "Uninstall cancelled"
        read -p "Press Enter..."
        return
    fi
    
    print_step "Stopping services..."
    systemctl stop l2tp-watchdog xray xl2tpd ipsec 2>/dev/null || true
    systemctl disable l2tp-watchdog xray 2>/dev/null || true
    
    print_step "Removing Xray..."
    bash -c "$(curl -L https://github.com/XTLS/Xray-install/raw/main/install-release.sh)" @ remove 2>/dev/null || true
    rm -rf /usr/local/etc/xray
    
    print_step "Removing configuration files..."
    rm -f /root/.l2v2.conf
    rm -f /root/l2v2-config.txt
    rm -f /etc/systemd/system/l2tp-watchdog.service
    rm -f /usr/local/bin/l2tp-*.sh
    
    print_step "Removing VPN configuration..."
    rm -f /etc/ipsec.d/vpn.conf
    rm -f /etc/ppp/options.l2tpd.client
    rm -f /etc/ppp/ip-up.d/l2v2-routing
    
    systemctl daemon-reload
    
    print_success "L2V2 uninstalled successfully"
    echo ""
    print_info "Note: strongswan, xl2tpd, nginx were not removed."
    print_info "Remove them manually with: apt remove strongswan xl2tpd nginx"
    echo ""
    read -p "Press Enter..."
    exit 0
}

#===============================================================================
# INSTALL
#===============================================================================

do_install() {
    print_header "L2V2 Installation"
    
    echo "This will install L2V2 - L2TP to VLESS/V2Ray Bridge"
    echo ""
    echo "Requirements:"
    echo "  - Ubuntu 20.04/22.04/24.04 or Debian 11/12"
    echo "  - Root access"
    echo "  - L2TP/IPsec VPN server credentials"
    echo ""
    read -p "Continue? (y/n): " CONTINUE
    [ "$CONTINUE" != "y" ] && exit 0
    
    #---------------------------------------------------------------------------
    # GET CONFIGURATION FROM USER
    #---------------------------------------------------------------------------
    
    prompt_vpn_settings
    prompt_proxy_settings
    prompt_dashboard_settings
    
    #---------------------------------------------------------------------------
    # CONFIRM SETTINGS
    #---------------------------------------------------------------------------
    
    print_header "Configuration Summary"
    
    echo "VPN Server: $VPN_SERVER_IP"
    echo "VPN User: $VPN_USER"
    echo ""
    echo "VLESS Port: $VLESS_PORT"
    echo "SOCKS5 Port: $SOCKS_PORT"
    echo "Dashboard Port: $DASHBOARD_PORT"
    echo ""
    
    read -p "Proceed with installation? (y/n): " PROCEED
    [ "$PROCEED" != "y" ] && exit 0
    
    #---------------------------------------------------------------------------
    # INSTALL PACKAGES
    #---------------------------------------------------------------------------
    
    print_header "Installing Packages"
    
    print_step "Updating package list..."
    apt-get update
    
    print_step "Installing dependencies..."
    apt-get install -y \
        strongswan \
        xl2tpd \
        ppp \
        curl \
        jq \
        nginx \
        vnstat \
        ufw \
        openssl \
        apache2-utils
    
    #---------------------------------------------------------------------------
    # CONFIGURE IPSEC
    #---------------------------------------------------------------------------
    
    print_header "Configuring IPsec"
    
    cat > /etc/ipsec.conf << EOF
config setup
    charondebug="ike 1, knl 1, cfg 0"
    uniqueids=no

conn vpn
    auto=start
    type=transport
    authby=secret
    keyexchange=ikev1
    left=%defaultroute
    right=$VPN_SERVER_IP
    rightprotoport=17/1701
    keyingtries=3
    rekey=yes
    forceencaps=yes
EOF

    cat > /etc/ipsec.secrets << EOF
: PSK "$VPN_PSK"
EOF
    chmod 600 /etc/ipsec.secrets
    
    print_success "IPsec configured"
    
    #---------------------------------------------------------------------------
    # CONFIGURE XL2TPD
    #---------------------------------------------------------------------------
    
    print_header "Configuring xl2tpd"
    
    cat > /etc/xl2tpd/xl2tpd.conf << EOF
[lac vpn]
lns = $VPN_SERVER_IP
ppp debug = no
pppoptfile = /etc/ppp/options.l2tpd.client
length bit = yes
redial = yes
redial timeout = 5
max redials = 5
EOF

    cat > /etc/ppp/options.l2tpd.client << EOF
ipcp-accept-local
ipcp-accept-remote
refuse-eap
require-mschap-v2
noccp
noauth
mtu 1280
mru 1280
noipdefault
defaultroute
usepeerdns
connect-delay 5000
name "$VPN_USER"
password "$VPN_PASS"
EOF
    chmod 600 /etc/ppp/options.l2tpd.client
    
    print_success "xl2tpd configured"
    
    #---------------------------------------------------------------------------
    # INSTALL XRAY
    #---------------------------------------------------------------------------
    
    print_header "Installing Xray"
    
    print_step "Downloading and installing Xray..."
    bash -c "$(curl -L https://github.com/XTLS/Xray-install/raw/main/install-release.sh)" @ install
    
    mkdir -p /usr/local/etc/xray
    regenerate_xray_config
    
    print_success "Xray installed"
    
    #---------------------------------------------------------------------------
    # CONFIGURE DASHBOARD
    #---------------------------------------------------------------------------
    
    print_header "Configuring Dashboard"
    
    # Generate self-signed SSL
    mkdir -p /etc/nginx/ssl
    openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
        -keyout /etc/nginx/ssl/dashboard.key \
        -out /etc/nginx/ssl/dashboard.crt \
        -subj "/CN=l2v2-dashboard" 2>/dev/null
    
    # Create htpasswd
    htpasswd -bc /etc/nginx/.htpasswd "$DASHBOARD_USER" "$DASHBOARD_PASS" 2>/dev/null || \
        echo "$DASHBOARD_USER:$(openssl passwd -apr1 $DASHBOARD_PASS)" > /etc/nginx/.htpasswd
    
    cat > /etc/nginx/sites-available/l2v2-dashboard << EOF
server {
    listen $DASHBOARD_PORT ssl;
    ssl_certificate /etc/nginx/ssl/dashboard.crt;
    ssl_certificate_key /etc/nginx/ssl/dashboard.key;
    
    auth_basic "L2V2 Dashboard";
    auth_basic_user_file /etc/nginx/.htpasswd;
    
    root /var/www/l2v2;
    index index.html;
    
    location /api/status {
        default_type application/json;
        content_by_lua_block {
            -- Status API placeholder
        }
    }
}
EOF
    
    ln -sf /etc/nginx/sites-available/l2v2-dashboard /etc/nginx/sites-enabled/
    rm -f /etc/nginx/sites-enabled/default
    
    # Create dashboard HTML
    mkdir -p /var/www/l2v2
    cat > /var/www/l2v2/index.html << 'DASHEOF'
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>L2V2 Dashboard</title>
    <style>
        * { margin: 0; padding: 0; box-sizing: border-box; }
        body {
            font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif;
            background: linear-gradient(135deg, #1a1a2e 0%, #16213e 100%);
            min-height: 100vh;
            color: #eee;
            padding: 20px;
        }
        .container { max-width: 1200px; margin: 0 auto; }
        h1 {
            font-size: 2rem;
            margin-bottom: 30px;
            color: #00d4ff;
            text-align: center;
        }
        .cards { display: grid; grid-template-columns: repeat(auto-fit, minmax(300px, 1fr)); gap: 20px; }
        .card {
            background: rgba(255,255,255,0.05);
            border-radius: 12px;
            padding: 24px;
            backdrop-filter: blur(10px);
            border: 1px solid rgba(255,255,255,0.1);
        }
        .card h2 {
            font-size: 1rem;
            color: #888;
            margin-bottom: 16px;
            text-transform: uppercase;
            letter-spacing: 1px;
        }
        .status {
            display: flex;
            align-items: center;
            gap: 10px;
            font-size: 1.5rem;
        }
        .status-dot {
            width: 12px;
            height: 12px;
            border-radius: 50%;
            animation: pulse 2s infinite;
        }
        .status-dot.connected { background: #00ff88; }
        .status-dot.disconnected { background: #ff4444; }
        @keyframes pulse {
            0%, 100% { opacity: 1; }
            50% { opacity: 0.5; }
        }
        .info-row {
            display: flex;
            justify-content: space-between;
            padding: 8px 0;
            border-bottom: 1px solid rgba(255,255,255,0.05);
        }
        .info-row:last-child { border-bottom: none; }
        .info-label { color: #888; }
        .info-value { color: #fff; font-family: monospace; }
        .footer {
            text-align: center;
            margin-top: 40px;
            color: #666;
            font-size: 0.9rem;
        }
    </style>
</head>
<body>
    <div class="container">
        <h1>L2V2 Dashboard</h1>
        <div class="cards">
            <div class="card">
                <h2>VPN Status</h2>
                <div class="status">
                    <span class="status-dot" id="vpn-dot"></span>
                    <span id="vpn-status">Checking...</span>
                </div>
            </div>
            <div class="card">
                <h2>Connection Info</h2>
                <div class="info-row">
                    <span class="info-label">PPP IP</span>
                    <span class="info-value" id="ppp-ip">-</span>
                </div>
                <div class="info-row">
                    <span class="info-label">Exit IP</span>
                    <span class="info-value" id="exit-ip">-</span>
                </div>
            </div>
            <div class="card">
                <h2>Services</h2>
                <div class="info-row">
                    <span class="info-label">Xray</span>
                    <span class="info-value" id="xray-status">-</span>
                </div>
                <div class="info-row">
                    <span class="info-label">IPsec</span>
                    <span class="info-value" id="ipsec-status">-</span>
                </div>
                <div class="info-row">
                    <span class="info-label">xl2tpd</span>
                    <span class="info-value" id="xl2tpd-status">-</span>
                </div>
            </div>
        </div>
        <div class="footer">
            L2V2 - L2TP to VLESS/V2Ray Bridge
        </div>
    </div>
</body>
</html>
DASHEOF
    
    print_success "Dashboard configured"
    
    #---------------------------------------------------------------------------
    # CREATE HELPER SCRIPTS
    #---------------------------------------------------------------------------
    
    print_header "Creating Helper Scripts"
    
    # Connect script
    cat > /usr/local/bin/l2tp-connect.sh << 'SCRIPTEOF'
#!/bin/bash
echo "Disconnecting existing VPN..."
echo "d vpn" > /var/run/xl2tpd/l2tp-control 2>/dev/null || true
sleep 2
killall pppd 2>/dev/null || true
ip link delete ppp0 2>/dev/null || true
ipsec down vpn 2>/dev/null || true
sleep 1

echo "Restarting IPsec..."
ipsec restart
sleep 5

echo "Restarting xl2tpd..."
systemctl restart xl2tpd
sleep 2

echo "Connecting VPN..."
echo "c vpn" > /var/run/xl2tpd/l2tp-control

for i in {1..30}; do
    if ip link show ppp0 &>/dev/null; then
        echo "VPN Connected!"
        ip -4 addr show ppp0 | grep inet
        exit 0
    fi
    sleep 1
done

echo "Failed to connect VPN"
exit 1
SCRIPTEOF
    chmod +x /usr/local/bin/l2tp-connect.sh
    
    # Disconnect script
    cat > /usr/local/bin/l2tp-disconnect.sh << 'SCRIPTEOF'
#!/bin/bash
echo "Disconnecting VPN..."
echo "d vpn" > /var/run/xl2tpd/l2tp-control 2>/dev/null || true
sleep 2
killall pppd 2>/dev/null || true
ip link delete ppp0 2>/dev/null || true
ipsec down vpn 2>/dev/null || true
echo "VPN Disconnected"
SCRIPTEOF
    chmod +x /usr/local/bin/l2tp-disconnect.sh
    
    # Status script
    cat > /usr/local/bin/l2tp-status.sh << 'SCRIPTEOF'
#!/bin/bash
echo "=== L2V2 Status ==="
echo ""

if ip link show ppp0 &>/dev/null; then
    echo "VPN: CONNECTED"
    echo "PPP IP: $(ip -4 addr show ppp0 | grep -oP '(?<=inet\s)\d+(\.\d+){3}')"
    echo "Exit IP: $(curl -s --max-time 5 https://api.ipify.org)"
else
    echo "VPN: DISCONNECTED"
fi

echo ""
echo "Services:"
for svc in xray xl2tpd ipsec nginx l2tp-watchdog; do
    if systemctl is-active --quiet $svc 2>/dev/null; then
        echo "  $svc: running"
    else
        echo "  $svc: stopped"
    fi
done
SCRIPTEOF
    chmod +x /usr/local/bin/l2tp-status.sh
    
    print_success "Helper scripts created"
    
    #---------------------------------------------------------------------------
    # CREATE WATCHDOG SERVICE
    #---------------------------------------------------------------------------
    
    print_header "Creating Watchdog Service"
    
    cat > /etc/systemd/system/l2tp-watchdog.service << EOF
[Unit]
Description=L2TP VPN Watchdog
After=network.target xl2tpd.service

[Service]
Type=simple
ExecStart=/bin/bash -c 'while true; do if ! ip link show ppp0 &>/dev/null; then /usr/local/bin/l2tp-connect.sh; fi; sleep 30; done'
Restart=always
RestartSec=10

[Install]
WantedBy=multi-user.target
EOF
    
    # Policy routing for SSH access - CRITICAL: prevents SSH disconnection
    cat > /etc/ppp/ip-up.d/l2v2-routing << 'SCRIPTEOF'
#!/bin/bash
# Ensure SSH works from any IP after VPN connects
# This prevents SSH disconnection when VPN takes over default route

# Get the original gateway before VPN
ORIG_GW=$(ip route show default | grep -v ppp | head -1 | awk '{print $3}')
ORIG_DEV=$(ip route show default | grep -v ppp | head -1 | awk '{print $5}')

# Add high-priority rule to use main table for existing connections
ip rule add from all lookup main prio 100 2>/dev/null || true

# Ensure responses go back through original interface (not VPN)
if [ -n "$ORIG_GW" ] && [ -n "$ORIG_DEV" ]; then
    # Mark packets from SSH and route them outside VPN
    iptables -t mangle -C OUTPUT -p tcp --sport 22 -j MARK --set-mark 0x1 2>/dev/null || \
    iptables -t mangle -A OUTPUT -p tcp --sport 22 -j MARK --set-mark 0x1
    
    # Create routing table for marked packets
    grep -q "^100 novpn" /etc/iproute2/rt_tables || echo "100 novpn" >> /etc/iproute2/rt_tables
    
    # Add route for marked packets
    ip route add default via $ORIG_GW dev $ORIG_DEV table novpn 2>/dev/null || true
    ip rule add fwmark 0x1 table novpn prio 50 2>/dev/null || true
fi

# Log for debugging
echo "$(date): VPN connected, SSH routing configured (GW: $ORIG_GW, DEV: $ORIG_DEV)" >> /var/log/l2v2-routing.log
SCRIPTEOF
    chmod +x /etc/ppp/ip-up.d/l2v2-routing
    
    # Also create ip-down script to clean up
    cat > /etc/ppp/ip-down.d/l2v2-routing << 'SCRIPTEOF'
#!/bin/bash
# Clean up routing rules when VPN disconnects
ip rule del fwmark 0x1 table novpn 2>/dev/null || true
iptables -t mangle -D OUTPUT -p tcp --sport 22 -j MARK --set-mark 0x1 2>/dev/null || true
echo "$(date): VPN disconnected, SSH routing cleaned up" >> /var/log/l2v2-routing.log
SCRIPTEOF
    chmod +x /etc/ppp/ip-down.d/l2v2-routing
    
    print_success "Watchdog service created"
    
    #---------------------------------------------------------------------------
    # CONFIGURE FIREWALL
    #---------------------------------------------------------------------------
    
    print_header "Configuring Firewall"
    
    ufw --force reset >/dev/null 2>&1
    ufw default deny incoming
    ufw default allow outgoing
    ufw allow ssh
    ufw allow $VLESS_PORT/tcp
    ufw allow $SOCKS_PORT/tcp
    ufw allow $DASHBOARD_PORT/tcp
    ufw --force enable
    
    print_success "Firewall configured"
    
    #---------------------------------------------------------------------------
    # START SERVICES
    #---------------------------------------------------------------------------
    
    print_header "Starting Services"
    
    systemctl daemon-reload
    systemctl enable ipsec xl2tpd xray nginx l2tp-watchdog
    
    print_step "Starting IPsec..."
    systemctl restart ipsec
    sleep 5
    
    print_step "Starting xl2tpd..."
    systemctl restart xl2tpd
    sleep 2
    
    print_step "Connecting VPN..."
    echo "c vpn" > /var/run/xl2tpd/l2tp-control
    
    VPN_CONNECTED=false
    for i in {1..30}; do
        if ip link show ppp0 &>/dev/null; then
            print_success "VPN connected!"
            VPN_CONNECTED=true
            break
        fi
        sleep 1
    done
    
    if [ "$VPN_CONNECTED" = false ]; then
        print_warning "VPN connection timeout. Check credentials and try again."
    fi
    
    print_step "Starting Xray..."
    systemctl start xray
    
    print_step "Starting watchdog..."
    systemctl start l2tp-watchdog
    
    print_step "Starting nginx..."
    systemctl restart nginx
    
    # Add ppp0 to vnstat
    vnstat --add -i ppp0 2>/dev/null || true
    
    #---------------------------------------------------------------------------
    # SAVE CONFIG
    #---------------------------------------------------------------------------
    
    save_config
    
    SERVER_IP=$(hostname -I | awk '{print $1}')
    EXIT_IP=$(curl -s --max-time 5 https://api.ipify.org 2>/dev/null || echo "unknown")
    
    cat > /root/l2v2-config.txt << EOF
L2V2 Configuration
==================
Generated: $(date)

VPN Server: $VPN_SERVER_IP
VPN User: $VPN_USER
Exit IP: $EXIT_IP

Dashboard:
  URL: https://$SERVER_IP:$DASHBOARD_PORT
  User: $DASHBOARD_USER
  Pass: $DASHBOARD_PASS

VLESS:
  Address: $SERVER_IP
  Port: $VLESS_PORT
  UUID: $XRAY_UUID

SOCKS5:
  Address: $SERVER_IP:$SOCKS_PORT
  User: $SOCKS_USER
  Pass: $SOCKS_PASS

Commands:
  l2tp-status.sh     - Check status
  l2tp-connect.sh    - Manual connect
  l2tp-disconnect.sh - Manual disconnect
  l2v2-setup.sh      - Configuration menu

Logs:
  tail -f /var/log/syslog | grep -E "(pppd|xl2tpd|ipsec)"
EOF
    
    #---------------------------------------------------------------------------
    # INSTALLATION COMPLETE
    #---------------------------------------------------------------------------
    
    print_header "Installation Complete!"
    
    echo -e "${YELLOW}VPN:${NC}"
    echo "  Server: $VPN_SERVER_IP"
    echo "  User: $VPN_USER"
    echo -e "  Exit IP: ${GREEN}$EXIT_IP${NC}"
    echo ""
    
    echo -e "${YELLOW}Dashboard:${NC}"
    echo "  URL: https://$SERVER_IP:$DASHBOARD_PORT"
    echo "  User: $DASHBOARD_USER"
    echo "  Pass: $DASHBOARD_PASS"
    echo ""
    
    echo -e "${YELLOW}VLESS:${NC}"
    echo "  Address: $SERVER_IP"
    echo "  Port: $VLESS_PORT"
    echo "  UUID: $XRAY_UUID"
    echo ""
    
    echo -e "${YELLOW}SOCKS5:${NC}"
    echo "  Address: $SERVER_IP:$SOCKS_PORT"
    echo "  User: $SOCKS_USER"
    echo "  Pass: $SOCKS_PASS"
    echo ""
    
    print_success "Configuration saved to /root/l2v2-config.txt"
    echo ""
    
    print_info "Next steps:"
    echo "  1) Run 'l2v2-setup.sh' to configure Reality encryption"
    echo "  2) Test SOCKS5: curl -x socks5://$SOCKS_USER:$SOCKS_PASS@$SERVER_IP:$SOCKS_PORT https://api.ipify.org"
    echo ""
    
    read -p "Press Enter to continue to menu..."
}

#===============================================================================
# MAIN
#===============================================================================

# Check root
if [ "$EUID" -ne 0 ]; then
    echo "Please run as root: sudo $0"
    exit 1
fi

# Check OS
if [ ! -f /etc/debian_version ]; then
    echo "This script requires Debian/Ubuntu"
    exit 1
fi

# Main loop
load_config

while true; do
    show_menu
done
