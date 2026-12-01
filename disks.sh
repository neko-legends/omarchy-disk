#!/bin/bash
# Lists mounted drives for Panel.qml, one tab-separated line per filesystem:
#   disk  device  fstype  sizeBytes  usedBytes  availBytes  mountpoint  label  kind  model  kname
# kname is the kernel block name (nvme0n1p2, dm-0) that io.sh reads activity
# for; it is empty for network shares.
# kind is one of nvme, ssd, hdd, usb, sd, optical, network, drive.
# Reads only findmnt and lsblk; takes no arguments and never writes anything.

set -o pipefail

NETWORK_FS=" nfs nfs4 cifs smb3 smbfs fuse.sshfs fuse.rclone 9p davfs fuse.davfs2 "

# findmnt -r escapes spaces and other odd bytes as \xNN; decode them, then drop
# control characters so a mount name can never break the line format.
decode() { printf '%b' "$1" | tr -d '\000-\037\177' | cut -c1-200; }

# Reads one KEY="value" field from an lsblk -P line.
field() { [[ $1 =~ (^|[[:space:]])$2=\"([^\"]*)\" ]] && printf '%s' "${BASH_REMATCH[2]}"; }

kind_of() {
  local dev=$1 fstype=$2 line type
  if [[ $NETWORK_FS == *" $fstype "* ]]; then echo "network"; return; fi
  # -s walks from the mounted device up to its parents (crypt -> part -> disk),
  # so LUKS, LVM and RAID members still report the physical drive underneath.
  while IFS= read -r line; do
    type=$(field "$line" TYPE)
    [[ $type == rom ]] && { echo "optical"; return; }
    [[ $type == disk ]] || continue
    case $(field "$line" TRAN) in
      usb) echo "usb"; return ;;
      nvme) echo "nvme"; return ;;
      mmc) echo "sd"; return ;;
    esac
    [[ $(field "$line" RM) == 1 ]] && { echo "usb"; return; }
    [[ $(field "$line" ROTA) == 1 ]] && { echo "hdd"; return; }
    echo "ssd"; return
  done < <(lsblk -nsP -o TYPE,TRAN,ROTA,RM "$dev" 2>/dev/null)
  echo "drive"
}

model_of() {
  local line
  while IFS= read -r line; do
    [[ $(field "$line" TYPE) == disk ]] && { field "$line" MODEL | tr -d '\000-\037\177' | cut -c1-80; return; }
  done < <(lsblk -nsP -o TYPE,MODEL "$1" 2>/dev/null)
}

declare -A seen=()

# A stale network mount can hang statfs forever; never wait on it for long.
timeout 5 findmnt -rnb -D -o SOURCE,FSTYPE,SIZE,USED,AVAIL,TARGET,LABEL 2>/dev/null |
while read -r source fstype size used avail target label; do
  dev=${source%%\[*}   # btrfs subvolumes show as /dev/mapper/root[/@home]
  if [[ $NETWORK_FS != *" $fstype "* ]]; then
    [[ $dev == /dev/* && $dev != /dev/loop* ]] || continue
    [[ $fstype == squashfs ]] && continue
  fi
  [[ $size =~ ^[0-9]+$ && $used =~ ^[0-9]+$ && $avail =~ ^[0-9]+$ ]] || continue
  (( size > 0 )) || continue

  # One row per device: the first mount of a device wins (findmnt lists / first).
  [[ -n ${seen[$dev]} ]] && continue
  seen[$dev]=1

  target=$(decode "$target")
  label=$(decode "$label")
  if [[ $NETWORK_FS == *" $fstype "* ]]; then
    kind=network model="" kname=""
  else
    kind=$(kind_of "$dev" "$fstype")
    model=$(model_of "$dev")
    kname=$(lsblk -ndo KNAME "$dev" 2>/dev/null | head -n1)
    [[ $kname =~ ^[A-Za-z0-9][A-Za-z0-9._-]{0,31}$ ]] || kname=""
  fi
  printf 'disk\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
    "$(decode "$dev")" "$fstype" "$size" "$used" "$avail" "$target" "$label" "$kind" "$model" "$kname"
done
