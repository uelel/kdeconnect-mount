#!/bin/bash

# ANDROID_USER is the SFTP user name the KDE Connect app on the phone accepts
ANDROID_USER="${ANDROID_USER:-kdeconnect}"
# ANDROID_DIR is the directory on the phone to mount (internal shared storage)
ANDROID_DIR="${ANDROID_DIR:-/storage/emulated/0}"
# SSH_KEY is the KDE Connect private key used to authenticate to the phone
SSH_KEY="${SSH_KEY:-$HOME/.config/kdeconnect/privateKey.pem}"
# ALLOW_OTHER=1 lets other users (including root, e.g. a sudo backup script) access the mount
ALLOW_OTHER="${ALLOW_OTHER:-0}"
# DBUS_TOOL forces a D-Bus client (busctl, gdbus, dbus-send, qdbus6, qdbus); empty means auto-detect
DBUS_TOOL="${DBUS_TOOL:-}"

# Pick an available D-Bus client unless DBUS_TOOL is set
if [ -z "$DBUS_TOOL" ]; then
  for tool in busctl gdbus dbus-send qdbus6 qdbus; do
    if command -v "$tool" &> /dev/null; then
      DBUS_TOOL="$tool"
      break
    fi
  done
fi
if [ -z "$DBUS_TOOL" ]; then
  echo "Error: No D-Bus client found (need one of: busctl, gdbus, dbus-send, qdbus6, qdbus)." >&2
  exit 1
fi

# Pick an available FUSE unmount utility (fusermount3 for FUSE 3, fusermount for FUSE 2)
for tool in fusermount3 fusermount; do
  if command -v "$tool" &> /dev/null; then
    FUSERMOUNT="$tool"
    break
  fi
done
if [ -z "$FUSERMOUNT" ]; then
  echo "Error: No FUSE unmount utility found (need fusermount3 or fusermount)." >&2
  exit 1
fi

# Function to call a D-Bus method with the selected client
# Usage: dbus_call <service> <path> <interface> <method> [string_arg]
dbus_call() {
  local svc="$1" path="$2" iface="$3" method="$4"
  shift 4
  local args=()
  case "$DBUS_TOOL" in
    busctl)
      [ "$#" -gt 0 ] && args=(s "$1")
      busctl --user call "$svc" "$path" "$iface" "$method" "${args[@]}"
      ;;
    gdbus)
      [ "$#" -gt 0 ] && args=("'$1'")
      gdbus call --session --dest "$svc" --object-path "$path" --method "$iface.$method" "${args[@]}"
      ;;
    dbus-send)
      [ "$#" -gt 0 ] && args=("string:$1")
      dbus-send --session --print-reply --dest="$svc" "$path" "$iface.$method" "${args[@]}"
      ;;
    qdbus6|qdbus)
      "$DBUS_TOOL" "$svc" "$path" "$iface.$method" "$@"
      ;;
    *)
      echo "Error: Unsupported D-Bus client '$DBUS_TOOL'." >&2
      return 1
      ;;
  esac
}

# Function to check if a service is running on the session bus
dbus_has_service() {
  dbus_call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus NameHasOwner "$1" 2> /dev/null | grep -qw true
}

# Function to show usage
usage() {
  echo "Usage:"
  echo "  $0 (-d <device_id> | -n <device_name>) <mount_path>"
  echo "  $0 --unmount <mount_path>"
  exit 1
}

# Check if required utilities are installed
for cmd in kdeconnect-cli sshfs "$DBUS_TOOL" mount ss mountpoint; do
  if ! command -v "$cmd" &> /dev/null; then
    echo "Error: Required utility '$cmd' is not installed or not available in PATH." >&2
    exit 1
  fi
done

# Parse command-line arguments
DEVICE_ID=""
DEVICE_NAME=""
MOUNT_PATH=""
UNMOUNT=false
if [[ "$#" -lt 2 ]]; then
  usage
fi
while [[ "$#" -gt 0 ]]; do
  case "$1" in
    -d|--device)
      DEVICE_ID="$2"
      shift 2
      ;;
    -n|--name)
      DEVICE_NAME="$2"
      shift 2
      ;;
    --unmount)
      UNMOUNT=true
      MOUNT_PATH="$2"
      shift 2
      ;;
    *)
      if [ -z "$MOUNT_PATH" ]; then
        MOUNT_PATH="$1"
        shift
      else
        usage
      fi
      ;;
  esac
done

# Unmount mode
if $UNMOUNT; then
  if [ -z "$MOUNT_PATH" ]; then
    echo "Error: Mount path is required." >&2
    usage
  fi

  echo "Unmounting $MOUNT_PATH..."

  if ! mountpoint -q "$MOUNT_PATH"; then
    echo "Error: '$MOUNT_PATH' is not a mounted filesystem." >&2
    exit 1
  fi

  "$FUSERMOUNT" -u "$MOUNT_PATH"

  if [ $? -ne 0 ]; then
    echo "Error: Failed to unmount '$MOUNT_PATH'." >&2
    exit 1
  fi

  echo "Successfully unmounted '$MOUNT_PATH'."
  exit 0
fi

# Ensure either device ID or device name is provided
# Ensure mount path is provided
if [ -z "$DEVICE_ID" ] && [ -z "$DEVICE_NAME" ]; then
  echo "Error: Either -d <device_id> or -n <device_name> must be provided." >&2
  usage
fi
if [ -z "$MOUNT_PATH" ]; then
  echo "Error: Mount path is required." >&2
  usage
fi

# Resolve device ID from device name
if [ -n "$DEVICE_NAME" ]; then
  echo "Looking up device ID for device name: $DEVICE_NAME..."
  
  DEVICE_LIST=$(kdeconnect-cli -l)
  echo "$DEVICE_LIST"
  
  DEVICE_ID=""
  while IFS= read -r line; do
    if [[ "$line" =~ ^- ]]; then
      # Extract device name and ID using regex
      if [[ "$line" =~ ^-[[:space:]](.+):[[:space:]]([a-z0-9_]+)([[:space:]]|$) ]]; then
        extracted_name="${BASH_REMATCH[1]}"
        extracted_id="${BASH_REMATCH[2]}"
        if [[ "$extracted_name" == "$DEVICE_NAME" ]]; then
          DEVICE_ID="$extracted_id"
          break
        fi
      fi
    fi
  done <<< "$DEVICE_LIST"

  if [ -z "$DEVICE_ID" ]; then
    echo "Error: No ID found for device name '$DEVICE_NAME'. Ensure the device is paired and reachable." >&2
    exit 1
  fi

  echo "Resolved device name '$DEVICE_NAME' to ID: $DEVICE_ID"
fi

# If the filesystem is already mounted, nothing to do
if mountpoint -q "$MOUNT_PATH"; then
    echo "Already mounted at $MOUNT_PATH"
    exit 0
fi

# Check if allow_other is permitted for non-root users
if [ "$ALLOW_OTHER" = "1" ] && [ "$(id -u)" -ne 0 ]; then
  if ! grep -q '^[[:space:]]*user_allow_other' /etc/fuse.conf 2> /dev/null; then
    echo "Error: ALLOW_OTHER=1 requires 'user_allow_other' to be enabled in /etc/fuse.conf." >&2
    exit 1
  fi
fi

# Check if kdeconnect service is available
if ! dbus_has_service org.kde.kdeconnect; then
  echo "Error: kdeconnect service is not running or not available." >&2
  exit 1
fi

# Activate SFTP service for the given device ID
echo "Activating SFTP service for device ID: $DEVICE_ID (via $DBUS_TOOL)"
dbus_call org.kde.kdeconnect "/modules/kdeconnect/devices/$DEVICE_ID/sftp" org.kde.kdeconnect.device.sftp mount > /dev/null
if [ $? -ne 0 ]; then
  echo "Error: Failed to activate SFTP service for device $DEVICE_ID." >&2
  exit 1
fi

# Get mount IP address for given device
sleep 5s
mount_line=$(mount | grep kdeconnect | grep "$DEVICE_ID")
if [[ -n "$mount_line" ]]; then
  ANDROID_HOST=$(echo "$mount_line" | sed -n 's/.*kdeconnect@\([0-9.]*\):.*/\1/p')
else
  echo "No mount entry found for DEVICE_ID=$DEVICE_ID. Has SFTP service been activated?" >&2
  exit 1
fi

# Get mount port for given host
ANDROID_PORT=$(ss -tnp | grep "$ANDROID_HOST" | grep ssh | awk '{print $5}' | cut -d: -f2)
if [[ -z "$ANDROID_PORT" ]]; then
  echo "Error: Could not detect SFTP port for $ANDROID_HOST" >&2
  exit 1
fi

# Build sshfs mount options
SSHFS_OPTS="rw,nosuid,nodev,reconnect,ServerAliveInterval=15,ServerAliveCountMax=3,identityfile=$SSH_KEY,port=$ANDROID_PORT,uid=$(id -u),gid=$(id -g)"
if [ "$ALLOW_OTHER" = "1" ]; then
  SSHFS_OPTS="$SSHFS_OPTS,allow_other"
fi

echo "Mounting the Android device at $MOUNT_PATH"
sshfs -o "$SSHFS_OPTS" "$ANDROID_USER@$ANDROID_HOST:$ANDROID_DIR" "$MOUNT_PATH"

# Check if the mount was successful
if [ $? -ne 0 ]; then
  echo "Error: Failed to mount the Android filesystem." >&2
  exit 1
fi

echo "Android device mounted successfully at $MOUNT_PATH."
