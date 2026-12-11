#!/bin/bash
set -euo pipefail

IDLE_DURATION=75
DURATION=45
BROWSE_DURATION=45
BROWSE_URL="https://example.com"
IF_NAME=""
PHONE_MAC=""
PKG="com.gemnium.browser"
ADB_SERIAL=""
MANUAL=0
REDACT=0

usage() {
    cat <<EOF
Usage: $(basename "$0") [options] [coldstart_seconds]

Captures an idle Android baseline, a cold-start Gemnium trace, and a live
navigation trace over a local Wi-Fi hotspot, then diffs DNS queries, DNS
answers, TLS/QUIC SNI hostnames, and outbound endpoints. Uses ADB automatically
when a device is attached.

Options:
  -i, --interface <iface>        Wi-Fi hotspot interface (default: auto-detect via nmcli)
  -m, --mac <mac>                Target device MAC address (default: auto-detect via ARP/DHCP)
  -I, --idle-duration <seconds>  Idle baseline duration, >= 10 (default: 75)
  -d, --duration <seconds>       Cold-start capture duration, >= 10 (default: 45)
  -b, --browse-duration <sec>    Live browsing capture duration, >= 10 (default: 45)
  -u, --url <url>                Target URL for live navigation phase (default: https://example.com)
  -p, --package <pkg>            Android package name (default: com.gemnium.browser)
  -s, --serial <serial>          ADB device serial (default: auto-detect, prefers USB)
      --manual                   Force manual prompts instead of ADB automation
      --redact                   Mask device MAC and IP in the generated audit-report.txt
  -h, --help                     Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        -i|--interface)
            IF_NAME="${2:-}"
            shift 2
            ;;
        -m|--mac)
            PHONE_MAC="${2:-}"
            shift 2
            ;;
        -I|--idle-duration)
            IDLE_DURATION="${2:-}"
            shift 2
            ;;
        -d|--duration)
            DURATION="${2:-}"
            shift 2
            ;;
        -b|--browse-duration)
            BROWSE_DURATION="${2:-}"
            shift 2
            ;;
        -u|--url)
            BROWSE_URL="${2:-}"
            shift 2
            ;;
        -p|--package)
            PKG="${2:-}"
            shift 2
            ;;
        -s|--serial)
            ADB_SERIAL="${2:-}"
            shift 2
            ;;
        --manual)
            MANUAL=1
            shift
            ;;
        --redact)
            REDACT=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        [0-9]*)
            DURATION="$1"
            shift
            ;;
        *)
            echo "Unknown argument: $1" >&2
            usage >&2
            exit 1
            ;;
    esac
done

for val in "$IDLE_DURATION" "$DURATION" "$BROWSE_DURATION"; do
    if ! [[ "$val" =~ ^[0-9]+$ ]] || [[ "$val" -lt 10 ]]; then
        echo "Error: all capture durations must be integers >= 10." >&2
        exit 1
    fi
done

BROWSE_HOST=$(printf '%s' "$BROWSE_URL" | sed -E 's#^[a-zA-Z]+://##; s#[/?#:].*$##' | tr '[:upper:]' '[:lower:]')
if [[ -z "$BROWSE_HOST" ]]; then
    echo "Error: could not extract hostname from --url '$BROWSE_URL'." >&2
    exit 1
fi

for cmd in tcpdump ip awk; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "Missing required command: $cmd" >&2
        exit 1
    fi
done

USE_ADB=0
ADB_WIFI_PORT=""
if [[ "$MANUAL" -eq 0 ]] && command -v adb >/dev/null 2>&1; then
    if [[ -z "$ADB_SERIAL" ]]; then
        mapfile -t ADB_DEVICES < <(adb devices | awk 'NR>1 && $2=="device" {print $1}')
        for dev in "${ADB_DEVICES[@]}"; do
            if [[ "$dev" != *:* ]]; then
                ADB_SERIAL="$dev"
                break
            fi
        done
        if [[ -z "$ADB_SERIAL" ]] && [[ "${#ADB_DEVICES[@]}" -gt 0 ]]; then
            ADB_SERIAL="${ADB_DEVICES[0]}"
        fi
    fi

    if [[ -n "$ADB_SERIAL" ]]; then
        if adb -s "$ADB_SERIAL" shell pm path "$PKG" >/dev/null 2>&1; then
            USE_ADB=1
            if [[ "$ADB_SERIAL" =~ ^([0-9]+\.[0-9]+\.[0-9]+\.[0-9]+):([0-9]+)$ ]]; then
                ADB_WIFI_PORT="${BASH_REMATCH[2]}"
                echo "[!] Wireless ADB detected ($ADB_SERIAL). USB ADB is cleaner so ADB packets stay off the Wi-Fi trace."
            fi
        else
            echo "[!] ADB device '$ADB_SERIAL' found, but '$PKG' is not installed on it; falling back to manual mode."
        fi
    fi
fi

STAMP="$(date +%Y%m%d-%H%M%S)"
OUT_DIR="$HOME/gemnium-audit-$STAMP"
TMP_BASE="/tmp/gemnium_baseline_$$.pcap"
TMP_COLD="/tmp/gemnium_coldstart_$$.pcap"
TMP_BROWSE="/tmp/gemnium_browse_$$.pcap"

ORIG_SCREEN_TIMEOUT=""
ORIG_STAY_ON=""
ORIG_GNOME_IDLE=""

disable_screensaver() {
    if [[ "$USE_ADB" -eq 1 ]] && [[ -n "$ADB_SERIAL" ]]; then
        ORIG_SCREEN_TIMEOUT=$(adb -s "$ADB_SERIAL" shell settings get system screen_off_timeout 2>/dev/null | tr -d '\r' || true)
        ORIG_STAY_ON=$(adb -s "$ADB_SERIAL" shell settings get global stay_on_while_plugged_in 2>/dev/null | tr -d '\r' || true)
        if [[ "$ORIG_SCREEN_TIMEOUT" =~ ^[0-9]+$ ]]; then
            adb -s "$ADB_SERIAL" shell settings put system screen_off_timeout 600000 >/dev/null 2>&1 || true
        else
            ORIG_SCREEN_TIMEOUT=""
        fi
        if [[ "$ORIG_STAY_ON" =~ ^[0-9]+$ ]]; then
            adb -s "$ADB_SERIAL" shell svc power stayon true >/dev/null 2>&1 || true
        else
            ORIG_STAY_ON=""
        fi
        adb -s "$ADB_SERIAL" shell input keyevent KEYCODE_WAKEUP >/dev/null 2>&1 || true
    fi

    if command -v gsettings >/dev/null 2>&1 && [[ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]]; then
        ORIG_GNOME_IDLE=$(gsettings get org.gnome.desktop.session idle-delay 2>/dev/null || true)
        if [[ "$ORIG_GNOME_IDLE" =~ ^uint32\ [0-9]+$ ]]; then
            gsettings set org.gnome.desktop.session idle-delay 0 >/dev/null 2>&1 || true
        else
            ORIG_GNOME_IDLE=""
        fi
    fi
}

restore_screensaver() {
    if [[ -n "$ADB_SERIAL" ]]; then
        if [[ -n "$ORIG_SCREEN_TIMEOUT" ]]; then
            adb -s "$ADB_SERIAL" shell settings put system screen_off_timeout "$ORIG_SCREEN_TIMEOUT" >/dev/null 2>&1 || true
            ORIG_SCREEN_TIMEOUT=""
        fi
        if [[ -n "$ORIG_STAY_ON" ]]; then
            adb -s "$ADB_SERIAL" shell settings put global stay_on_while_plugged_in "$ORIG_STAY_ON" >/dev/null 2>&1 || true
            ORIG_STAY_ON=""
        fi
    fi

    if [[ -n "$ORIG_GNOME_IDLE" ]] && command -v gsettings >/dev/null 2>&1; then
        gsettings set org.gnome.desktop.session idle-delay "$ORIG_GNOME_IDLE" >/dev/null 2>&1 || true
        ORIG_GNOME_IDLE=""
    fi
}

cleanup() {
    restore_screensaver
    sudo rm -f "$TMP_BASE" "$TMP_COLD" "$TMP_BROWSE" 2>/dev/null || true
}
trap cleanup EXIT INT TERM

if [[ -z "$IF_NAME" ]]; then
    if ! command -v nmcli >/dev/null 2>&1; then
        echo "Error: nmcli not found; specify hotspot interface with -i <iface>." >&2
        exit 1
    fi
    IF_NAME=$(nmcli -t -f DEVICE,TYPE device | awk -F: '$2=="wifi" && $1 !~ /^p2p-dev-/{print $1; exit}')
fi

if [[ -z "$IF_NAME" ]]; then
    echo "Error: No Wi-Fi interface found on this machine." >&2
    exit 1
fi

if ! ip -4 addr show dev "$IF_NAME" | grep -q "inet "; then
    echo "Error: $IF_NAME has no IPv4 address assigned. Start your hotspot first." >&2
    exit 1
fi

PHONE_IP=""
if [[ -n "$PHONE_MAC" ]]; then
    PHONE_IP=$(ip -4 neigh show dev "$IF_NAME" | awk -v m="${PHONE_MAC,,}" 'tolower($0) ~ m {print $1; exit}')
    PHONE_IP="${PHONE_IP:-unknown}"
else
    echo "[*] Looking for connected phone on $IF_NAME..."
    while [[ -z "$PHONE_MAC" ]]; do
        read -r PHONE_IP PHONE_MAC < <(
            ip -4 neigh show dev "$IF_NAME" | awk '
                $1 !~ /^169\.254\./ && $0 !~ /FAILED|INCOMPLETE/ {
                    mac=""
                    for (i=1; i<=NF; i++) if ($i == "lladdr") mac=$(i+1)
                    if (mac ~ /^([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}$/) {
                        print $1, mac
                        exit
                    }
                }
            '
        ) || true

        if [[ -z "$PHONE_MAC" ]]; then
            LEASE_FILE="/var/lib/NetworkManager/dnsmasq-${IF_NAME}.leases"
            if sudo test -s "$LEASE_FILE"; then
                LEASE_LINE=$(sudo tail -n 1 "$LEASE_FILE")
                PHONE_MAC=$(awk '{print $2}' <<<"$LEASE_LINE")
                PHONE_IP=$(awk '{print $3}' <<<"$LEASE_LINE")
            fi
        fi

        [[ -n "$PHONE_MAC" ]] && break
        sleep 1
    done
fi

if [[ ! "$PHONE_MAC" =~ ^([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}$ ]]; then
    echo "Error: Invalid MAC address (IP='$PHONE_IP', MAC='$PHONE_MAC')." >&2
    exit 1
fi

adb_stop_pkg() {
    adb -s "$ADB_SERIAL" shell am force-stop "$PKG" >/dev/null
}

adb_launch_pkg() {
    local activity
    activity=$(adb -s "$ADB_SERIAL" shell cmd package resolve-activity --brief "$PKG" 2>/dev/null | tr -d '\r' | tail -n 1)
    if [[ "$activity" == */* ]]; then
        adb -s "$ADB_SERIAL" shell am start -n "$activity" >/dev/null
    else
        adb -s "$ADB_SERIAL" shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
    fi
}

adb_open_url() {
    local url="$1"
    adb -s "$ADB_SERIAL" shell am start -a android.intent.action.VIEW -d "$url" "$PKG" >/dev/null
}

echo "[+] Locked onto device on $IF_NAME: IP=$PHONE_IP  MAC=$PHONE_MAC"
if [[ "$USE_ADB" -eq 1 ]]; then
    echo "[+] ADB automation enabled: serial=$ADB_SERIAL  package=$PKG"
else
    echo "[*] ADB device not detected; running in manual prompt mode."
fi
disable_screensaver
echo "[*] Screen sleep/screensaver temporarily inhibited for audit run."
mkdir -p "$OUT_DIR"

echo
echo "================================================================"
echo " STEP 1 OF 3: IDLE BASELINE (${IDLE_DURATION}s)"
if [[ "$USE_ADB" -eq 1 ]]; then
    echo " Force-stopping $PKG via ADB and settling for 2s..."
    echo "================================================================"
    adb_stop_pkg
    sleep 2
else
    echo " Make sure Gemnium is FORCE-STOPPED / CLOSED on the device."
    echo "================================================================"
    read -r -p "Press ENTER to start baseline capture..."
fi

sudo timeout -s INT "$IDLE_DURATION" tcpdump -i "$IF_NAME" -U -s 0 -w "$TMP_BASE" "ether host $PHONE_MAC" &
CAP_PID=$!
sleep 1.5
echo "[*] Capturing Android baseline traffic for ${IDLE_DURATION}s... leave the device alone."
wait "$CAP_PID" || true

if ! sudo test -f "$TMP_BASE"; then
    echo "Error: tcpdump failed to create $TMP_BASE" >&2
    exit 1
fi

sudo cp "$TMP_BASE" "$OUT_DIR/baseline.pcap"
sudo chown "$(id -un):$(id -gn)" "$OUT_DIR/baseline.pcap"
echo "[+] Baseline saved to $OUT_DIR/baseline.pcap"

echo
echo "================================================================"
echo " STEP 2 OF 3: GEMNIUM COLD START (${DURATION}s)"
if [[ "$USE_ADB" -eq 1 ]]; then
    echo " Arming capture, then cold-launching $PKG via ADB..."
    echo "================================================================"
    adb_stop_pkg
    sleep 1
    sudo timeout -s INT "$DURATION" tcpdump -i "$IF_NAME" -U -s 0 -w "$TMP_COLD" "ether host $PHONE_MAC" &
    CAP_PID=$!
    sleep 1.5
    echo "[*] Launching $PKG now and capturing for ${DURATION}s..."
    adb_launch_pkg
else
    echo " Keep Gemnium CLOSED until the capture arms in 2 seconds."
    echo "================================================================"
    read -r -p "Press ENTER to arm cold-start capture..."

    sudo timeout -s INT "$DURATION" tcpdump -i "$IF_NAME" -U -s 0 -w "$TMP_COLD" "ether host $PHONE_MAC" &
    CAP_PID=$!
    sleep 1.5

    printf '\a'
    echo
    echo "****************************************************************"
    echo "  >>> OPEN GEMNIUM ON THE DEVICE RIGHT NOW! <<<"
    echo "  Let it settle on the blank New Tab Page. Do NOT browse."
    echo "  Capturing for ${DURATION}s..."
    echo "****************************************************************"
    echo
fi

wait "$CAP_PID" || true

if ! sudo test -f "$TMP_COLD"; then
    echo "Error: tcpdump failed to create $TMP_COLD" >&2
    exit 1
fi

sudo cp "$TMP_COLD" "$OUT_DIR/coldstart.pcap"
sudo chown "$(id -un):$(id -gn)" "$OUT_DIR/coldstart.pcap"
echo "[+] Cold-start capture saved to $OUT_DIR/coldstart.pcap"

echo
echo "================================================================"
echo " STEP 3 OF 3: LIVE NAVIGATION (${BROWSE_DURATION}s -> $BROWSE_URL)"
if [[ "$USE_ADB" -eq 1 ]]; then
    echo " Arming capture, then opening $BROWSE_URL via ADB VIEW intent..."
    echo "================================================================"
    sudo timeout -s INT "$BROWSE_DURATION" tcpdump -i "$IF_NAME" -U -s 0 -w "$TMP_BROWSE" "ether host $PHONE_MAC" &
    CAP_PID=$!
    sleep 1.5
    echo "[*] Navigating to $BROWSE_URL and capturing for ${BROWSE_DURATION}s..."
    adb_open_url "$BROWSE_URL"
else
    echo " Keep Gemnium on the blank New Tab Page until capture arms."
    echo "================================================================"
    read -r -p "Press ENTER to arm live navigation capture..."

    sudo timeout -s INT "$BROWSE_DURATION" tcpdump -i "$IF_NAME" -U -s 0 -w "$TMP_BROWSE" "ether host $PHONE_MAC" &
    CAP_PID=$!
    sleep 1.5

    printf '\a'
    echo
    echo "****************************************************************"
    echo "  >>> NAVIGATE TO: $BROWSE_URL <<<"
    echo "  Open $BROWSE_URL in Gemnium now and let it finish loading."
    echo "  Capturing for ${BROWSE_DURATION}s..."
    echo "****************************************************************"
    echo
fi

wait "$CAP_PID" || true

if ! sudo test -f "$TMP_BROWSE"; then
    echo "Error: tcpdump failed to create $TMP_BROWSE" >&2
    exit 1
fi

sudo cp "$TMP_BROWSE" "$OUT_DIR/browse.pcap"
sudo chown "$(id -un):$(id -gn)" "$OUT_DIR/browse.pcap"
echo "[+] Live navigation capture saved to $OUT_DIR/browse.pcap"

if command -v tshark >/dev/null 2>&1; then
    REPORT="$OUT_DIR/audit-report.txt"
    extract_domains() {
        local pcap="$1"
        {
            tshark -r "$pcap" -Y "dns.qry.name" -T fields -e dns.qry.name 2>/dev/null
            tshark -r "$pcap" -Y "tls.handshake.extensions_server_name" -T fields -e tls.handshake.extensions_server_name 2>/dev/null
        } | tr '[:upper:]' '[:lower:]' | sed '/^$/d' | sort -u
    }

    extract_domains "$OUT_DIR/baseline.pcap" > "$OUT_DIR/domains-baseline.txt"
    extract_domains "$OUT_DIR/coldstart.pcap" > "$OUT_DIR/domains-coldstart.txt"
    extract_domains "$OUT_DIR/browse.pcap" > "$OUT_DIR/domains-browse.txt"
    sort -u "$OUT_DIR/domains-coldstart.txt" "$OUT_DIR/domains-browse.txt" > "$OUT_DIR/domains-all-gemnium.txt"

    comm -13 "$OUT_DIR/domains-baseline.txt" "$OUT_DIR/domains-coldstart.txt" > "$OUT_DIR/domains-new-coldstart.txt"
    comm -13 "$OUT_DIR/domains-baseline.txt" "$OUT_DIR/domains-browse.txt" > "$OUT_DIR/domains-new-browse.txt"
    comm -13 "$OUT_DIR/domains-baseline.txt" "$OUT_DIR/domains-all-gemnium.txt" > "$OUT_DIR/domains-new-all.txt"

    DISP_IP="$PHONE_IP"
    DISP_MAC="$PHONE_MAC"
    if [[ "$REDACT" -eq 1 ]]; then
        DISP_IP="[REDACTED_IP]"
        DISP_MAC="[REDACTED_MAC]"
    fi

    {
        echo "=== GEMNIUM NETWORK AUDIT ($STAMP) ==="
        echo "Interface: $IF_NAME | Device IP: $DISP_IP | Device MAC: $DISP_MAC"
        echo "Windows: idle=${IDLE_DURATION}s, coldstart=${DURATION}s, browse=${BROWSE_DURATION}s ($BROWSE_URL) | Mode: $([[ "$USE_ADB" -eq 1 ]] && echo "ADB ($ADB_SERIAL)" || echo "Manual")"
        echo
        echo "--- [0] GOOGLE / TELEMETRY DOMAIN CHECK (COLD START + LIVE NAVIGATION) ---"
        if grep -E '(^|\.)(google\.com|googleapis\.com|gstatic\.com|gvt1\.com|gvt2\.com|doubleclick\.net)$' "$OUT_DIR/domains-new-all.txt"; then
            echo "[!] WARNING: Google domain(s) detected during Gemnium activity!"
        else
            echo "PASS: Zero Google domains detected during Gemnium cold start or live navigation."
        fi
        echo
        echo "--- [1] KNOWN TARGET DNS QUERY / RESPONSE CHECK ($BROWSE_HOST) ---"
        DNS_PROOF=$(tshark -r "$OUT_DIR/browse.pcap" -Y "dns.qry.name == \"$BROWSE_HOST\"" \
            -T fields -e dns.flags.response -e dns.qry.name -e dns.a -e dns.aaaa 2>/dev/null \
            | awk -F'\t' '{
                kind = ($1 == "1" || tolower($1) == "true" ? "RESPONSE" : "QUERY")
                ans = ($3 != "" ? $3 : ($4 != "" ? $4 : "-"))
                print kind, $2, ans
            }' | sort -u)
        if [[ -n "$DNS_PROOF" ]]; then
            echo "$DNS_PROOF"
        else
            echo "[!] WARNING: No DNS query/response observed for $BROWSE_HOST (cached or navigation failed)."
        fi
        echo
        echo "--- [2] NEW DOMAINS SEEN ONLY DURING GEMNIUM COLD START ---"
        if [[ -s "$OUT_DIR/domains-new-coldstart.txt" ]]; then
            cat "$OUT_DIR/domains-new-coldstart.txt"
        else
            echo "(NONE - zero new DNS/SNI domains beyond idle baseline)"
        fi
        echo
        echo "--- [3] NEW DOMAINS SEEN ONLY DURING LIVE NAVIGATION ---"
        if [[ -s "$OUT_DIR/domains-new-browse.txt" ]]; then
            cat "$OUT_DIR/domains-new-browse.txt"
        else
            echo "(NONE - zero new DNS/SNI domains beyond idle baseline)"
        fi
        echo
        echo "--- [4] ALL DOMAINS IN IDLE BASELINE ---"
        if [[ -s "$OUT_DIR/domains-baseline.txt" ]]; then
            cat "$OUT_DIR/domains-baseline.txt"
        else
            echo "(NONE)"
        fi
        echo
        echo "--- [5] OUTBOUND IP:PORT ENDPOINTS (COLD START + LIVE NAVIGATION) ---"
        if [[ "$PHONE_IP" != "unknown" ]]; then
            ENDPOINT_FILTER="ip.src == $PHONE_IP && (tcp.flags.syn == 1 && tcp.flags.ack == 0 || udp)"
            if [[ -n "$ADB_WIFI_PORT" ]]; then
                ENDPOINT_FILTER="$ENDPOINT_FILTER && tcp.port != $ADB_WIFI_PORT"
            fi
            {
                tshark -r "$OUT_DIR/coldstart.pcap" -Y "$ENDPOINT_FILTER" \
                    -T fields -e ip.dst -e tcp.dstport -e udp.dstport 2>/dev/null
                tshark -r "$OUT_DIR/browse.pcap" -Y "$ENDPOINT_FILTER" \
                    -T fields -e ip.dst -e tcp.dstport -e udp.dstport 2>/dev/null
            } | awk '{port = ($2 != "" ? "TCP/"$2 : "UDP/"$3); print $1, port}' \
              | sort -u
        else
            echo "(Skipped: device IP unknown)"
        fi
    } | tee "$REPORT"

    echo
    echo "[+] Full report and pcaps saved in: $OUT_DIR"
else
    echo
    echo "[!] tshark not installed (sudo apt install -y tshark for auto-diff)."
    echo "[+] Open in Wireshark manually:"
    echo "    wireshark -Y 'dns || tls.handshake.type == 1' '$OUT_DIR/browse.pcap'"
fi
