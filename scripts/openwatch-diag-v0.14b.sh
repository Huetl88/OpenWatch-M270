#!/bin/sh
# OpenWatch M270 v0.14b diagnostic companion. BusyBox ash / POSIX sh.
# Changes only temporary diagnostic modes, never UCI or module settings.
set -eu

NET=${M270_SYS_NET:-/sys/class/net}
DIR=${M270_DIAG_DIR:-}
MODES='auto cpu0 cpu1 pin0 pin1 swap alternate hash0 alternate-hash0 bucket0 bucket1 bucket2 bucket3 bucket4 bucket5 bucket6 bucket7'
die() { echo "ERROR: $*" >&2; exit 1; }
usage() {
    cat <<'HELP'
OpenWatch M270 v0.14b
  state                        Hardware registers, links, bond, SerDes
  capture [directory]          Full diagnostic report incl. front ports, boot/MDIO
  snapshot [all]               Counters (default: CPU + Linux, all: front ports too)
  delta BEFORE AFTER           Counter differences (same boot, no resets)
  isolation                    Inspect hardware forwarding registers (not a traffic test)
  mode MODE                    Set temporary mode (local/serial console only)
  rx-test [PORT [PEER [COUNT]]]  Test auto, both CPU paths, pin, hash variants
  hash-sweep [PORT [PEER [COUNT]]]  Identify one of eight buckets
  mac-sweep [PORT [PEER [COUNT]]]   Vary temporary source MAC on test port
Defaults: lan2, 192.168.250.100, 10 pings. A VLAN interface is allowed
for RX/hash tests. All state-changing tests require a local console.
Never run tests on a production firewall. All modes (case sensitive):
auto cpu0 cpu1 pin0 pin1 swap alternate hash0 alternate-hash0 bucket0..bucket7
HELP
}
discover() {
    if [ -z "$DIR" ]; then
        for d in /sys/bus/mdio_bus/devices/*/m270_diag; do
            [ -r "$d/state" ] || continue
            [ -z "$DIR" ] || die "Multiple devices; set M270_DIAG_DIR"
            DIR=$d
        done
    fi
    [ -n "$DIR" ] && [ -r "$DIR/state" ] || die "v0.14b sysfs group not found"
}
local_console() {
    [ "$(id -u)" = 0 ] || die "Run as root"
    [ -z "${SSH_CONNECTION:-}${SSH_TTY:-}${SSH_CLIENT:-}" ] ||
        die "Operation can interrupt networking. Use the serial/local console."
}
mode_valid() {
    case " $MODES " in *" $1 "*) [ -n "$1" ];; *) return 1;; esac
}
set_mode() {
    mode_valid "$1" || die "Unknown mode: $1"
    printf '%s\n' "$1" > "$DIR/rx_mode" || return 1
    actual=$(cat "$DIR/rx_mode") || return 1
    [ "$actual" = "$1" ] || { echo "Expected $1, got $actual" >&2; return 1; }
}
state() {
    cat "$DIR/state" || return 1
    echo '--- SerDes ---'
    cat "$DIR/serdes" || echo 'SerDes read failed'
    echo '--- Links ---'
    ip -d link show || ip link show || :
    if [ -r /proc/net/bonding/bond0 ]; then
        echo '--- Bond ---'
        cat /proc/net/bonding/bond0
    fi
}
switch_parse() {
    awk '
      /^p[0-9]+ / {
        for(i=2;i<=NF;i++){
          split($i,a,"=")
          if(a[2] !~ /^[0-9]+$/) { bad=1; continue }
          print "sw." $1 "." a[1], a[2], (a[1]=="in_good_octets" || a[1]=="out_octets") ? 64 : 32
          n++
        }
      }
      END { if (bad || !n) exit 1 }
    ' "$1"
}
snapshot() (
    temp=$(mktemp -d) || exit 1
    trap 'rm -rf "$temp"' EXIT
    cat "$DIR/cpu_stats" > "$temp/cpu" || exit 1
    grep -q '^p9 ' "$temp/cpu" && grep -q '^p10 ' "$temp/cpu" || exit 1
    switch_parse "$temp/cpu" || exit 1
    if [ "${1:-}" = all ]; then
        cat "$DIR/front_stats" > "$temp/front" || exit 1
        cat "$DIR/front_stats_hi" > "$temp/front_hi" || exit 1
        for p in 1 2 3 4; do grep -q "^p$p " "$temp/front" || exit 1; done
        for p in 5 6 7 8; do grep -q "^p$p " "$temp/front_hi" || exit 1; done
        switch_parse "$temp/front" && switch_parse "$temp/front_hi" || exit 1
    fi
    for p in eth0 eth1 bond0 lan1 lan2 lan3 lan4 lan5 lan6 lan7 lan8; do
        [ -d "$NET/$p/statistics" ] || continue
        for k in rx_packets tx_packets rx_bytes tx_bytes rx_errors tx_errors rx_dropped tx_dropped rx_crc_errors rx_missed_errors multicast; do
            [ -r "$NET/$p/statistics/$k" ] || continue
            value=$(cat "$NET/$p/statistics/$k") || exit 1
            case "$value" in ''|*[!0-9]*) exit 1;; esac
            printf 'linux.%s.%s %s 64\n' "$p" "$k" "$value"
        done
    done
    if [ -r /proc/sys/kernel/random/boot_id ]; then
        printf '# boot_id %s\n' "$(cat /proc/sys/kernel/random/boot_id)"
    fi
)
delta() {
    [ -r "$1" ] && [ -r "$2" ] || die "snapshot file missing"
    awk '
      FNR==NR {
        if ($1=="#" && $2=="boot_id") boot=$3
        else if (NF==3 && $1!="#") { prev[$1]=$2; bits[$1]=$3 }
        next
      }
      $1=="#" && $2=="boot_id" { if(boot!="" && boot!=$3) different=1; next }
      $1 in prev {
        v=$2-prev[$1]; note=""
        if(v<0 && bits[$1]==32) { v+=4294967296; note=" (possible wrap/reset)" }
        if(v<0) { print $1 ": RESET/INVALID"; next }
        printf "%-36s +%.0f%s\n",$1,v,note
        n++
      }
      END {
        if(different) { print "ERROR: snapshots from different boots"; exit 1 }
        if(!n) exit 1
      }' "$1" "$2"
}
check_ready() {
    cat "$DIR/state" > "$LOG/preflight.txt" || die 'hardware readback failed'
    grep -q 'dual=1 ready=1 faulted=0' "$LOG/preflight.txt" ||
        die 'Both CPU links must be active in the same LAG. See preflight.txt.'
}
check_args() {
    PORT=${1:-lan2}; PEER=${2:-192.168.250.100}; COUNT=${3:-10}
    case "$PORT" in lan[1-8]|lan[1-8].[0-9]*) ;; *) die "Use lan1..lan8 or VLAN subinterface";; esac
    case "$PORT" in *[!a-z0-9.]*) die "Invalid port";; esac
    case "$PEER" in ''|*[!0-9.]*) die "Use IPv4 address";; esac
    case "$COUNT" in ''|*[!0-9]*) die "Invalid ping count";; esac
    [ "$COUNT" -ge 1 ] && [ "$COUNT" -le 1000 ] || die "Count must be 1..1000"
    [ -d "$NET/$PORT" ] || die "$PORT not present"
    [ "$(cat "$NET/$PORT/carrier" 2>/dev/null || echo 0)" = 1 ] ||
        die "$PORT has no carrier"
}
cleanup() {
    rc=$?
    trap - EXIT HUP INT TERM
    if [ "${MAC_CHANGED:-0}" = 1 ]; then
        echo "Restoring $PORT MAC $ORIG" >&2
        if ! ip link set dev "$PORT" down ||
           ! ip link set dev "$PORT" address "$ORIG" ||
           ! ip link set dev "$PORT" up; then
            echo "ERROR: MAC restore failed; repair via console" >&2
            rc=1
        elif wait_carrier; then
            ping -I "$PORT" -c 1 -W 2 "$PEER" >/dev/null 2>&1 || :
        else
            echo "WARNING: original MAC restored but no carrier" >&2
        fi
    fi
    if [ "${RESTORE:-0}" = 1 ]; then
        if set_mode auto; then echo 'RX mode restored: auto' >&2
        else echo 'ERROR: auto restore failed; inspect log; reboot required' >&2; rc=1
        fi
    fi
    [ -z "${LOG:-}" ] || echo "Logs: $LOG" >&2
    exit "$rc"
}
start_test() {
    local_console
    check_args "$@"
    LOG=$(mktemp -d /tmp/openwatch-v014b.XXXXXX) || die 'mktemp failed'
    check_ready
    RESTORE=1
    MAC_CHANGED=0
    trap cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    trap 'exit 129' HUP
    echo "Log directory: $LOG"
}
trial() {
    label=$1
    cat "$DIR/state" > "$LOG/$label.state" || die "state read failed: $label"
    snapshot > "$LOG/$label.before" || die "counter read failed: $label"
    if ping -I "$PORT" -c "$COUNT" -W 2 "$PEER" > "$LOG/$label.ping" 2>&1; then
        echo 'Ping: success'
    else
        echo 'Ping: failed or partial (diagnostic result)'
    fi
    cat "$LOG/$label.ping"
    snapshot > "$LOG/$label.after" || die "counter read failed: $label"
    delta "$LOG/$label.before" "$LOG/$label.after" > "$LOG/$label.delta" || die "delta failed"
    grep -E '^sw\.p(9|10)\.(out_unicast|in_unicast|out_octets|in_good_octets|out_fcs_error|in_fcs_error|in_discards) |^linux\.eth[01]\.(rx_packets|tx_packets|rx_errors|tx_errors|rx_dropped|rx_crc_errors) ' "$LOG/$label.delta" || :
    printf 'Mode after test: %s\n' "$(cat "$DIR/rx_mode")"
}
wait_carrier() {
    i=0
    while [ "$i" -lt 20 ]; do
        if [ "$(cat "$NET/$PORT/carrier" 2>/dev/null || echo 0)" = 1 ]; then
            sleep 2
            return 0
        fi
        sleep 1
        i=$((i+1))
    done
    return 1
}
capture() {
    LOG=${1:-$(mktemp -d /tmp/openwatch-v014b-capture.XXXXXX)}
    mkdir -p "$LOG" || die "cannot create directory"
    state > "$LOG/state.txt" 2>&1 || echo 'State collection incomplete' >&2
    snapshot all > "$LOG/counters.txt" || echo 'Counter collection incomplete' >&2
    { uname -a; cat /proc/uptime; ip addr show; ip route show; } > "$LOG/system.txt" 2>&1
    { for p in /sys/module/ixgbe/parameters/m270*; do
        [ -r "$p" ] || continue
        echo "--- $p"; cat "$p"
      done
    } > "$LOG/mdio.txt" 2>&1
    dmesg > "$LOG/dmesg.txt" 2>&1 || :
    if command -v bridge >/dev/null 2>&1; then
        { bridge link show; bridge vlan show; bridge fdb show; } > "$LOG/bridge.txt" 2>&1 || :
    fi
    if command -v ethtool >/dev/null 2>&1; then
        { for p in eth0 eth1; do echo "--- $p"; ethtool "$p"; ethtool -k "$p"; ethtool -S "$p"; done; } > "$LOG/ethtool.txt" 2>&1 || :
    fi
    if command -v devlink >/dev/null 2>&1; then
        devlink region show > "$LOG/devlink.txt" 2>&1 || :
    fi
    echo "Logs: $LOG"
}

cmd=${1:-help}
[ "$#" -eq 0 ] || shift
case "$cmd" in
    help|-h|--help) usage; exit 0;;
    delta) [ "$#" = 2 ] || die 'delta BEFORE AFTER'; delta "$@"; exit $?;;
esac
discover
case "$cmd" in
    state) state;;
    capture) capture "$@";;
    snapshot) snapshot "$@";;
    isolation)
        tmp=$(mktemp); trap 'rm -f "$tmp"' EXIT
        cat "$DIR/state" > "$tmp" || die 'register read failed'
        cat "$tmp"
        grep -q '^isolation_registers=pass ' "$tmp" || die 'unexpected forwarding registers'
        echo "Register check only; separate physical inter-port traffic test still required.";;
    mode)
        [ "$#" = 1 ] || die 'mode MODE'
        local_console; set_mode "$1" || die 'mode rejected; inspect dmesg and state';;
    rx-test|hash-sweep)
        start_test "$@"
        if [ "$cmd" = rx-test ]; then list='auto cpu0 cpu1 pin0 pin1 swap alternate hash0 alternate-hash0'
        else list='auto bucket0 bucket1 bucket2 bucket3 bucket4 bucket5 bucket6 bucket7'; fi
        for m in $list; do
            echo "=== $m ==="
            set_mode "$m" || die "mode $m failed hardware readback"
            sleep 1
            trial "$m"
            [ "$(cat "$DIR/rx_mode")" = "$m" ] || die 'Link/topology changed during trial'
        done;;
    mac-sweep)
        start_test "$@"
        case "$PORT" in lan[1-8]) ;; *) die 'MAC sweep requires physical lan port';; esac
        [ ! -e "$NET/$PORT/master" ] || die 'Port is in a bridge/bond; use a standalone test port'
        ORIG=$(cat "$NET/$PORT/address")
        set_mode auto || die 'auto restore failed'
        MAC_CHANGED=1
        # Different locally-administered unicast MACs. Change only this lab port.
        for suffix in 00 01 02 03 04 05 06 07 08 10 20 40 80 55 aa ff; do
            echo "=== MAC 02:27:00:00:00:$suffix ==="
            ip link set dev "$PORT" down
            ip link set dev "$PORT" address "02:27:00:00:00:$suffix"
            ip link set dev "$PORT" up
            wait_carrier || die 'physical link did not return'
            # Allow the peer to learn the new source MAC, then measure.
            ping -I "$PORT" -c 1 -W 2 "$PEER" >/dev/null 2>&1 || :
            trial "mac-$suffix"
        done;;
    *) usage; exit 1;;
esac
