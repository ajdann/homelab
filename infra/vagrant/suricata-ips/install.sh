#!/usr/bin/env bash
set -euo pipefail

client_ip="${1:?client-side IPv4 address required}"
server_ip="${2:?server-side IPv4 address required}"

interface_for() {
    ip -o -4 addr show | awk -v address="$1/24" '$4 == address {print $2}'
}

client_interface="$(interface_for "$client_ip")"
server_interface="$(interface_for "$server_ip")"
if [[ ! "$client_interface" =~ ^[a-zA-Z0-9_.-]+$ ||
      ! "$server_interface" =~ ^[a-zA-Z0-9_.-]+$ ||
      "$client_interface" == "$server_interface" ]]; then
    echo "Expected separate configured interfaces for the two IPS networks." >&2
    exit 1
fi

# The packaged IDS and generic firewall units must not own this guest's packet path.
/usr/sbin/sysctl -w net.ipv4.ip_forward=0 net.ipv6.conf.all.forwarding=0
systemctl mask suricata.service nftables.service
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends nftables suricata
systemctl stop suricata.service nftables.service

install -d -m 0755 /etc/homelab-ips
cat > /etc/homelab-ips/forward.nft <<EOF
add table inet homelab_ips
delete table inet homelab_ips

table inet homelab_ips {
    chain input {
        type filter hook input priority filter; policy accept;
        iifname { "$client_interface", "$server_interface" } counter drop
    }

    chain forward {
        type filter hook forward priority filter; policy drop;
        iifname "$client_interface" oifname "$server_interface" \
            ip saddr ${client_ip%.*}.0/24 ip daddr ${server_ip%.*}.0/24 \
            tcp dport 8080 ct state { new, established } counter queue num 0
        iifname "$server_interface" oifname "$client_interface" \
            ip saddr ${server_ip%.*}.0/24 ip daddr ${client_ip%.*}.0/24 \
            tcp sport 8080 ct state established counter queue num 0
    }
}
EOF

cat > /etc/homelab-ips/lab.rules <<'EOF'
drop http any any -> any 8080 (msg:"Homelab IPS route check"; flow:established,to_server; http.uri; content:"/ips-deny"; bsize:9; sid:1000099; rev:1;)
EOF

cat > /etc/sysctl.d/90-homelab-ips.conf <<'EOF'
net.ipv4.ip_forward = 0
net.ipv6.conf.all.forwarding = 0
EOF

cat > /etc/systemd/system/homelab-suricata-ips.service <<'EOF'
[Unit]
Description=Suricata inline inspection for the isolated homelab segment
Wants=network-online.target
After=network-online.target

[Service]
Type=exec
ExecStartPre=/usr/bin/suricata -T -c /etc/suricata/suricata.yaml -S /etc/homelab-ips/lab.rules --set stream.inline=yes
ExecStartPre=/usr/sbin/nft --check --file /etc/homelab-ips/forward.nft
ExecStart=/usr/bin/suricata -c /etc/suricata/suricata.yaml -S /etc/homelab-ips/lab.rules --set stream.inline=yes -q 0
ExecStartPost=/usr/sbin/nft --file /etc/homelab-ips/forward.nft
ExecStartPost=/usr/sbin/sysctl -w net.ipv4.ip_forward=1
ExecStopPost=/usr/sbin/sysctl -w net.ipv4.ip_forward=0

[Install]
WantedBy=multi-user.target
EOF

/usr/bin/suricata -T -c /etc/suricata/suricata.yaml -S /etc/homelab-ips/lab.rules --set stream.inline=yes
/usr/sbin/nft --check --file /etc/homelab-ips/forward.nft
systemctl daemon-reload
systemctl enable homelab-suricata-ips.service
systemctl restart homelab-suricata-ips.service
