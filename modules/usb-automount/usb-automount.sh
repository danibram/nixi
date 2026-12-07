#!/usr/bin/env bash
# USB Automount Script
# Mounts USB drives to /mnt/<LABEL> or /mnt/<UUID> if no label

set -euo pipefail

ACTION="${1:-}"
DEVICE="${2:-}"
MOUNT_BASE="${3:-/mnt}"
MOUNT_USER="${4:-root}"
MOUNT_GROUP="${5:-users}"
NOTIFY_CMD="${6:-}"

log() {
    echo "[usb-automount] $*" | logger -t usb-automount
    echo "[usb-automount] $*"
}

# Colors for terminal output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

notify() {
    if [[ -n "$NOTIFY_CMD" ]] && command -v "$NOTIFY_CMD" &> /dev/null; then
        "$NOTIFY_CMD" "$*" || true
    fi
}

get_mount_name() {
    local device="$1"
    local label uuid

    # Try to get filesystem label
    label=$(lsblk -no LABEL "$device" 2>/dev/null | head -1 | tr -d '[:space:]')

    if [[ -n "$label" ]]; then
        # Sanitize label: replace spaces and special chars with underscores
        # Use tr to replace any char not in the allowed set
        printf '%s' "$label" | tr -c 'a-zA-Z0-9._-' '_' | tr -s '_'
        return
    fi

    # Fallback to UUID
    uuid=$(lsblk -no UUID "$device" 2>/dev/null | head -1 | tr -d '[:space:]')

    if [[ -n "$uuid" ]]; then
        echo "$uuid"
        return
    fi

    # Last resort: use device name
    basename "$device"
}

get_fstype() {
    local device="$1"
    local fstype

    # Try lsblk first
    fstype=$(lsblk -no FSTYPE "$device" 2>/dev/null | head -1 | tr -d '[:space:]')

    # If lsblk fails, try blkid
    if [[ -z "$fstype" ]]; then
        fstype=$(blkid -o value -s TYPE "$device" 2>/dev/null | head -1 | tr -d '[:space:]')
    fi

    # If still empty, try file command
    if [[ -z "$fstype" ]]; then
        local file_output
        file_output=$(file -sL "$device" 2>/dev/null)
        case "$file_output" in
            *NTFS*) fstype="ntfs" ;;
            *exFAT*) fstype="exfat" ;;
            *FAT*) fstype="vfat" ;;
            *ext4*) fstype="ext4" ;;
            *ext3*) fstype="ext3" ;;
            *ext2*) fstype="ext2" ;;
            *XFS*) fstype="xfs" ;;
            *) ;;
        esac
    fi

    echo "$fstype"
}

do_mount() {
    local device="$1"

    # Wait a bit for device to be ready
    sleep 1

    # Check if device exists
    if [[ ! -b "$device" ]]; then
        log "Device $device does not exist"
        return 1
    fi

    # Check if already mounted
    if findmnt "$device" &>/dev/null; then
        local existing_mount
        existing_mount=$(findmnt -no TARGET "$device")
        log "Device $device already mounted at $existing_mount"
        return 0
    fi

    local mount_name fstype mount_point
    mount_name=$(get_mount_name "$device")
    fstype=$(get_fstype "$device")

    if [[ -z "$fstype" ]]; then
        log "Cannot determine filesystem type for $device"
        return 1
    fi

    mount_point="${MOUNT_BASE}/${mount_name}"

    # Handle duplicate mount point names
    local counter=1
    local original_mount_point="$mount_point"
    while [[ -d "$mount_point" ]] && findmnt "$mount_point" &>/dev/null; do
        mount_point="${original_mount_point}_${counter}"
        ((counter++))
    done

    # Create mount point
    mkdir -p "$mount_point"

    log "Mounting $device ($fstype) to $mount_point"

    # Mount based on filesystem type
    local mount_result=0
    case "$fstype" in
        vfat|fat32|fat16)
            local uid gid
            uid=$(id -u "$MOUNT_USER" 2>/dev/null || echo "0")
            gid=$(getent group "$MOUNT_GROUP" 2>/dev/null | cut -d: -f3 || echo "0")
            mount -t vfat -o "nosuid,nodev,uid=$uid,gid=$gid,umask=002,iocharset=utf8" "$device" "$mount_point" || mount_result=$?
            ;;
        exfat)
            local uid gid
            uid=$(id -u "$MOUNT_USER" 2>/dev/null || echo "0")
            gid=$(getent group "$MOUNT_GROUP" 2>/dev/null | cut -d: -f3 || echo "0")
            mount -t exfat -o "nosuid,nodev,uid=$uid,gid=$gid,umask=002" "$device" "$mount_point" || mount_result=$?
            ;;
        ntfs|ntfs-3g|ntfs3)
            local uid gid
            uid=$(id -u "$MOUNT_USER" 2>/dev/null || echo "0")
            gid=$(getent group "$MOUNT_GROUP" 2>/dev/null | cut -d: -f3 || echo "0")

            # Try kernel ntfs3 driver first (faster, better), fallback to ntfs-3g
            if mount -t ntfs3 -o "nosuid,nodev,uid=$uid,gid=$gid,umask=002" "$device" "$mount_point" 2>/dev/null; then
                log "Mounted using kernel ntfs3 driver"
            else
                log "Falling back to ntfs-3g (FUSE)"
                # Use nofail and big_writes, run in foreground briefly then check
                ntfs-3g "$device" "$mount_point" -o "nosuid,nodev,uid=$uid,gid=$gid,umask=002,windows_names,big_writes" || mount_result=$?
            fi
            ;;
        ext2|ext3|ext4|xfs|btrfs)
            mount -t "$fstype" -o nosuid,nodev "$device" "$mount_point" || mount_result=$?
            if [[ $mount_result -eq 0 ]]; then
                # Set permissions for native Linux filesystems
                chown "${MOUNT_USER}:${MOUNT_GROUP}" "$mount_point"
            fi
            ;;
        *)
            # Try generic mount
            mount -o nosuid,nodev "$device" "$mount_point" || mount_result=$?
            ;;
    esac

    # Check if mount succeeded
    if [[ $mount_result -ne 0 ]]; then
        log "ERROR: Failed to mount $device ($fstype) - exit code $mount_result"
        rmdir "$mount_point" 2>/dev/null || true
        notify "error" "USB Mount Failed" "❌ Failed to mount $device ($fstype)"
        return 1
    fi

    # Verify mount actually worked
    if ! findmnt "$mount_point" &>/dev/null; then
        log "ERROR: Mount command succeeded but $mount_point is not mounted"
        rmdir "$mount_point" 2>/dev/null || true
        notify "error" "USB Mount Failed" "❌ Mount verification failed for $device"
        return 1
    fi

    log "Successfully mounted $device at $mount_point"
    notify "💾 USB mounted: $mount_name at $mount_point"
}

do_unmount() {
    local device="$1"

    # Find mount point for device
    local mount_point
    mount_point=$(findmnt -no TARGET "$device" 2>/dev/null || true)

    if [[ -z "$mount_point" ]]; then
        log "Device $device is not mounted"
        return 0
    fi

    # Only unmount if under our mount base
    if [[ "$mount_point" != "${MOUNT_BASE}/"* ]]; then
        log "Mount point $mount_point is not under $MOUNT_BASE, skipping"
        return 0
    fi

    local mount_name
    mount_name=$(basename "$mount_point")

    log "Unmounting $device from $mount_point"

    # Try to unmount
    if umount "$mount_point" 2>/dev/null; then
        rmdir "$mount_point" 2>/dev/null || true
        log "Successfully unmounted $mount_point"
        notify "⏏️ USB unmounted: $mount_name"
    else
        log "Failed to unmount $mount_point (might be busy)"
        # Try lazy unmount as fallback
        if umount -l "$mount_point" 2>/dev/null; then
            log "Lazy unmount successful for $mount_point"
            notify "⏏️ USB unmounted (lazy): $mount_name"
        fi
    fi
}

list_usb_mounts() {
    echo -e "${GREEN}USB drives currently mounted:${NC}"
    echo ""

    local found=false
    while IFS= read -r line; do
        local device mount_point fstype
        device=$(echo "$line" | awk '{print $1}')
        mount_point=$(echo "$line" | awk '{print $2}')
        fstype=$(echo "$line" | awk '{print $3}')

        # Check if it's under our mount base and is a USB device
        if [[ "$mount_point" == "${MOUNT_BASE}/"* ]]; then
            local label size
            label=$(lsblk -no LABEL "$device" 2>/dev/null | head -1)
            size=$(lsblk -no SIZE "$device" 2>/dev/null | head -1)

            echo -e "  ${YELLOW}$(basename "$mount_point")${NC}"
            echo "    Device:     $device"
            echo "    Mount:      $mount_point"
            echo "    Filesystem: $fstype"
            echo "    Size:       $size"
            [[ -n "$label" ]] && echo "    Label:      $label"
            echo ""
            found=true
        fi
    done < <(findmnt -rno SOURCE,TARGET,FSTYPE -t ext4,ext3,ext2,vfat,exfat,ntfs,ntfs-3g,xfs,btrfs 2>/dev/null || true)

    if [[ "$found" == "false" ]]; then
        echo "  (no USB drives mounted under $MOUNT_BASE)"
    fi
}

do_eject() {
    local target="$1"
    local mount_point=""
    local device=""

    # Determine if target is a mount point or device
    if [[ "$target" == /dev/* ]]; then
        device="$target"
        mount_point=$(findmnt -no TARGET "$device" 2>/dev/null || true)
    elif [[ "$target" == /* ]]; then
        mount_point="$target"
        device=$(findmnt -no SOURCE "$mount_point" 2>/dev/null || true)
    else
        # Assume it's a mount name under MOUNT_BASE
        mount_point="${MOUNT_BASE}/${target}"
        device=$(findmnt -no SOURCE "$mount_point" 2>/dev/null || true)
    fi

    if [[ -z "$mount_point" ]] || ! findmnt "$mount_point" &>/dev/null; then
        echo -e "${RED}Error:${NC} '$target' is not mounted"
        echo ""
        list_usb_mounts
        return 1
    fi

    local mount_name
    mount_name=$(basename "$mount_point")

    echo -e "Ejecting ${YELLOW}$mount_name${NC}..."

    # Sync filesystem
    echo "  Syncing filesystem..."
    sync

    # Try to unmount
    echo "  Unmounting..."
    if umount "$mount_point" 2>/dev/null; then
        rmdir "$mount_point" 2>/dev/null || true
        echo -e "${GREEN}✓ Safe to remove:${NC} $mount_name"
        return 0
    else
        echo -e "${RED}✗ Failed to unmount${NC} (device may be busy)"
        echo ""
        echo "Processes using the mount:"
        lsof "$mount_point" 2>/dev/null | head -20 || echo "  (none found)"
        echo ""
        echo -e "Try closing applications using the drive, then run:"
        echo -e "  ${YELLOW}usb-eject $target${NC}"
        return 1
    fi
}

# Main
case "$ACTION" in
    mount)
        do_mount "$DEVICE"
        ;;
    unmount)
        do_unmount "$DEVICE"
        ;;
    eject)
        do_eject "$DEVICE"
        ;;
    list)
        list_usb_mounts
        ;;
    *)
        echo "Usage: $0 {mount|unmount|eject|list} <device|mount_name> [mount_base] [user] [group] [notify_cmd]"
        echo ""
        echo "Commands:"
        echo "  mount   <device>      Mount a USB device"
        echo "  unmount <device>      Unmount a USB device (internal use)"
        echo "  eject   <name>        Safely eject a USB drive"
        echo "  list                  List mounted USB drives"
        echo ""
        echo "Examples:"
        echo "  $0 list"
        echo "  $0 eject MyUSB"
        echo "  $0 eject /dev/sdb1"
        echo "  $0 mount /dev/sdb1 /mnt root users"
        exit 1
        ;;
esac
