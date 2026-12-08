#!/usr/bin/env bash
# Description: Assists players who use the Steam launch method for launching proton. 
# Author: Abyssusj
# Updated: 02-12-2026
# Version: 0.0.2
# Tested on
#    * Ubuntu 26.04.1 LTS


# EXTRA TOKEN VALIDATION STEP
#CAN SEND A CURL REQUEST TO CURL "https://account.monstersandmemories.com/api/game/versions?token=$TOKEN"
# WILL RESPOND WITH {"code":"reauthentication_required","status":1}d


set -euo pipefail

echo "===== $(date) ====="

LOG="$HOME/mnm-launch.log"
exec > >(tee -a "$LOG") 2>&1

echo "===== $(date) ====="

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DB="$SCRIPT_DIR/launcher.db"
EXE="$SCRIPT_DIR/mnm/mnm.exe"
TOKEN=""
TOKEN_EXPIRED=""
MNM_HTTP_ENDPOINT="https://account.monstersandmemories.com/api/game/versions?token"

show_popup() {
    local title="$1"
    local message="$2"

    echo "[popup] Trying to show: $title - $message"
    echo "[popup] DISPLAY=${DISPLAY:-unset} WAYLAND_DISPLAY=${WAYLAND_DISPLAY:-unset}"

    # Prefer notify-send (works more reliably under Steam than zenity in many cases)
    if command -v notify-send >/dev/null 2>&1; then
        # Ensure we have a session bus
        if [[ -z "${DBUS_SESSION_BUS_ADDRESS:-}" && -S "/run/user/$(id -u)/bus" ]]; then
            export DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u)/bus"
        fi
        if notify-send -u critical -t 10000 "$title" "$message" 2>>"$LOG"; then
            echo "[popup] notify-send succeeded"
            return 0
        fi
        echo "[popup] notify-send failed"
    fi

    # Fall back to zenity if a display is present
    if [[ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]] && command -v zenity >/dev/null 2>&1; then
        if zenity --error --title="$title" --text="$message" --width=400 2>>"$LOG"; then
            echo "[popup] zenity succeeded"
            return 0
        fi
        echo "[popup] zenity failed"
    fi

    # Last-resort GUI options
    if command -v kdialog >/dev/null 2>&1 && [[ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]]; then
        kdialog --title "$title" --error "$message" 2>>"$LOG" && return 0
    fi

    if command -v xmessage >/dev/null 2>&1 && [[ -n "${DISPLAY:-}" ]]; then
        xmessage -center "$title: $message" 2>>"$LOG" && return 0
    fi

    # Terminal fallback
    echo -e "\n=== $title ===\n$message\n"
    # Only try to read if we have a terminal
    if [[ -t 0 ]]; then
        read -rp "Press [Enter] to continue..."
    else
        echo "[popup] No interactive terminal available"
    fi
}


#GET TOKEN
TOKEN=$(python3 -c "
import sqlite3, sys
try:
    conn = sqlite3.connect('$DB')
    cur = conn.cursor()
    cur.execute('SELECT token FROM accounts LIMIT 1')
    row = cur.fetchone()
    print(row[0] if row else '')
except Exception as e:
    print('ERROR:', e, file=sys.stderr)
    sys.exit(1)
")

if [[ -n "$TOKEN" ]]; then

    RESP=$(curl -sS -w "\n%{http_code}" "$MNM_HTTP_ENDPOINT=$TOKEN")
    CODE=$(tail -n1 <<< "$RESP")
    BODY=$(sed '$d' <<< "$RESP")
  
    #echo "++++++JSON RESPONSE $CODE"
    #echo "++++++JSON RESPONSE $BODY"
    
    if [[ "$CODE" != "200" ]]; then
        echo "[ERROR] Unable to contact MnM Authentication Server, please try again later."
        echo "[INFO]: $RESP"
        #TOKEN=""
        TOKEN_EXPIRED=true
        show_popup "Auto login failed" "Progressing to manual client login. \n\nRenew your auto login via the AppImage launcher by signing out signing in again."
    fi
    
    #COUNT TOKEN
    [[ -n "$TOKEN" ]] || { echo "Empty token"; exit 1; }
    echo "Token length: ${#TOKEN}"

    #VERIFY TOKEN
    PAYLOAD_B64=$(echo "$TOKEN" | cut -d. -f2)

    #FIX B64 PADDING
    case $(( ${#PAYLOAD_B64} % 4 )) in
        2) PAYLOAD_B64+="==" ;;
        3) PAYLOAD_B64+="=" ;;
    esac

    # Decode (handle both GNU and BSD base64)
    if PAYLOAD=$(echo "$PAYLOAD_B64" | base64 -d 2>/dev/null); then
        :
    elif PAYLOAD=$(echo "$PAYLOAD_B64" | base64 -D 2>/dev/null); then
        :
    else
        echo "Failed to decode PAYLOAD" >&2
        exit 1
    fi

    # Extract exp with a simple grep/sed (no jq required)
    EXP=$(echo "$PAYLOAD" | sed -n 's/.*"exp"[[:space:]]*:[[:space:]]*\([0-9]*\).*/\1/p')

    if [[ -z "$EXP" ]]; then
        echo "No exp claim found"
        exit 1
    fi

    NOW=$(date +%s)

    if (( NOW >= EXP )); then
        echo "EXPIRED (exp=$EXP)"
        exit 1
    else
        REMAINING=$(( EXP - NOW ))
        DAYS=$(( REMAINING / 86400 ))
        HOURS=$(( (REMAINING % 86400) / 3600 ))
        echo "[TOKEN] VALID EXPIRES IN ${DAYS}d ${HOURS}h (exp=$EXP)"
        if (( DAYS <= 1 )); then
            TOKEN_EXPIRED=true
        fi
    fi
    
    else
        TOKEN_EXPIRED=true
    
fi

    
#GET STEAM_ROOT
if [[ -n "${STEAM_COMPAT_MEDIA_PATH:-}" ]]; then
    STEAM_ROOT="$(dirname "$(dirname "$(dirname "$(dirname "$STEAM_COMPAT_MEDIA_PATH")")")")"
else
    echo "STEAM_COMPAT_MEDIA_PATH not set"
    exit 1
fi
[[ -d "$STEAM_ROOT/steamapps" ]] || { echo "Invalid STEAM_ROOT: $STEAM_ROOT"; exit 1; }

APPID="${SteamAppId:?SteamAppId not set}"

# Try to read the Proton version assigned to this AppID from config.vdf
PROTON_NAME=$(python3 - <<PY "$STEAM_ROOT/config/config.vdf" "$APPID"
import re, sys
path, appid = sys.argv[1], sys.argv[2]
try:
    text = open(path, errors="ignore").read()
    # Look for the block that contains this AppID and a Proton name
    pattern = rf'"{appid}"\s*\{{[^}}]*"name"\s*"([^"]*Proton[^"]*)"'
    m = re.search(pattern, text, re.DOTALL)
    if m:
        print(m.group(1))
    else:
        # Fallback: last Proton mentioned in the file
        matches = re.findall(r'"([^"]*Proton[^"]*)"', text)
        print(matches[-1] if matches else "")
except Exception:
    print("")
PY
)

if [[ -n "$PROTON_NAME" && -x "$STEAM_ROOT/steamapps/common/$PROTON_NAME/proton" ]]; then
    PROTON="$STEAM_ROOT/steamapps/common/$PROTON_NAME/proton"
    echo "Using Proton from Steam config: $PROTON_NAME"
else
    # Fallback to newest
    shopt -s nullglob
    mapfile -t protons < <(printf '%s\n' "$STEAM_ROOT/steamapps/common"/Proton* | sort -V)
    PROTON="${protons[-1]}/proton"
    shopt -u nullglob
    echo "Falling back to newest Proton"
fi

[[ -x "$PROTON" ]] || { echo "Proton not executable"; exit 1; }

export STEAM_COMPAT_DATA_PATH="$STEAM_ROOT/steamapps/compatdata/$APPID"
export STEAM_COMPAT_CLIENT_INSTALL_PATH="$STEAM_ROOT"
mkdir -p "$STEAM_COMPAT_DATA_PATH"

cd "$SCRIPT_DIR/mnm" || true

echo "AppID: $APPID"
echo "Proton: $PROTON"
echo "Prefix: $STEAM_COMPAT_DATA_PATH"

if [ "$TOKEN_EXPIRED" ]; then
    exec "$PROTON" run "$EXE" --popupwindow --patchme
else
    exec "$PROTON" run "$EXE" --token "$TOKEN" --popupwindow
fi
