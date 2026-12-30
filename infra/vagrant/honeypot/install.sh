#!/usr/bin/env bash
set -euo pipefail

decoy_ip="${1:?decoy IPv4 address required}"
tester_ip="${2:?tester IPv4 address required}"
lab_interface="$(ip -o -4 addr show | awk -v address="$decoy_ip/24" '$4 == address {print $2}')"
if [[ ! "$lab_interface" =~ ^[a-zA-Z0-9_.-]+$ ]]; then
    echo "Expected exactly one interface with the configured decoy address." >&2
    exit 1
fi

# Build with outbound access only while the decoy is stopped.
if systemctl is-active --quiet cowrie-honeypot.service || [[ -e /etc/homelab-honeypot/activated ]]; then
    echo "Rebuild from a fresh VM before reconnecting a used decoy to NAT." >&2
    exit 1
fi

export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends python3-venv nftables jq
if ! id cowrie >/dev/null 2>&1; then
    useradd --system --home-dir /var/lib/cowrie --shell /usr/sbin/nologin --user-group cowrie
fi
install -d -m 0755 /opt/cowrie
install -d -o cowrie -g cowrie -m 0700 /var/lib/cowrie
install -d -m 0755 /etc/homelab-honeypot
python3 -m venv /opt/cowrie/venv
/opt/cowrie/venv/bin/pip install --disable-pip-version-check --no-cache-dir --only-binary=:all: \
    "cowrie @ https://files.pythonhosted.org/packages/4b/0b/1076a852d16d44b0ed2b1035fdf9c3966a723dbb039703da74bdf9bfa882/cowrie-3.1.13-py3-none-any.whl#sha256=9f5c50c8728eb7d4eefb4565e671959ef13d8199285f3666c727fd88cea20e46"

cd /var/lib/cowrie
if [[ ! -f etc/cowrie.cfg ]]; then
    runuser -u cowrie -- /opt/cowrie/venv/bin/cowrie init
fi
cat > etc/cowrie.cfg <<EOF
[honeypot]
hostname = decoy
backend = shell
ttylog = false

[ssh]
enabled = true
listen_endpoints = tcp:2222:interface=$decoy_ip
forwarding = false
forward_redirect = false
forward_tunnel = false

[telnet]
enabled = false

[output_jsonlog]
enabled = true
EOF
chown root:cowrie etc/cowrie.cfg
chmod 0640 etc/cowrie.cfg

cat > /etc/nftables.conf <<EOF
add table inet homelab_honeypot
delete table inet homelab_honeypot
table inet homelab_honeypot {
    chain input {
        type filter hook input priority filter; policy drop;
        iifname "lo" accept
        iifname "$lab_interface" ip saddr $tester_ip ip daddr $decoy_ip tcp dport 2222 ct state established accept
        iifname "$lab_interface" ip saddr $tester_ip ip daddr $decoy_ip tcp dport 2222 ct state new limit rate 12/minute burst 6 packets counter accept
    }
    chain output {
        type filter hook output priority filter; policy drop;
        oifname "lo" accept
        oifname "$lab_interface" ip saddr $decoy_ip ip daddr $tester_ip tcp sport 2222 ct state established accept
        counter
    }
    chain forward {
        type filter hook forward priority filter; policy drop;
    }
}
EOF
/usr/sbin/nft --check --file /etc/nftables.conf

cat > /etc/systemd/system/cowrie-honeypot.service <<'EOF'
[Unit]
Description=Private Cowrie SSH decoy
BindsTo=nftables.service
After=nftables.service network-online.target
ConditionPathExists=/etc/homelab-honeypot/activated

[Service]
Type=simple
User=cowrie
Group=cowrie
WorkingDirectory=/var/lib/cowrie
ExecStartPre=+/usr/sbin/nft list table inet homelab_honeypot
Environment=PATH=/opt/cowrie/venv/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
Environment=COWRIE_STDOUT=yes
ExecStart=/opt/cowrie/venv/bin/cowrie start
Restart=on-failure
RestartSec=5s
UMask=0077
NoNewPrivileges=yes
PrivateTmp=yes
ProtectHome=yes
ProtectSystem=strict
ReadWritePaths=/var/lib/cowrie
ReadOnlyPaths=/var/lib/cowrie/etc
MemoryMax=512M
EOF

# Lab-only event projection. The operator starts this unit manually after isolation checks.
cat > /etc/systemd/system/cowrie-events.service <<'EOF'
[Unit]
Description=Export selected Cowrie session events to COM2
BindsTo=cowrie-honeypot.service
After=cowrie-honeypot.service
ConditionPathExists=/etc/homelab-honeypot/activated
ConditionPathExists=/dev/ttyS1

[Service]
User=cowrie
Group=cowrie
ExecStart=/usr/local/bin/cowrie-events
StandardOutput=tty
TTYPath=/dev/ttyS1
StandardError=null
MemoryMax=64M
CPUQuota=10%
NoNewPrivileges=yes
ProtectSystem=strict
ProtectHome=yes
PrivateNetwork=yes
PrivateTmp=yes
EOF
cat > /usr/local/bin/cowrie-events <<'EOF'
#!/bin/bash
set -euo pipefail
tail -n0 -F /var/lib/cowrie/var/log/cowrie/cowrie.json |
    jq --unbuffered -Rr '
        fromjson? | objects |
        select((.session|type)=="string" and (.eventid|type)=="string") |
        select(.session | test("\\A[0-9a-f]{12,32}\\z")) |
        select(.eventid | test("\\Acowrie\\.(session\\.(connect|closed|file_download|file_upload)|login\\.(failed|success)|command\\.(input|failed))\\z")) |
        .session + " " + .eventid'
EOF
chmod 0755 /usr/local/bin/cowrie-events
systemctl daemon-reload
echo "Cowrie is installed and inactive. Shut down before entering isolated lab mode."
