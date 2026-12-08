#!/bin/bash
# Altare Sandbox: Xray VLESS + WebSocket behind Cloudflare + loopback self-test
# usage: bash altare-ws-deploy.sh <public-host> <origin-port>
# example: bash altare-ws-deploy.sh altare.example.com 28937
HOST="$1"; PORT="$2"
if [ -z "$HOST" ] || [ -z "$PORT" ]; then
  echo "usage: bash altare-ws-deploy.sh <public-host> <origin-port>" >&2
  exit 2
fi

pkill -f start.sh 2>/dev/null; pkill xray 2>/dev/null; sleep 1
cd ~ || exit 1
if [ ! -x ~/xray/xray ]; then
  ARCH=$(uname -m)
  case $ARCH in
    aarch64|arm64) F=Xray-linux-arm64-v8a.zip ;;
    *) F=Xray-linux-64.zip ;;
  esac
  curl -sL -o x.zip "https://github.com/XTLS/Xray-core/releases/latest/download/$F" || exit 1
  unzip -o x.zip -d xray >/dev/null || exit 1
fi
cd ~/xray || exit 1
chmod +x xray
./xray version

UUID=$(./xray uuid)
TOKEN=$(od -An -tx1 -N8 /dev/urandom | tr -d ' \n')
WS_PATH="/altare-$TOKEN"
[ -f config.json ] && cp config.json config-before-ws.json
cat > config.json <<EOF
{"inbounds":[{"listen":"0.0.0.0","port":$PORT,"protocol":"vless","settings":{"clients":[{"id":"$UUID"}],"decryption":"none"},"streamSettings":{"network":"ws","security":"none","wsSettings":{"path":"$WS_PATH"}}}],"outbounds":[{"protocol":"freedom"}]}
EOF

printf '#!/bin/bash\ncd ~/xray\nwhile true; do ./xray run -c config.json >>xray.log 2>&1; sleep 3; done\n' > start.sh
chmod +x start.sh
nohup ./start.sh >/dev/null 2>&1 &
sleep 2
timeout 2 bash -c "cat < /dev/null > /dev/tcp/127.0.0.1/$PORT" && echo PORT_OK
printf 'WS_HTTP_STATUS='
curl -s -o /dev/null -w '%{http_code}\n' --max-time 5 "http://127.0.0.1:$PORT$WS_PATH"
echo "vless://$UUID@$HOST:443?encryption=none&security=tls&sni=$HOST&fp=chrome&type=ws&host=$HOST&path=%2Faltare-$TOKEN#Altare-SG-CF"

printf '{"inbounds":[{"port":10808,"protocol":"socks"}],"outbounds":[{"protocol":"vless","settings":{"vnext":[{"address":"127.0.0.1","port":%s,"users":[{"id":"%s","encryption":"none"}]}]},"streamSettings":{"network":"ws","security":"none","wsSettings":{"path":"%s"}}}]}' "$PORT" "$UUID" "$WS_PATH" > client.json
nohup ./xray run -c client.json >client.log 2>&1 &
sleep 2
curl -s --max-time 8 --socks5-hostname 127.0.0.1:10808 https://example.com | head -3
pkill -f client.json 2>/dev/null
echo DEPLOY_DONE
