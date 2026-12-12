#!/bin/sh
# homeproxy_guard.sh v1.2 (v1.1 + MIN_URLS 3->2: user intentionally keeps 2 subscriptions)
#
# Guards against subscription nodes vanishing as a batch.
# Seen 2026-12-11: all airport SJC/HKG/SIN/LAX nodes were gone
# from UCI while the 3 subscription URLs remained. The official
# updater preserves nodes on an empty fetch, but a LuCI delete,
# a changed URL (old grouphash), or a partial fetch can still
# remove a whole subscription.
#
# Healthy (airport labels >= 8, total nodes >= 220, URLs >= 3):
# refresh a last-good config copy when it changed.
# Unhealthy: try the official subscription update at most once
# per 6 hours; if still unhealthy, merge only the missing node
# sections back from last-good (current settings, URLs, manual
# nodes and surviving subscription nodes are preserved), then
# run sync. Fewer than 3 URLs is treated as intentional and
# left alone.
#
# Cron: 10,40 * * * * /usr/bin/homeproxy_guard.sh
# The last-good file contains subscription URLs: keep it 600.

CONFIG_FILE=${CONFIG_FILE:-/etc/config/homeproxy}
LASTGOOD=${LASTGOOD:-/mnt/data/homeproxy.lastgood}
LOG=${LOG:-/mnt/data/homeproxy_guard.log}
STATE=${STATE:-/mnt/data/homeproxy_guard.lastupdate}
UPDATE_CMD=${UPDATE_CMD:-/etc/homeproxy/scripts/update_subscriptions.uc}
SYNC_CMD=${SYNC_CMD:-/usr/bin/sync_urltest.sh}
VALIDATE_CMD=${VALIDATE_CMD:-uci show homeproxy}
LOCK=${LOCK:-/tmp/homeproxy_guard.lock}
BEFORE=${BEFORE:-/mnt/data/homeproxy.before-guard}
MIN_AIRPORT=8
MIN_TOTAL=220
MIN_URLS=2
UPDATE_COOLDOWN=21600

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

if [ -f "$LOCK" ]; then
    LPID=$(cat "$LOCK" 2>/dev/null)
    if [ -n "$LPID" ] && kill -0 "$LPID" 2>/dev/null; then
        log "[lock] another guard (pid $LPID) in progress, exit"
        exit 0
    fi
fi
echo $$ > "$LOCK"
trap 'rm -f "$LOCK"' EXIT

count_nodes() {
    c=$(grep -c "^config node " "$CONFIG_FILE" 2>/dev/null); echo "${c:-0}"
}
count_airport() {
    grep -E "option label '.*(SJC|HKG|SIN|LAX)" "$CONFIG_FILE" 2>/dev/null | wc -l
}
count_urls() {
    c=$(grep -c "list subscription_url " "$CONFIG_FILE" 2>/dev/null); echo "${c:-0}"
}
healthy() {
    [ "$(count_airport)" -ge "$MIN_AIRPORT" ] && \
    [ "$(count_nodes)" -ge "$MIN_TOTAL" ] && \
    [ "$(count_urls)" -ge "$MIN_URLS" ]
}
save_lastgood() {
    if [ ! -f "$LASTGOOD" ] || ! cmp -s "$CONFIG_FILE" "$LASTGOOD"; then
        cp "$CONFIG_FILE" "$LASTGOOD.tmp" && chmod 600 "$LASTGOOD.tmp" && \
            mv "$LASTGOOD.tmp" "$LASTGOOD"
        log "[guard] healthy: nodes=$(count_nodes) airport=$(count_airport) urls=$(count_urls), last-good refreshed"
    else
        log "[guard] healthy: nodes=$(count_nodes) airport=$(count_airport) urls=$(count_urls)"
    fi
}

if [ -z "$SKIP_PROCESS_CHECK" ] && pgrep -f update_subscriptions.uc >/dev/null 2>&1; then
    log "[guard] subscription update already running, skip"
    exit 0
fi

if healthy; then
    save_lastgood
    exit 0
fi

URLS=$(count_urls)
log "[guard] UNHEALTHY: nodes=$(count_nodes) airport=$(count_airport) urls=$URLS"
if [ "$URLS" -lt "$MIN_URLS" ]; then
    log "[guard] fewer than $MIN_URLS subscription URLs, treating as intentional"
    exit 0
fi

NOW=$(date +%s)
LAST=0
[ -f "$STATE" ] && LAST=$(cat "$STATE" 2>/dev/null)
case "$LAST" in ''|*[!0-9]*) LAST=0 ;; esac
if [ $((NOW - LAST)) -ge "$UPDATE_COOLDOWN" ]; then
    echo "$NOW" > "$STATE"
    log "[guard] trying official subscription update"
    $UPDATE_CMD >/tmp/homeproxy_guard_update.out 2>&1
    log "[guard] after update: nodes=$(count_nodes) airport=$(count_airport)"
    if healthy; then
        $SYNC_CMD
        save_lastgood
        exit 0
    fi
else
    log "[guard] update cooldown active, going straight to last-good"
fi

if [ ! -f "$LASTGOOD" ]; then
    log "[error] no last-good backup to restore from"
    exit 1
fi

MISSING=/tmp/homeproxy_guard_missing.txt
COUNTFILE=/tmp/homeproxy_guard_count.txt
awk '
    FNR == NR {
        if ($1 == "config" && $2 == "node") {
            id = $3; gsub(/\047/, "", id); have[id] = 1
        }
        next
    }
    function flush() {
        if (block != "" && !(id in have)) {
            printf "%s\n", block; restored++
        }
    }
    /^config / {
        flush(); block = ""; id = ""
        if ($2 == "node") {
            id = $3; gsub(/\047/, "", id); block = $0 "\n"
        }
        next
    }
    { if (block != "") block = block $0 "\n" }
    END { flush(); print restored + 0 > "/dev/stderr" }
' "$CONFIG_FILE" "$LASTGOOD" > "$MISSING" 2> "$COUNTFILE"
RESTORED=$(cat "$COUNTFILE" 2>/dev/null)
case "$RESTORED" in ''|*[!0-9]*) RESTORED=0 ;; esac

if [ "$RESTORED" -eq 0 ]; then
    log "[error] last-good has no missing node sections"
    exit 1
fi

cp "$CONFIG_FILE" "$BEFORE" 2>/dev/null
cat "$MISSING" >> "$CONFIG_FILE"
if ! $VALIDATE_CMD >/dev/null 2>&1; then
    log "[error] merged config failed validation, rolling back"
    cp "$BEFORE" "$CONFIG_FILE"
    exit 1
fi
log "[guard] restored $RESTORED missing node(s): nodes=$(count_nodes) airport=$(count_airport)"
$SYNC_CMD
if healthy; then
    save_lastgood
fi
exit 0
