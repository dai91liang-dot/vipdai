#!/bin/sh
# sync_urltest.sh v9.15 (v9.14 + Altare exempt from blacklist)
# v9.15 vs v9.14: Altare-SG-CF ignores the blacklist. Its
# probe page-fetch failed twice from the router (2026-12-28,
# 2026-12-31) though the CF hostname answers direct (404 in
# 2.5s) and the node verified from phone/overseas; blacklist
# removed it from candidates and the backup seat vanished.
# Seat stays; urlTest generate_204 decides if it ever carries
# traffic, so a dead seat is harmless.
# v9.14 vs v9.13: node labelled Altare-SG-CF always holds a
# group seat (group may reach TOP_N+1). Airport nodes collapse
# together at evening peak (2026-12-29/30 21:35-22:37 ok=0,
# all 0-2 Mbps) and Altare, verified end-to-end 2026-12-29,
# never entered the group: probe only tests group members so
# it had no score, and airport-first excluded it. urlTest
# picks by latency, so daytime it stays unused while airport
# latency is lower; at peak it takes over. Xinshoucun Asia
# free nodes were tried 2026-12-31: 7 tested, all dead.
# v9.13 vs v9.12: group holds at least 3 nodes. The v9.9
# no-filler rule could shrink the group to 1 airport node;
# 2026-12-29 evening that single SJC node fell to 0.9 Mbps
# at peak and the whole LAN stalled (ok=0 21:35-22:37).
# If ranked+discovery picks fewer than 3, fill with the
# next-best airport nodes regardless of speed (sorted order
# prefers slow-but-alive over page-fail), then any node
# scoring >= 0. Never fill with negative-score free nodes.
# v9.12 vs v9.11: verify every group member has an outbound in
# the generated sing-box config. 2026-12-17 04:15 sync wrote a
# new group after the subscription update but the config held
# no outbounds for those nodes; process and JSON existed, so
# the old checks passed and the proxy stayed dead until a
# manual LuCI save at 13:03. Missing outbound now forces a
# restart, and restart verifies outbounds before reporting ok.
# v9.11 vs v9.10: compare group membership as a set. Ranking
# order flips every probe cycle as scores wobble, and the old
# order-sensitive compare rewrote the list and restarted
# HomeProxy every 30 min even with identical members (21 writes
# on 2026-12-13), dropping live connections each time.
# v9.9 vs v9.8: in airport-first mode ranked slots take only
# airport nodes measuring >= 1 Mbps and the group may hold fewer
# than TOP_N. Filling with near-dead airport nodes let urlTest
# (latency-only) pick a low-latency dead node: generate_204 took
# 0.9s on 2026-12-12 while the one good node measured 4.9 Mbps.
# v9.8 vs v9.7: if any carrier/airport node measures >= 3 Mbps,
# ranked slots take airport nodes only, so urlTest cannot hop
# between airport and free-node exits (seen 2026-12-12: exit IP
# flipped Singapore -> Milan within minutes). Free nodes fill
# ranked slots only when no airport node reaches 3 Mbps.
# v9.7 vs v9.6: the last group slot rotates through untested
# carrier/airport-label nodes (probe score 0). Seen 2026-12-12:
# a healthy airport variant was never probed because slow but
# measured free nodes occupied every slot; manual insertion
# found it at 4.7 Mbps. Top TOP_N-1 still rank by speed; a
# discovery node that measures well enters the ranked slots,
# one that fails/slows drops out and the next untested rotates in.
# v9.5  (ASCII only, space indent, no tabs)
#
# v9.5 vs v9.4 (self-heal only):
#   Seen 2026-12-10 night: a LuCI save deleted main_urltest_nodes
#   and left main_node nil/missing. v9.4 rebuilt the group at
#   04:03 and 05:15, but HomeProxy silently refuses to start when
#   the outbound node is nil, so the LAN stayed down all night.
#   v9.5 repairs a missing/nil main_node (or one pointing at a
#   deleted node) back to urltest, repairs missing/nil UDP to
#   same, and restarts even when the group list is unchanged if
#   the client config or sing-box process is missing. Restart
#   success is verified instead of assumed. Whitelist, scoring,
#   blacklist and TOP_N are unchanged.
#
# v9.4 vs v9.3 (whitelist only, one change at a time):
#   The airport added carrier-prefixed lines (seen in the 2026-12-01
#   sync log unmatched list: carrier-LAX, carrier-SIN, carrier-HKG
#   labels). v9.3 missed them twice over: the carrier token was only
#   allow-listed for Unicom, and the airport codes SIN/HKG/LAX/SJC
#   were not in the boundary-guarded region list (HK does not match
#   HKG because the next char is a letter). Those nodes were never
#   probed, so they could never enter the group. v9.4 allow-lists
#   any carrier-prefixed label (China Telecom / China Mobile /
#   Unicom) and adds sin|hkg|lax|sjc|fra as boundary-guarded
#   airport-code tokens. Nothing else changes: TOP_N stays 5, the
#   last-3 average scoring stays, the 2-fail blacklist stays, and
#   untested nodes still score 0 (above page-fail -1, below any
#   measured speed), so a new carrier node only enters the group
#   when a current member is failing, then gets probed within
#   30 min and blocked for 7d after 2 fails if it is bad.
#   Deliberately NOT in v9.4: no permanent Weeny/Cloady backup
#   slot (separate decisions, still pending), no restart-avoidance
#   change. Side effect of installing: the first sync whose list
#   changes restarts homeproxy once (brief LAN proxy interruption,
#   same as every sync list change); rollback is reinstalling
#   v9.3, which the next sync applies the same way.
#
# v9.3 vs v9.2:
#   get_speed now averages a label's last 3 probe runs instead of
#   scoring the latest line only. v9.2 scored FAIL as -1, so one dip
#   (e.g. 02 on 2026-11-25: 10.1 -> 0.0 Mbps) tanked a healthy node
#   to last place. v9.3 scores OK at its measured speed, FAIL-slow
#   at its measured slow speed (a dip to 4.5 is slow, not dead, and
#   v7 already passes it), and FAIL-page (page would not open) at
#   -1, then averages the last 3. No data still scores 0, so new
#   nodes rank above page-failing ones, as in v9.2. Trade-off: the
#   ranking reacts one run slower than v9.2 to a node going bad;
#   truly dead nodes are still blocked by the 2-fail rule within an
#   hour, and urlTest's own 3-minute latency check skips a dead node
#   from actual selection in the meantime.
#
# v9.2 vs v9.1:
#   1. Whitelist: add 原生地址 (direct, non-Cloudflare nodes) and
#      联通-FRA (Frankfurt Unicom line). HKG nodes are gone from the
#      subscription (verified 2026-11-23 from the unmatched-labels
#      list: no HKG/HK/香港 labels at all), so these are the closest
#      alternatives to try.
#   2. get_speed now distinguishes FAIL (-1) from no-data (0). v9.1
#      scored both as 0, so a never-tested node tied with a failing
#      node and might never enter the group. Now untested nodes rank
#      above failing ones and get a chance to be probed.
#   3. TOP_N temporarily raised 3 -> 5 to make room for the new nodes
#      to be tested. Once they have probe data, TOP_N can go back to
#      3 (or stay at 5 if the user prefers more redundancy).
#
# v9.1 vs v9:
#   get_speed bug fix. v9 only looked at OK lines in the probe log, so
#   a node that was fast in an earlier run but is FAILING now kept its
#   stale fast speed and stayed in the top N. Seen 2026-11-23: Trojan-02
#   and Trojan-03 were FAIL (0.6 Mbps) at 10:09 yet v9 kept them on
#   their old OK speeds (8.2/7.8) and dropped genuinely fast nodes.
#   v9.1 reads the latest OK *or* FAIL line per label; a FAIL (or no
#   data) scores 0, so currently-slow nodes rank last.
#
# v9 vs v8:
#   Prune to top N by probe throughput. The probe measures real
#   throughput every 30 min, but urlTest only sees latency - so a
#   2.5 Mbps low-latency node can beat an 8 Mbps node. v9 ranks the
#   allow-listed candidates by their latest probe speed and keeps
#   only the fastest TOP_N (default 3) in the group. Nodes with no
#   probe data score 0 and rank last; they enter only if fewer than
#   TOP_N nodes have real speeds. The probe still blacklists dead
#   nodes, and the sync still refuses to write an empty list.
#
# v8 vs v7:
#   Whitelist widened: more region codes (AU CZ EE LV PL RU SE CH IT ES
#   TR IN PH VN TH MY ID BR AE IL ZA + Chinese names). The probe now
#   filters by real usability, so a wider pool is safe: bad nodes get
#   detected and blocked within an hour instead of staying in the group,
#   and the pool stays large enough to survive mass outages.
#
# v7 vs v6:
#   1. Single-instance lock. On 2026-11-21 the main_urltest_nodes option
#      vanished from UCI, most likely because two sync runs raced each
#      other (probe cron + manual run): one deleted the option while the
#      other was reading/writing it. A second sync now exits quietly.
#   2. Missing option is recreated instead of fatal. v6 exited with an
#      error when main_urltest_nodes did not exist, so nothing could ever
#      repair it. v7 logs a warning and rebuilds it.
#   3. Stale UCI delta is reverted at start. A sync killed between
#      "uci delete" and "uci commit" leaves a staged deletion behind;
#      the next commit by anyone would then erase the option for real.
#
# v6 vs v5:
#   whitelist switched from EXACT label match to KEYWORD (regex) match.
#   Reason: the subscription keeps renaming nodes (SG -> SG-01, JP -> JP-Premium,
#   or Chinese names). With exact match any rename silently drops the node from
#   URLTest, and nobody notices until the group shrinks to a few entries.
#
#   Also writes a full match/skip report to /mnt/data/sync_urltest.log so the
#   next shrink can be explained without guessing.
#
# Install: /usr/bin/sync_urltest.sh
# Cron:    3 4 * * * /usr/bin/sync_urltest.sh

CONFIG=homeproxy
SECTION=config
OPT=main_urltest_nodes

# ---- top-N pruning (v9): keep only the fastest TOP_N candidates ----
# v9.2: TOP_N=5 temporarily so the newly allow-listed nodes (原生地址,
# 联通-FRA) get slots and can be probed; set back to 3 once they have
# probe data, or keep at 5 for more redundancy.
TOP_N=5
PROBE_LOG=/mnt/data/probe_nodes.log

# ---- whitelist: label matching this regex enters urlTest (case-insensitive) ----
# Region tokens are boundary-guarded (no letters/digits/dots adjacent), so "US"
# does NOT match inside "RUSSIA" nor the ".us" domain TLD in "xirancdn.us".
# 2026-11-12 tuned against the live subscription:
#   region codes: DE GB JP NL SG US (+kr/tw/hk/ca/uk/fr if the airport adds them)
#   Cloady-JP-VLESS: matched via "Cloady"
#   联通-HKG/LAX/SJC x2 protocols: Unicom-optimized lines, best for this WAN
#   v8: LV/PL/RU/CZ/EE and more regions added back - the probe filters by
#   real page load, so slow regions are harmless (urlTest just won't pick
#   them) and the pool stays large enough to survive mass outages
ALLOW_RE='hello-dai|Cloady|原生地址|(电信|移动|联通)-|(^|[^a-z0-9.])(sg|jp|kr|tw|hk|us|ca|de|gb|uk|fr|nl|au|cz|ee|lv|pl|ru|se|ch|it|es|tr|in|ph|vn|th|my|id|br|ae|il|za|sin|hkg|lax|sjc|fra)([^a-z0-9.]|$)|联通-(hkg|lax|sjc|fra)|新加坡|日本|韩国|台湾|香港|美国|加拿大|德国|英国|法国|荷兰|澳大利亚|捷克|爱沙尼亚|拉脱维亚|波兰|俄罗斯|瑞典|瑞士|意大利|西班牙|土耳其|印度|菲律宾|越南|泰国|马来西亚|印尼|巴西|阿联酋|以色列|南非'

# ---- unsupported nodes: label or transport matches -> delete outright ----
BAD_RE='xhttp'

# ---- report file ----
LOG=/mnt/data/sync_urltest.log
SBJSON=/var/run/homeproxy/sing-box-c.json

# ---- blacklist (kept; harmless if file absent) ----
BL=/etc/homeproxy/node_blacklist
BL_FAIL=2
BL_TTL=604800

# ---- single-instance lock ----
LOCK=/tmp/sync_urltest.lock

. /lib/functions.sh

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

# Restart HomeProxy and verify that it really came back. The init
# script exits silently when the outbound node is nil, so a bare
# "restart" command is not evidence of a running service.
restart_homeproxy() {
    /etc/init.d/homeproxy restart
    sleep 4
    log "[3/3] service restarted, pids:"
    pgrep -f sing-box >> "$LOG" 2>/dev/null
    pgrep -f sing-box
    if [ ! -f "$SBJSON" ] || ! pgrep -f sing-box >/dev/null 2>&1; then
        log "[error] homeproxy did not come back (config or process missing)"
        return 1
    fi
    for n in $NODE_LIST; do
        if ! grep -q "cfg-$n-out" "$SBJSON"; then
            log "[error] outbound cfg-$n-out missing after restart"
            return 1
        fi
    done
    return 0
}

# 0 = every group member has an outbound in the generated config
outbounds_ok() {
    [ -f "$SBJSON" ] || return 1
    for n in $NODE_LIST; do
        grep -q "cfg-$n-out" "$SBJSON" || return 1
    done
    return 0
}

# average probe speed (Mbps, one decimal) over a label's last 3 runs:
#   OK        -> the measured speed (e.g. 7.2)
#   FAIL slow -> the measured slow speed (e.g. 4.5)
#   FAIL page -> -1 (page would not open, no speed measured)
#   no data (never tested) -> 0 (new nodes still rank above
#   page-failing ones, as in v9.2)
get_speed() {
    local lines
    lines=$(grep -F "$1 (" "$PROBE_LOG" 2>/dev/null | grep -E '  (OK|FAIL) ' | tail -n 3)
    if [ -z "$lines" ]; then
        echo 0
        return
    fi
    printf '%s\n' "$lines" | awk '
        /  OK   / { gsub(/\(/, "", $(NF-1)); sum += $(NF-1); n++; next }
        /\(slow:/ { sum += $6; n++; next }
        { sum += -1; n++ }
        END { if (n == 0) print 0; else printf "%.1f", sum / n }'
}

if [ -f "$LOCK" ]; then
    LPID=$(cat "$LOCK" 2>/dev/null)
    if [ -n "$LPID" ] && kill -0 "$LPID" 2>/dev/null; then
        log "[lock] another sync (pid $LPID) in progress, exit"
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

# Drop any stale uncommitted UCI changes left by a killed run, before
# doing anything else. A dead sync can leave a staged "delete
# main_urltest_nodes" behind, which the next commit would apply.
uci -q revert $CONFIG 2>/dev/null

# ===== 0 clean unsupported nodes =====
config_load $CONFIG

BAD_LIST=""
_scan_bad() {
    local label trans
    label="$(config_get "$1" label "")"
    trans="$(config_get "$1" transport "")"
    if { [ -n "$BAD_RE" ] && echo "$label" | grep -qiE "$BAD_RE"; } || \
       { [ -n "$BAD_RE" ] && echo "$trans" | grep -qiE "$BAD_RE"; }; then
        BAD_LIST="$BAD_LIST $1"
    fi
}
config_foreach _scan_bad node

DELETED=0
if [ -n "$BAD_LIST" ]; then
    log "[clean] deleting $(echo $BAD_LIST | wc -w) unsupported node(s)"
    for s in $BAD_LIST; do
        log "  del $s ($(uci -q get $CONFIG.$s.label))"
        uci -q delete $CONFIG.$s && DELETED=$((DELETED + 1))
    done
    uci commit $CONFIG
fi
[ "$DELETED" -eq 0 ] && log "[clean] no unsupported node"

# ===== 0.3 blacklist =====
NOW=$(date +%s)
BL_BLOCK=""
if [ -f "$BL" ]; then
    while IFS='|' read -r bid blabel bcnt bts; do
        [ -z "$bid" ] && continue
        [ -z "$bts" ] && continue
        [ -z "$bcnt" ] && continue
        [ $((NOW - bts)) -ge $BL_TTL ] && continue
        [ "$bcnt" -lt $BL_FAIL ] && continue
        BL_BLOCK="$BL_BLOCK $bid"
    done < "$BL"
fi
BL_CNT=$(echo $BL_BLOCK | wc -w)
[ "$BL_CNT" -gt 0 ] && log "[blacklist] $BL_CNT node(s) blocked"

# ===== 0.5 ensure subscription cron exists =====
if ! crontab -l 2>/dev/null | grep -q 'update_crond.sh'; then
    crontab -l 2>/dev/null | { cat; echo '0 2 * * * /etc/homeproxy/scripts/update_crond.sh #homeproxy_autosetup'; } | crontab -
    /etc/init.d/cron restart
    log "[cron] subscription cron was missing, restored"
fi

# ===== 1 collect allow-listed nodes =====
config_load $CONFIG
NODE_LIST=""
SKIPPED=0
MATCHED=0
ALL_NODES=0
SKIP_LABELS=""

handle_node() {
    local t label
    config_get t "$1" type
    case "$t" in
        urltest|selector|"") return ;;
    esac
    ALL_NODES=$((ALL_NODES + 1))
    label="$(config_get "$1" label "")"

    for b in $BL_BLOCK; do
        if [ "$label" != "Altare-SG-CF" ] && [ "$1" = "$b" ]; then
            log "[blocked] $1 ($label)"
            SKIPPED=$((SKIPPED + 1))
            return
        fi
    done

    if echo "$label" | grep -qiE "$ALLOW_RE"; then
        NODE_LIST="$NODE_LIST $1"
        MATCHED=$((MATCHED + 1))
        return
    fi

    SKIPPED=$((SKIPPED + 1))
    SKIP_LABELS="$SKIP_LABELS
$label"
}
config_foreach handle_node node
NODE_LIST="${NODE_LIST# }"

if [ -z "$NODE_LIST" ]; then
    log "[error] no allow-listed node found - check ALLOW_RE"
    exit 1
fi
N_COUNT=$(echo $NODE_LIST | wc -w)
log "[1/3] $MATCHED of $ALL_NODES node(s) enter URLTest (skipped $SKIPPED, deleted $DELETED)"

# unmatched labels: full list to report file, preview on console
if [ "$SKIPPED" -gt 0 ]; then
    echo "      unmatched labels (full list in $LOG):"
    echo "$SKIP_LABELS" | sed '/^$/d' | sort -u | sed 's/^/        - /' >> "$LOG" 2>/dev/null
    echo "$SKIP_LABELS" | sed '/^$/d' | sort -u | head -6 | sed 's/^/        - /'
    UITEM=$(echo "$SKIP_LABELS" | sed '/^$/d' | sort -u | wc -l)
    [ "$UITEM" -gt 6 ] && echo "        ... and $((UITEM - 6)) more"
fi

# ===== 1.5 prune to top N by probe throughput (v9) =====
# The probe already measures real throughput every 30 min, but urlTest
# only sees latency. Rank candidates by latest probe speed and keep
# only the fastest TOP_N, so urlTest can only pick among fast nodes.
# Nodes with no probe data score 0 and rank last; they enter only if
# fewer than TOP_N candidates have real speeds.
if [ "$TOP_N" -lt 1 ] 2>/dev/null; then
    TOP_N=3
fi
if [ "$N_COUNT" -gt "$TOP_N" ]; then
    if [ -f "$PROBE_LOG" ]; then
        RANKED=""
        for n in $NODE_LIST; do
            LBL=$(uci -q get $CONFIG.$n.label)
            SPD=$(get_speed "$LBL")
            RANKED="$RANKED
$SPD $n"
        done
        SORTED=$(echo "$RANKED" | sed '/^$/d' | sort -k1,1 -nr)
        MAIN_N=$((TOP_N - 1))
        # airport-first: best airport score decides the mode
        BEST_AIRPORT=0
        for n in $NODE_LIST; do
            LBL=$(uci -q get $CONFIG.$n.label)
            if echo "$LBL" | grep -qiE '^(电信|移动|联通)-|(SJC|HKG|SIN|LAX|FRA)'; then
                SPD=$(get_speed "$LBL")
                BEST_AIRPORT=$(awk -v a="$BEST_AIRPORT" -v b="$SPD" 'BEGIN{print (b>a)?b:a}')
            fi
        done
        TOP_LIST=""
        PICKED=0
        if awk -v b="$BEST_AIRPORT" 'BEGIN{exit !(b>=3)}'; then
            log "[prune] airport-first mode (best airport $BEST_AIRPORT Mbps)"
            for n in $(echo "$SORTED" | awk '{print $2}'); do
                [ "$PICKED" -ge "$MAIN_N" ] && break
                LBL=$(uci -q get $CONFIG.$n.label)
                if echo "$LBL" | grep -qiE '^(电信|移动|联通)-|(SJC|HKG|SIN|LAX|FRA)'; then
                    SPD=$(get_speed "$LBL")
                    if awk -v b="$SPD" 'BEGIN{exit !(b>=1)}'; then
                        TOP_LIST="$TOP_LIST $n"
                        PICKED=$((PICKED + 1))
                    fi
                fi
            done
        fi
        # fill ranked slots only outside airport-first mode; in
        # airport-first mode a short group beats filler dead nodes
        if [ "$PICKED" -lt "$MAIN_N" ] && awk -v b="$BEST_AIRPORT" 'BEGIN{exit !(b<3)}'; then
            for n in $(echo "$SORTED" | awk '{print $2}'); do
                [ "$PICKED" -ge "$MAIN_N" ] && break
                case " $TOP_LIST " in *" $n "*) continue ;; esac
                TOP_LIST="$TOP_LIST $n"
                PICKED=$((PICKED + 1))
            done
        fi
        TOP_LIST="$(echo $TOP_LIST)"
        # discovery slot: first untested carrier/airport node
        DISC=""
        for n in $NODE_LIST; do
            case " $TOP_LIST " in *" $n "*) continue ;; esac
            LBL=$(uci -q get $CONFIG.$n.label)
            SPD=$(get_speed "$LBL")
            if [ "$SPD" = "0" ] && echo "$LBL" | grep -qiE '^(电信|移动|联通)-|(SJC|HKG|SIN|LAX|FRA)'; then
                DISC=$n
                break
            fi
        done
        if [ -n "$DISC" ]; then
            TOP_LIST="$TOP_LIST $DISC"
            log "[prune] discovery slot: $(uci -q get $CONFIG.$DISC.label) (untested)"
        else
            # no untested airport node: fill 5th slot, airport-only
            # when in airport-first mode
            for n in $(echo "$SORTED" | awk '{print $2}'); do
                case " $TOP_LIST " in *" $n "*) continue ;; esac
                if awk -v b="$BEST_AIRPORT" 'BEGIN{exit !(b>=3)}'; then
                    LBL=$(uci -q get $CONFIG.$n.label)
                    echo "$LBL" | grep -qiE '^(电信|移动|联通)-|(SJC|HKG|SIN|LAX|FRA)' || continue
                    SPD=$(get_speed "$LBL")
                    awk -v b="$SPD" 'BEGIN{exit !(b>=1)}' || continue
                fi
                TOP_LIST="$TOP_LIST $n"
                break
            done
        fi
        TOP_LIST="$(echo $TOP_LIST)"
        # v9.13 minimum group size 3: fill with next-best airport
        # nodes regardless of speed, then any node scoring >= 0
        KEPT_N=$(echo $TOP_LIST | wc -w)
        if [ "$KEPT_N" -lt 3 ]; then
            for n in $(echo "$SORTED" | awk '{print $2}'); do
                [ "$KEPT_N" -ge 3 ] && break
                case " $TOP_LIST " in *" $n "*) continue ;; esac
                LBL=$(uci -q get $CONFIG.$n.label)
                echo "$LBL" | grep -qiE '^(电信|移动|联通)-|(SJC|HKG|SIN|LAX|FRA)' || continue
                TOP_LIST="$TOP_LIST $n"
                KEPT_N=$((KEPT_N + 1))
                log "[prune] min-group fill (airport): $LBL"
            done
        fi
        if [ "$KEPT_N" -lt 3 ]; then
            for n in $(echo "$SORTED" | awk '{print $2}'); do
                [ "$KEPT_N" -ge 3 ] && break
                case " $TOP_LIST " in *" $n "*) continue ;; esac
                LBL=$(uci -q get $CONFIG.$n.label)
                SPD=$(get_speed "$LBL")
                awk -v b="$SPD" 'BEGIN{exit !(b>=0)}' || continue
                TOP_LIST="$TOP_LIST $n"
                KEPT_N=$((KEPT_N + 1))
                log "[prune] min-group fill (any): $LBL"
            done
        fi
        TOP_LIST="$(echo $TOP_LIST)"
        # v9.14 permanent Altare backup seat
        for n in $NODE_LIST; do
            LBL=$(uci -q get $CONFIG.$n.label)
            if [ "$LBL" = "Altare-SG-CF" ]; then
                case " $TOP_LIST " in
                    *" $n "*) ;;
                    *) TOP_LIST="$TOP_LIST $n"
                       log "[prune] backup seat: Altare-SG-CF" ;;
                esac
                break
            fi
        done
        TOP_LIST="$(echo $TOP_LIST)"
        if [ -n "$TOP_LIST" ]; then
            KEPT=$(echo $TOP_LIST | wc -w)
            DROPPED=$((N_COUNT - KEPT))
            log "[prune] keeping $KEPT by avg probe speed (last 3 runs, dropped $DROPPED):"
            for n in $TOP_LIST; do
                LBL=$(uci -q get $CONFIG.$n.label)
                SPD=$(get_speed "$LBL")
                log "  keep $LBL ($SPD Mbps)"
            done
            NODE_LIST="$TOP_LIST"
            N_COUNT=$KEPT
        else
            log "[prune] ranking failed, keeping all $N_COUNT nodes"
        fi
    else
        log "[prune] no probe log yet, keeping all $N_COUNT nodes"
    fi
fi

# ===== 2 confirm field exists (v7: recreate if missing, no longer fatal) =====
if ! uci -q show $CONFIG.$SECTION | grep -q "\.$OPT="; then
    log "[warn] $CONFIG.$SECTION.$OPT missing, will recreate it"
fi

# ===== 2.5 repair outbound selection (v9.5 self-heal) =====
# HomeProxy silently refuses to start when main_node is nil. A
# LuCI save can leave it that way while also deleting the group;
# rebuilding the group alone therefore does not restore service.
REPAIRED=0
ROUTING_MODE=$(uci -q get $CONFIG.$SECTION.routing_mode)
[ -z "$ROUTING_MODE" ] && ROUTING_MODE=bypass_mainland_china
if [ "$ROUTING_MODE" != "custom" ]; then
    MAIN_NODE=$(uci -q get $CONFIG.$SECTION.main_node)
    case "$MAIN_NODE" in
        ''|nil)
            log "[heal] main_node is ${MAIN_NODE:-missing}, restoring urltest"
            uci set $CONFIG.$SECTION.main_node='urltest'
            REPAIRED=1
            ;;
        urltest)
            ;;
        *)
            if ! uci -q get $CONFIG.$MAIN_NODE >/dev/null 2>&1; then
                log "[heal] main_node $MAIN_NODE no longer exists, restoring urltest"
                uci set $CONFIG.$SECTION.main_node='urltest'
                REPAIRED=1
            fi
            ;;
    esac
    MAIN_UDP_NODE=$(uci -q get $CONFIG.$SECTION.main_udp_node)
    case "$MAIN_UDP_NODE" in
        ''|nil)
            log "[heal] main_udp_node is ${MAIN_UDP_NODE:-missing}, restoring same"
            uci set $CONFIG.$SECTION.main_udp_node='same'
            REPAIRED=1
            ;;
    esac
    [ "$REPAIRED" -eq 1 ] && uci commit $CONFIG
fi

# ===== 3 write list if changed =====
CUR="$(uci -q get $CONFIG.$SECTION.$OPT | tr '\n' ' ')"
CUR="$(echo $CUR)"

CUR_SET=$(echo $CUR | tr ' ' '\n' | sort | tr '\n' ' ')
CUR_SET="$(echo $CUR_SET)"
NEW_SET=$(echo $NODE_LIST | tr ' ' '\n' | sort | tr '\n' ' ')
NEW_SET="$(echo $NEW_SET)"
if [ "$CUR_SET" = "$NEW_SET" ]; then
    log "[3/3] list already in sync ($N_COUNT nodes)"
    if [ "$DELETED" -gt 0 ] || [ "$REPAIRED" -eq 1 ] || \
       [ ! -f "$SBJSON" ] || ! pgrep -f sing-box >/dev/null 2>&1 || \
       ! outbounds_ok; then
        log "      but service needs restart (deleted=$DELETED repaired=$REPAIRED)"
        restart_homeproxy || exit 1
    fi
    exit 0
fi

uci -q delete $CONFIG.$SECTION.$OPT
for n in $NODE_LIST; do
    uci add_list $CONFIG.$SECTION.$OPT="$n"
done
uci commit $CONFIG
if ! uci -q show $CONFIG.$SECTION | grep -q "\.$OPT="; then
    log "[error] write did not stick, not restarting"
    exit 1
fi
log "[2/3] written: old $(echo $CUR | wc -w) -> new $N_COUNT"

restart_homeproxy || exit 1
log "=============================================="
log " sync done: deleted=$DELETED blocked=$BL_CNT urltest=$N_COUNT"
log "=============================================="
