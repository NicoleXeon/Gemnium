#!/bin/bash
set -euo pipefail

DURATION=45
IF_NAME=""
PHONE_MAC=""
PKG="com.gemnium.browser"
ADB_SERIAL=""
MANUAL=0
REDACT=0

usage() {
    cat <<EOF
Usage: $(basename "$0") [options] [capture_seconds]

Captures an idle Android baseline and a cold-start Gemnium packet trace over a
local Wi-Fi hotspot, then diffs DNS queries, TLS/QUIC SNI hostnames, and
outbound endpoints. Uses ADB automatically when a device is attached.

Options:
  -i, --interface <iface>   Wi-Fi hotspot interface (default: auto-detect via nmcli)
  -m, --mac <mac>           Target device MAC address (default: auto-detect via ARP/DHCP)
  -d, --duration <seconds>  Capture duration per phase, >= 10 (default: 45)
  -p, --package <pkg>       Android package name (default: com.gemnium.browser)
  -s, --serial <serial>     ADB device serial (default: auto-detect, prefers USB)
      --manual              Force manual prompts instead of ADB automation
      --redact              Mask device MAC and IP in the generated audit-report.txt
  -h, --help                Show this help message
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
        -d|--duration)
            DURATION="${2:-}"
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

if ! [[ "$DURATION" =~ ^[0-9]+$ ]] || [[ "$DURATION" -lt 10 ]]; then
    echo "Error: capture duration must be an integer >= 10." >&2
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

cleanup() {
    sudo rm -f "$TMP_BASE" "$TMP_COLD" 2>/dev/null || true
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

echo "[+] Locked onto device on $IF_NAME: IP=$PHONE_IP  MAC=$PHONE_MAC"
if [[ "$USE_ADB" -eq 1 ]]; then
    echo "[+] ADB automation enabled: serial=$ADB_SERIAL  package=$PKG"
else
    echo "[*] ADB device not detected; running in manual prompt mode."
fi
mkdir -p "$OUT_DIR"

echo
echo "================================================================"
echo " STEP 1 OF 2: IDLE BASELINE (${DURATION}s)"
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

sudo timeout -s INT "$DURATION" tcpdump -i "$IF_NAME" -U -s 0 -w "$TMP_BASE" "ether host $PHONE_MAC" &
CAP_PID=$!
sleep 1.5
echo "[*] Capturing Android baseline traffic for ${DURATION}s... leave the device alone."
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
echo " STEP 2 OF 2: GEMNIUM COLD START (${DURATION}s)"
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
    comm -13 "$OUT_DIR/domains-baseline.txt" "$OUT_DIR/domains-coldstart.txt" > "$OUT_DIR/domains-new-in-gemnium.txt"

    DISP_IP="$PHONE_IP"
    DISP_MAC="$PHONE_MAC"
    if [[ "$REDACT" -eq 1 ]]; then
        DISP_IP="[REDACTED_IP]"
        DISP_MAC="[REDACTED_MAC]"
    fi

    {
        echo "=== GEMNIUM COLD-START NETWORK AUDIT ($STAMP) ==="
        echo "Interface: $IF_NAME | Device IP: $DISP_IP | Device MAC: $DISP_MAC | Window: ${DURATION}s | Mode: $([[ "$USE_ADB" -eq 1 ]] && echo "ADB ($ADB_SERIAL)" || echo "Manual")"
        echo
        echo "--- [0] GOOGLE / TELEMETRY DOMAIN CHECK ---"
        if grep -E '(^|\.)(google\.com|googleapis\.com|gstatic\.com|gvt1\.com|gvt2\.com|doubleclick\.net)$' "$OUT_DIR/domains-new-in-gemnium.txt"; then
            echo "[!] WARNING: Google domain(s) detected during cold start!"
        else
            echo "PASS: Zero Google domains detected during Gemnium cold start."
        fi
        echo
        echo "--- [1] NEW DOMAINS SEEN ONLY DURING GEMNIUM COLD START ---"
        if [[ -s "$OUT_DIR/domains-new-in-gemnium.txt" ]]; then
            cat "$OUT_DIR/domains-new-in-gemnium.txt"
        else
            echo "(NONE - zero new DNS/SNI domains beyond idle baseline)"
        fi
        echo
        echo "--- [2] ALL DOMAINS IN GEMNIUM CAPTURE ---"
        if [[ -s "$OUT_DIR/domains-coldstart.txt" ]]; then
            cat "$OUT_DIR/domains-coldstart.txt"
        else
            echo "(NONE)"
        fi
        echo
        echo "--- [3] ALL DOMAINS IN IDLE BASELINE ---"
        if [[ -s "$OUT_DIR/domains-baseline.txt" ]]; then
            cat "$OUT_DIR/domains-baseline.txt"
        else
            echo "(NONE)"
        fi
        echo
        echo "--- [4] OUTBOUND IP:PORT ENDPOINTS DURING GEMNIUM CAPTURE ---"
        if [[ "$PHONE_IP" != "unknown" ]]; then
            ENDPOINT_FILTER="ip.src == $PHONE_IP && (tcp.flags.syn == 1 && tcp.flags.ack == 0 || udp)"
            if [[ -n "$ADB_WIFI_PORT" ]]; then
                ENDPOINT_FILTER="$ENDPOINT_FILTER && tcp.port != $ADB_WIFI_PORT"
            fi
            tshark -r "$OUT_DIR/coldstart.pcap" -Y "$ENDPOINT_FILTER" \
                -T fields -e ip.dst -e tcp.dstport -e udp.dstport 2>/dev/null \
                | awk '{port = ($2 != "" ? "TCP/"$2 : "UDP/"$3); print $1, port}' \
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
    echo "    wireshark -Y 'dns || tls.handshake.type == 1' '$OUT_DIR/coldstart.pcap'"
fi
