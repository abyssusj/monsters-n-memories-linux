#!/bin/bash
# Description: Assists players in downloading, installing and running the game.
# Author: Abyssusj
# Created: 29-11-2026
# Version: 0.0.6
# Tested on
#   * Ubuntu 24.04.5 LTS
    * Ubuntu 26.04.1 LTS


# === Easy to change ===
PROTON_VERSION="GE-Proton11-11"
PROTON_ARCH="x86_64"
PROTON_BASE="$HOME/.local/share/proton"
PROTON_URL="https://github.com/GloriousEggroll/proton-ge-custom/releases/download/${PROTON_VERSION}/${PROTON_VERSION}-${PROTON_ARCH}.tar.gz"

MNM_APPIMAGE="./MonstersAndMemories_amd64.AppImage"
MNM_EXTRACT_DIR="./squashfs-root"
MNMEXE_PATH="./mnm/mnm.exe"
MNM_DB="./launcher.db"

PROTON_DIR="${PROTON_BASE}/${PROTON_VERSION}-${PROTON_ARCH}"
PROTON_BIN="${PROTON_DIR}/proton"

PING_IP="1.1.1.1"
PING_FQDN="google.com"

# Check Internet
#echo "Checking internet connectivity..."
#if ping -c 1 -W 2 "$PING_IP" > /dev/null 2>&1; then
#    echo "Ping check to $PING_FQDN passed/"
#    exit 0
#elif curl -Is --connect-timeout 3 "https://$PING_FQDN" > /dev/null 2>&1; then
#    echo "HTTP check to $PING_FQDN passed."
#    exit 0
#else
#    echo "Ping and HTTP checks failed, connect to the internet and try again."
#    exit 1
#fi

# Check can reach online resources

# Check if mnm appimage exists
if [[ ! -f "$MNM_APPIMAGE" ]]; then
  echo "./MonstersAndMemories_amd64.AppImage not found."
  echo
  echo "Please:"
  echo "  1. Log in at https://account.monstersandmemories.com/launcher"
  echo "  2. Download the \"Linux x86_64 (Launcher only)\" AppImage"
  echo "  3. Place it in this directory as: $MNM_APPIMAGE"
  echo
  echo "Then re-run this script."
  exit 1
fi

# Check if appimage extracted
if [[ ! -d "$MNM_EXTRACT_DIR" ]]; then
  if [[ ! -f "$MNM_APPIMAGE" ]]; then
    echo "Error: $MNM_APPIMAGE not found"
    exit 1
  fi
  echo "Extracting $MNM_APPIMAGE..."
  chmod +x "$MNM_APPIMAGE"
  "$MNM_APPIMAGE" --appimage-extract
else
  echo "Game already extracted, skipping."
fi

if [[ ! -f "$MNMEXE_PATH" ]]; then
  echo "Game executable not found at $MNMEXE_PATH"
  echo
  echo "The launcher AppImage is present, but the game has not been installed yet."
  echo "Attempting to execute the launcher"
  echo "If this fails please:"
  echo "  1. Run the AppImage: $MNM_APPIMAGE"
  echo "  2. Log in and install the game through the launcher"
  echo "  3. Close the launcher when the install finishes"
  echo "  4. Re-run this script"
  echo
  read -r -s -n 1 -p "Confirm you have read and understood the above, then press any key to continue..."
  "$MNM_APPIMAGE" "$@"
  exit 1
fi

# Download + extract only if missing
if [[ ! -x "$PROTON_BIN" ]]; then
  echo "GE-Proton ${PROTON_VERSION} not found, downloading..."
  mkdir -p "$PROTON_BASE"
  wget -O "/tmp/${PROTON_VERSION}.tar.gz" "$PROTON_URL" || exit 1
  tar -xzf "/tmp/${PROTON_VERSION}.tar.gz" -C "$PROTON_BASE"
  rm "/tmp/${PROTON_VERSION}.tar.gz"

  if [[ ! -x "$PROTON_BIN" ]]; then
    echo "Error: proton binary not found after extraction"
    exit 1
  fi
else
  echo "GE-Proton ${PROTON_VERSION} already present, skipping download."
fi

# Required environment for running Proton outside Steam
export STEAM_COMPAT_DATA_PATH="${PROTON_BASE}/pfx-${PROTON_VERSION}"
export STEAM_COMPAT_CLIENT_INSTALL_PATH="/tmp"   # dummy path is fine
mkdir -p "$STEAM_COMPAT_DATA_PATH"

# Get token
TOKEN=$(sqlite3 -batch "$MNM_DB" "SELECT token FROM accounts LIMIT 1;")

# Launch
"$PROTON_BIN" run "$MNMEXE_PATH" --patchme --popupwindow --token "$TOKEN"
