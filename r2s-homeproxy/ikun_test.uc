#!/usr/bin/ucode
// ikun_test.uc - test each iKuuu vmess node: latency + 2MB download speed
'use strict';
import { open } from 'fs';
function readfile(p){let f=open(p,'r');if(!f)return'';let s=f.read('all');f.close();return s;}
function field(l,k){let m=match(l,regexp(k+': ([^,}]+)'));return m?trim(m[1]):'';}
let yaml=readfile('/mnt/data/ikun/clash.yaml');
let i=0;
for(let line in split(yaml,'\n')){
  if(!match(line,/type: vmess/))continue;
  i++;
  let name=field(line,'name'),server=field(line,'server'),port=field(line,'port'),
      uuid=field(line,'uuid'),aid=field(line,'alterId')||'0',tls=field(line,'tls')=='true';
  let cfg=sprintf('{"log":{"level":"error"},"inbounds":[{"type":"socks","tag":"in","listen":"127.0.0.1","listen_port":%d}],"outbounds":[{"type":"vmess","tag":"out","server":"%s","server_port":%s,"uuid":"%s","security":"auto","alter_id":%s%s}],"route":{"final":"out"}}',
    16000+i,server,port,uuid,aid,tls?',"tls":{"enabled":true,"insecure":false}':'');
  let f=open('/tmp/ikun-test.json','w');f.write(cfg);f.close();
  system(sprintf('sing-box run -c /tmp/ikun-test.json >/dev/null 2>&1 & echo $! > /tmp/ikun-test.pid; sleep 2'));
  let lat=trim(readfile('/tmp/ikun-lat.txt'));
  system(sprintf("curl -s -o /dev/null --max-time 15 --socks5-hostname 127.0.0.1:%d -w '%%{time_total}' https://www.gstatic.com/generate_204 > /tmp/ikun-lat.txt; curl -s -o /dev/null --max-time 30 --socks5-hostname 127.0.0.1:%d -w '%%{speed_download}' https://speed.cloudflare.com/__down?bytes=2000000 > /tmp/ikun-spd.txt; kill $(cat /tmp/ikun-test.pid) 2>/dev/null",16000+i,16000+i));
  let lat2=trim(readfile('/tmp/ikun-lat.txt')),spd=trim(readfile('/tmp/ikun-spd.txt'));
  printf('%s  latency=%ss  speed=%.2f Mbps\n',name,lat2||'FAIL',(spd?+spd:0)*8/1000000);
}
