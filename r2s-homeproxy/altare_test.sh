#!/bin/sh
# altare_test.sh - single-node end-to-end test of Altare-SG-CF from router
# Reads node fields from UCI (uuid never printed), runs throwaway
# sing-box on 127.0.0.1:16099, fetches real data through it.
S=00952188c8201896eb8d45a2cd23dffb
UUID=$(uci -q get homeproxy.$S.uuid)
ADDR=$(uci -q get homeproxy.$S.address)
PORT=$(uci -q get homeproxy.$S.port)
WSPATH=$(uci -q get homeproxy.$S.ws_path)
WSHOST=$(uci -q get homeproxy.$S.ws_host)
SNI=$(uci -q get homeproxy.$S.tls_sni)
cat > /tmp/altare-test.json <<EOF
{"log":{"level":"error"},"inbounds":[{"type":"socks","tag":"in","listen":"127.0.0.1","listen_port":16099}],"outbounds":[{"type":"vless","tag":"out","server":"$ADDR","server_port":$PORT,"uuid":"$UUID","packet_encoding":"xudp","tls":{"enabled":true,"server_name":"$SNI","utls":{"enabled":true,"fingerprint":"chrome"}},"transport":{"type":"ws","path":"$WSPATH","headers":{"Host":"$WSHOST"}}}],"route":{"final":"out"}}
EOF
sing-box run -c /tmp/altare-test.json >/tmp/altare-test.log 2>&1 &
PID=$!
sleep 2
echo "gstatic generate_204:"
curl -s -o /dev/null --max-time 15 --socks5-hostname 127.0.0.1:16099 -w 'code=%{http_code} time=%{time_total}\n' https://www.gstatic.com/generate_204
echo "exit IP:"
curl -s --max-time 15 --socks5-hostname 127.0.0.1:16099 https://api.ipify.org; echo
echo "2MB download:"
curl -s -o /dev/null --max-time 30 --socks5-hostname 127.0.0.1:16099 -w 'code=%{http_code} speed=%{speed_download} B/s\n' 'https://speed.cloudflare.com/__down?bytes=2000000'
kill $PID 2>/dev/null
rm -f /tmp/altare-test.json
echo done
