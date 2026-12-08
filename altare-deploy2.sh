#!/bin/bash
# Altare Sandbox: Xray + Reality deploy (parameterized host/port) + loopback self-test
# usage: bash deploy.sh <host> <port>   e.g. bash deploy.sh sg-sgp07.altare.global 29572
HOST="$1"; PORT="$2"
pkill -f start.sh; pkill xray; sleep 1
cd ~
ARCH=$(uname -m); case $ARCH in aarch64|arm64) F=Xray-linux-arm64-v8a.zip;; *) F=Xray-linux-64.zip;; esac
curl -sL -o x.zip https://github.com/XTLS/Xray-core/releases/latest/download/$F && unzip -o x.zip -d xray >/dev/null && cd xray && chmod +x xray && ./xray version
UUID=$(./xray uuid); K=$(./xray x25519)
PRIV=$(echo "$K"|awk -F': ' '/Private/{print $2}'); PUB=$(echo "$K"|awk -F': ' '/Public/{print $2}')
SID=$(od -An -tx1 -N4 /dev/urandom | tr -d ' \n')
cat > config.json <<EOF
{"inbounds":[{"port":$PORT,"protocol":"vless","settings":{"clients":[{"id":"$UUID","flow":"xtls-rprx-vision"}],"decryption":"none"},"streamSettings":{"network":"tcp","security":"reality","realitySettings":{"dest":"www.microsoft.com:443","serverNames":["www.microsoft.com"],"privateKey":"$PRIV","shortIds":["$SID"]}}}],"outbounds":[{"protocol":"freedom"}]}
EOF
printf '#!/bin/bash\ncd ~/xray\nwhile true; do ./xray run -c config.json >>xray.log 2>&1; sleep 3; done\n' > start.sh
chmod +x start.sh && nohup ./start.sh >/dev/null 2>&1 &
sleep 2
timeout 2 bash -c "cat < /dev/null > /dev/tcp/127.0.0.1/$PORT" && echo PORT_OK
echo "vless://$UUID@$HOST:$PORT?encryption=none&flow=xtls-rprx-vision&security=reality&sni=www.microsoft.com&fp=chrome&pbk=$PUB&sid=$SID&type=tcp#Altare-SG"
printf '{"inbounds":[{"port":10808,"protocol":"socks"}],"outbounds":[{"protocol":"vless","settings":{"vnext":[{"address":"127.0.0.1","port":'$PORT',"users":[{"id":"'$UUID'","flow":"xtls-rprx-vision","encryption":"none"}]}]},"streamSettings":{"network":"tcp","security":"reality","realitySettings":{"serverName":"www.microsoft.com","fingerprint":"chrome","password":"'$PUB'","shortId":"'$SID'"}}}]}' > client.json
nohup ./xray run -c client.json >client.log 2>&1 &
sleep 2
curl -s --max-time 8 --socks5-hostname 127.0.0.1:10808 https://example.com | head -3
pkill -f client.json; echo DEPLOY_DONE
