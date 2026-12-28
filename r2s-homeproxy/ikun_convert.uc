#!/usr/bin/ucode
// ikun_convert.uc - fetch iKuuu Clash YAML, convert vmess proxies to
// base64 share-link subscription for HomeProxy. Runs on router only;
// subscription URL (with token) stays in /mnt/data/ikun/url.txt (600).
'use strict';
import { open, popen } from 'fs';

const DIR = '/mnt/data/ikun';
const OUT = '/www/ikun-sub.txt';

function readfile(p) { let f = open(p, 'r'); if (!f) return null; let s = f.read('all'); f.close(); return s; }
function b64(s) {
    const T = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
    let out = '';
    for (let i = 0; i < length(s); i += 3) {
        let a = ord(s, i), b = i + 1 < length(s) ? ord(s, i + 1) : 0, c = i + 2 < length(s) ? ord(s, i + 2) : 0;
        out += substr(T, a >> 2, 1) + substr(T, ((a & 3) << 4) | (b >> 4), 1);
        out += i + 1 < length(s) ? substr(T, ((b & 15) << 2) | (c >> 6), 1) : '=';
        out += i + 2 < length(s) ? substr(T, c & 63, 1) : '=';
    }
    return out;
}
function field(line, key) {
    let m = match(line, regexp(key + ': ([^,}]+)'));
    return m ? trim(m[1]) : '';
}

let url = trim(readfile(DIR + '/url.txt') || '');
if (!url) { warn('no url\n'); exit(1); }

// fetch via proxy (direct DNS for the sub domain fails on this router)
let cmd = "curl -sL --max-time 60 --socks5-hostname 127.0.0.1:5330 -o " + DIR + "/clash.yaml '" + url + "'";
if (system(cmd) != 0) { warn('fetch failed\n'); exit(1); }

let yaml = readfile(DIR + '/clash.yaml');
if (!yaml || length(yaml) < 1000) { warn('yaml too small\n'); exit(1); }

let links = [];
for (let line in split(yaml, '\n')) {
    if (!match(line, /type: vmess/)) continue;
    let name = field(line, 'name');
    let server = field(line, 'server');
    let port = field(line, 'port');
    let uuid = field(line, 'uuid');
    let aid = field(line, 'alterId') || '0';
    let tls = field(line, 'tls') == 'true' ? 'tls' : '';
    if (!server || !port || !uuid) continue;
    let j = sprintf('{"v":"2","ps":"%s","add":"%s","port":"%s","id":"%s","aid":"%s","scy":"auto","net":"tcp","type":"none","host":"","path":"","tls":"%s","sni":""}',
        name, server, port, uuid, aid, tls);
    push(links, 'vmess://' + b64(j));
}
if (!length(links)) { warn('no vmess nodes\n'); exit(1); }

let f = open(OUT + '.tmp', 'w');
f.write(b64(join('\n', links)));
f.close();
system('mv ' + OUT + '.tmp ' + OUT + ' && chmod 644 ' + OUT);
print('ikun: ' + length(links) + ' nodes -> ' + OUT + '\n');
