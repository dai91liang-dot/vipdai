#!/bin/sh
# probe_nodes.sh v7.4 (v7.3 + all-skip self-heal)
# v7.4 vs v7.3: when every group node is skipped (no outbound
# in the generated config) and none measured ok/fail, run sync
# once. 2026-12-17 this state lasted 04:30-13:00 because skip
# never triggered sync; sync v9.12 detects the missing
# outbounds and restarts the service to regenerate the config.
# v7.2  (ASCII only, space indent, no tabs)
#
# v7.2 vs v7.1 (slow is not dead):
#   Seen 2026-12-10 evening peak: airport nodes still delivered
#   2.6 and 2.9 Mbps, but two runs below the 3 Mbps floor blocked
#   them for 7 days exactly like dead nodes. Mostly-dead public
#   nodes then filled the group. v7.2 blacklists only page-open
#   failures (and a zero-throughput download). A positive slow
#   measurement proves the node is alive: it clears any earlier
#   fail count, keeps the measured speed in the log for sync
#   ranking, and triggers sync so the lower ranking is applied.
#   Thresholds still decide OK vs slow; sync still ranks by the
#   last 3 measured speeds.
#
# v7.1 vs v7 (self-heal trigger only):
#   Seen 2026-12-10 night: the urltest group vanished and then
#   main_node was nil, so every 30-minute probe logged an error
#   and exited without ever calling sync. v7.1 calls sync once
#   when the group is empty, the client config is missing, or no
#   sing-box process is running, then re-checks and continues if
#   service recovered. Probe thresholds and blacklist rules are
#   unchanged in this version.
#
# v7 vs v6:
#   Throughput floor lowered from 5 Mbps back to 3 Mbps
#   (SPEED_MIN 625000 -> 375000 bytes/s). Seen 2026-11-25: SJC
#   nodes flap around the 5 Mbps line - WS-TLS-05 failed at 4.4
#   and 4.5 Mbps (twice in a row, blocked) and WS-TLS-02 failed
#   at 3.2 Mbps, yet both were 7-10 Mbps most of the day. 3 Mbps
#   is still enough for 720p, and sync still ranks by speed so
#   slow nodes are only picked when fast ones fail. Page-open
#   failures still count the same (two in a row = blocked).
#   Cloady exemption unchanged at 2 Mbps. At 3 Mbps a 2 MB
#   download takes ~5.3 s, still inside the 10 s timeout.
#
# v6 vs v5:
#   Cloady exemption. The user's own Cloady app node ("Cloady", the
#   <redacted>.cloady.io backup) is stable at
#   ~4.5 Mbps but v5's 5 Mbps floor would blacklist it for being
#   0.3 Mbps short - and it is the only node independent of the
#   airport subscription (HKG and FRA nodes already vanished from it).
#   Cloady now uses CLOADY_SPEED_MIN (2 Mbps, the old v4 floor) while
#   every other node still needs 5 Mbps. The top-N pruning in
#   sync_urltest.sh already ranks by speed, so Cloady is only picked
#   when faster nodes fail; the exemption just keeps the fallback
#   alive instead of blacklisting it. Match is by exact label
#   "Cloady" (the airport's "Cloady-JP-VLESS" is a different node and
#   is NOT exempt).
#
# v5 vs v4:
#   Throughput threshold raised from 2 Mbps to 5 Mbps (SPEED_MIN
#   250000 -> 625000 bytes/s). 2 Mbps is enough for 720p but not 4K;
#   with the group now pruned to the fastest nodes (sync v9.1), a
#   5 Mbps floor keeps the group at a quality where 1080p/4K stays
#   smooth. Side effect: nodes in the 2-5 Mbps band (e.g. the user's
#   own Cloady app at 4.4 Mbps) will now FAIL and be blacklisted after
#   2 consecutive failures if they re-enter the group; they can still
#   return via the daily probation retest if the top nodes slow down.
#   The 2 MB / 10 s shape is unchanged: at 5 Mbps a 2 MB download
#   takes ~3.2 s, well inside the timeout, so the measurement stays
#   valid.
#
# v4 vs v3:
#   Throughput check. A node can open a web page yet deliver only
#   ~245 Kbps (seen 2026-11-21 on YouTube 4K: buffer 0.00 s), and
#   neither the page check nor urlTest latency catches that. After the
#   page check passes, each node now downloads a 2 MB file and its
#   average speed is measured; below SPEED_MIN (3 Mbps since v7)
#   counts as a failure, same as a dead page (two in a row = blocked).
#   10 s shape caps test traffic at ~30 MB per run for 15 nodes.
#   probe_node return codes: 0 ok, 1 page fail, 2 skip, 3 slow fail.
#
# v3 vs v2:
#   Retest redesigned as probation. v2 tried to re-probe blocked nodes
#   directly, but HomeProxy only generates sing-box outbounds for nodes
#   in the urlTest group (verified 2026-11-21: 18 outbounds for 72
#   nodes), so a blocked node has no outbound to test with and v2
#   would SKIP them all. v3 instead unblocks nodes blocked more than
#   RETEST_COOLDOWN (24h) ago; the next sync re-admits them and the
#   regular 30-min probe tests them for real - still-bad ones are
#   re-blocked within an hour. Stale/expired entries are still cleaned.
#
# v2 vs v1:
#   --retest mode (see v3 note above for why it was redesigned).
#
# Real-usability probe for HomeProxy urlTest nodes.
#
# Why: sing-box urlTest only measures latency to a test URL. A node can
# answer the latency test yet fail to open real websites, and urlTest
# keeps picking it. This script opens a real page through each node in
# the urlTest group, one at a time, and records failures in the
# blacklist that sync_urltest.sh already reads:
#   /etc/homeproxy/node_blacklist   (id|label|fail_count|timestamp)
# A node that fails twice in a row is excluded from urlTest by the next
# sync_urltest.sh run; it is re-admitted after the 7-day TTL expires.
#
# Method: for each node, extract its outbound object from the live
# sing-box config, run a throwaway sing-box with a SOCKS inbound on
# 127.0.0.1:18090 plus that single outbound, curl a real page through
# it, then kill the throwaway instance. No secrets leave the router:
# the outbound JSON is only copied between temp files on the router.
#
# DNS notes: the router's local dnsmasq answers every domain with a
# fake-ip (198.18.0.x), so the throwaway instance uses its own DNS
# (1.1.1.1, direct) and curl resolves the test domain through the
# SOCKS proxy (--socks5-hostname), never locally.
#
# Install: /usr/bin/probe_nodes.sh (chmod +x)
# Run manually first: /usr/bin/probe_nodes.sh   (about 3-6 min for 15 nodes)
# Cron (add only after a clean manual run):
#   */30 * * * * /usr/bin/probe_nodes.sh
#   15 5 * * * /usr/bin/probe_nodes.sh --retest
#
# Requires: curl, jsonfilter, sing-box (all present on this R2S).

SBJSON=/var/run/homeproxy/sing-box-c.json
BL=/etc/homeproxy/node_blacklist
LOG=/mnt/data/probe_nodes.log
LOCK=/tmp/probe_nodes.lock
PORT=18090
TEST_URL=https://www.cloudflare.com/
TEST_TIMEOUT=10
BL_FAIL=2
BL_TTL=604800
RETEST_COOLDOWN=86400
SPEED_URL=https://speed.cloudflare.com/__down?bytes=2000000
SPEED_TIMEOUT=10
SPEED_MIN=375000
# Cloady (user's own backup node) keeps the old 2 Mbps floor; see v6 note
CLOADY_SPEED_MIN=250000
CLOADY_LABEL="Cloady"

RETEST=0
if [ "$1" = "--retest" ]; then
    RETEST=1
fi

# rotate report if it grows too large
if [ -f "$LOG" ]; then
    LOGSZ=$(wc -c < "$LOG" 2>/dev/null || echo 0)
    if [ "$LOGSZ" -gt 131072 ] 2>/dev/null; then
        tail -c 65536 "$LOG" > "$LOG.tmp" 2>/dev/null && mv "$LOG.tmp" "$LOG"
    fi
fi

log() {
    echo "$*"
    echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG" 2>/dev/null
}

# ---- single-instance lock ----
if [ -f "$LOCK" ]; then
    LPID=$(cat "$LOCK" 2>/dev/null)
    if [ -n "$LPID" ] && kill -0 "$LPID" 2>/dev/null; then
        log "[lock] another run (pid $LPID) in progress, exit"
        exit 0
    fi
fi
echo $$ > "$LOCK"
trap 'rm -f "$LOCK"' EXIT

# Do not race the 04:00 subscription update: it stops the service
# and rewrites node sections. Skipping one run is harmless; the
# next probe/guard/sync sees the finished state.
if pgrep -f update_subscriptions.uc >/dev/null 2>&1 || \
   pgrep -f update_crond.sh >/dev/null 2>&1; then
    log "[skip] subscription update running, exit"
    exit 0
fi

# ---- blacklist helpers ----
bl_count() {
    local bid blabel bcnt bts
    [ -f "$BL" ] || { echo 0; return; }
    while IFS='|' read -r bid blabel bcnt bts; do
        if [ "$bid" = "$1" ]; then
            case "$bcnt" in ''|*[!0-9]*) echo 0 ;; *) echo "$bcnt" ;; esac
            return
        fi
    done < "$BL"
    echo 0
}

bl_update() {
    # $1=id $2=label $3=ok|fail
    local id label status now tmp bid blabel bcnt bts found
    id="$1"
    label="$(echo "$2" | tr '|' '_')"
    status="$3"
    now="$(date +%s)"
    tmp="$BL.tmp"
    : > "$tmp"
    found=0
    if [ -f "$BL" ]; then
        while IFS='|' read -r bid blabel bcnt bts; do
            [ -z "$bid" ] && continue
            if [ "$bid" = "$id" ]; then
                found=1
                if [ "$status" = "ok" ]; then
                    continue
                fi
                case "$bcnt" in ''|*[!0-9]*) bcnt=0 ;; esac
                bcnt=$((bcnt + 1))
                echo "$bid|$label|$bcnt|$now" >> "$tmp"
            else
                echo "$bid|$blabel|$bcnt|$bts" >> "$tmp"
            fi
        done < "$BL"
    fi
    if [ "$status" = "fail" ] && [ "$found" -eq 0 ]; then
        echo "$id|$label|1|$now" >> "$tmp"
    fi
    mv "$tmp" "$BL"
}

# ---- probe one node: $1=section id $2=label ; 0 ok, 1 page fail, 2 skip, 3 slow ----
# On 0/3, sets PROBE_SPEED to the measured throughput in Mbps (one decimal).
probe_node() {
    local id label tag idx objson cfg pid code rc speed_raw
    PROBE_SPEED=""
    id="$1"
    label="$2"
    # UCI section ids are bare hashes; HomeProxy builds the sing-box
    # outbound tag as cfg-<hash>-out
    tag="cfg-${id}-out"
    idx=$(jsonfilter -i "$SBJSON" -e '@.outbounds[*].tag' 2>/dev/null | grep -n -F -x "$tag" | cut -d: -f1 | head -n 1)
    if [ -z "$idx" ]; then
        log "  SKIP $label (no outbound in sing-box config)"
        return 2
    fi
    idx=$((idx - 1))
    objson=$(jsonfilter -i "$SBJSON" -e "@.outbounds[$idx]" 2>/dev/null)
    if [ -z "$objson" ]; then
        log "  SKIP $label (extract failed)"
        return 2
    fi
    if echo "$objson" | grep -q '"detour"'; then
        log "  SKIP $label (uses detour, needs its chain)"
        return 2
    fi
    cfg="/tmp/probe-$id.json"
    {
        printf '%s' '{"log":{"level":"error"},"dns":{"servers":[{"tag":"dns-direct","address":"1.1.1.1","detour":"direct"}],"final":"dns-direct"},"inbounds":[{"type":"socks","tag":"probe-in","listen":"127.0.0.1","listen_port":'
        printf '%s' "$PORT"
        printf '%s' '}],"outbounds":['
        printf '%s' "$objson"
        printf '%s' ',{"type":"direct","tag":"direct"}],"route":{"final":"'
        printf '%s' "$tag"
        printf '%s' '"}}'
    } > "$cfg"
    sing-box run -c "$cfg" >/dev/null 2>&1 &
    pid=$!
    sleep 2
    if ! kill -0 "$pid" 2>/dev/null; then
        log "  SKIP $label (throwaway sing-box failed to start)"
        rm -f "$cfg"
        return 2
    fi
    code=$(curl -s -o /dev/null -w '%{http_code}' --max-time "$TEST_TIMEOUT" --socks5-hostname "127.0.0.1:$PORT" "$TEST_URL" 2>/dev/null)
    rc=$?
    if [ "$rc" -ne 0 ] || [ -z "$code" ] || [ "$code" = "000" ]; then
        sleep 1
        code=$(curl -s -o /dev/null -w '%{http_code}' --max-time "$TEST_TIMEOUT" --socks5-hostname "127.0.0.1:$PORT" "$TEST_URL" 2>/dev/null)
    fi
    case "$code" in
        2*|3*) ;;
        *)
            kill "$pid" 2>/dev/null
            wait "$pid" 2>/dev/null
            rm -f "$cfg"
            return 1 ;;
    esac
    # Page opens - now measure throughput. A node can load a page yet
    # be too slow for video; urlTest only checks latency, not bandwidth.
    # curl still reports the average speed when --max-time cuts a slow
    # transfer short, so the measurement is valid either way.
    # v6: Cloady (user's own backup) uses the lower 2 Mbps floor.
    local speed_min
    speed_min="$SPEED_MIN"
    if [ "$label" = "$CLOADY_LABEL" ]; then
        speed_min="$CLOADY_SPEED_MIN"
    fi
    speed_raw=$(curl -s -o /dev/null -w '%{speed_download}' --max-time "$SPEED_TIMEOUT" --socks5-hostname "127.0.0.1:$PORT" "$SPEED_URL" 2>/dev/null)
    kill "$pid" 2>/dev/null
    wait "$pid" 2>/dev/null
    rm -f "$cfg"
    speed_raw=${speed_raw%.*}
    case "$speed_raw" in ''|*[!0-9]*) speed_raw=0 ;; esac
    PROBE_SPEED="$((speed_raw * 8 / 1000000)).$(( (speed_raw * 8 % 1000000) / 100000 ))"
    if [ "$speed_raw" -eq 0 ]; then
        # Page headers arrived but no measurable download followed.
        # That is unusable, not merely slow.
        return 1
    fi
    if [ "$speed_raw" -lt "$speed_min" ]; then
        return 3
    fi
    return 0
}

# ---- retest mode: probation for blocked nodes ----
# A blocked node has no outbound in the sing-box config (HomeProxy only
# generates outbounds for nodes in the urlTest group), so it cannot be
# probed directly. Instead, unblock nodes blocked more than
# RETEST_COOLDOWN ago; the next sync re-admits them to the group and
# the regular 30-min probe tests them for real. Still-bad ones are
# re-blocked within an hour; recovered ones stay.
retest_main() {
    local now list bid blabel bcnt bts label
    if [ ! -f "$BL" ]; then
        log "[retest] no blacklist file, nothing to do"
        exit 0
    fi
    now=$(date +%s)
    # snapshot the file first: editing it while reading corrupts the loop
    list=/tmp/retest-list.txt
    cp "$BL" "$list" 2>/dev/null
    UNBLOCKED=0
    CLEANED=0
    while IFS='|' read -r bid blabel bcnt bts; do
        [ -z "$bid" ] && continue
        case "$bcnt" in ''|*[!0-9]*) continue ;; esac
        [ -z "$bts" ] && continue
        LABEL=$(uci -q get "homeproxy.$bid.label")
        if [ -z "$LABEL" ]; then
            # node section gone (subscription renamed/removed it)
            bl_update "$bid" "$blabel" ok
            CLEANED=$((CLEANED + 1))
            log "[retest] stale $blabel (node gone), removed from blacklist"
            continue
        fi
        if [ $((now - bts)) -ge "$BL_TTL" ]; then
            bl_update "$bid" "$LABEL" ok
            CLEANED=$((CLEANED + 1))
            log "[retest] expired $LABEL, removed from blacklist"
            continue
        fi
        if [ "$bcnt" -ge "$BL_FAIL" ] && [ $((now - bts)) -ge "$RETEST_COOLDOWN" ]; then
            bl_update "$bid" "$LABEL" ok
            UNBLOCKED=$((UNBLOCKED + 1))
            log "[retest] probation $LABEL (blocked $(( (now - bts) / 3600 ))h ago), unblocked"
        fi
    done < "$list"
    rm -f "$list"
    log "retest done: unblocked=$UNBLOCKED cleaned=$CLEANED"
    if [ "$UNBLOCKED" -gt 0 ] || [ "$CLEANED" -gt 0 ]; then
        log "[sync] blacklist changed, running sync_urltest.sh"
        /usr/bin/sync_urltest.sh
    fi
    log "=============================================="
    exit 0
}

if [ "$RETEST" -eq 1 ]; then
    retest_main
fi

# ---- main ----
NODES=$(uci -q get homeproxy.config.main_urltest_nodes)
if [ -z "$NODES" ] || [ ! -f "$SBJSON" ] || \
   ! pgrep -f sing-box >/dev/null 2>&1; then
    log "[heal] group/config/process missing, running sync_urltest.sh"
    /usr/bin/sync_urltest.sh
    NODES=$(uci -q get homeproxy.config.main_urltest_nodes)
fi
if [ -z "$NODES" ]; then
    log "[error] urlTest group is empty"
    exit 1
fi
if [ ! -f "$SBJSON" ]; then
    log "[error] $SBJSON not found (is homeproxy running?)"
    exit 1
fi

OK=0
FAIL=0
SKIP=0
CHANGED=0
for n in $NODES; do
    LABEL=$(uci -q get "homeproxy.$n.label")
    [ -z "$LABEL" ] && LABEL="$n"
    OLD=$(bl_count "$n")
    probe_node "$n" "$LABEL"
    RC=$?
    if [ "$RC" -eq 0 ]; then
        OK=$((OK + 1))
        log "  OK   $LABEL ($PROBE_SPEED Mbps)"
        if [ "$OLD" -ge "$BL_FAIL" ]; then
            CHANGED=1
        fi
        bl_update "$n" "$LABEL" ok
    elif [ "$RC" -eq 3 ]; then
        FAIL=$((FAIL + 1))
        log "  FAIL $LABEL (slow: $PROBE_SPEED Mbps, alive, not blacklisted)"
        # Alive but slow: clear earlier page-fail count and let sync
        # apply the measured-speed ranking now, not at 04:03.
        bl_update "$n" "$LABEL" ok
        CHANGED=1
    elif [ "$RC" -eq 1 ]; then
        FAIL=$((FAIL + 1))
        log "  FAIL $LABEL (fail count now $((OLD + 1)))"
        if [ "$OLD" -lt "$BL_FAIL" ] && [ $((OLD + 1)) -ge "$BL_FAIL" ]; then
            CHANGED=1
        fi
        bl_update "$n" "$LABEL" fail
    else
        SKIP=$((SKIP + 1))
    fi
done

log "probe done: ok=$OK fail=$FAIL skip=$SKIP"
if [ "$OK" -eq 0 ] && [ "$FAIL" -eq 0 ] && [ "$SKIP" -gt 0 ]; then
    log "[heal] all nodes skipped, running sync_urltest.sh"
    /usr/bin/sync_urltest.sh
elif [ "$CHANGED" -eq 1 ]; then
    log "[sync] blacklist or ranking changed, running sync_urltest.sh"
    /usr/bin/sync_urltest.sh
fi
log "=============================================="
