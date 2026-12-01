#!/bin/bash
# Prints read/write counters for the block devices named as arguments
# (kernel names such as nvme0n1p2 or dm-0), one line each:
#   io  kname  sectorsRead  sectorsWritten
# Sectors are always 512 bytes in /sys/class/block/*/stat. Reads only /sys.
for k in "$@"; do
  [[ $k =~ ^[A-Za-z0-9][A-Za-z0-9._-]{0,31}$ ]] || continue
  read -r _ _ rs _ _ _ ws _ < "/sys/class/block/$k/stat" 2>/dev/null || continue
  [[ $rs =~ ^[0-9]+$ && $ws =~ ^[0-9]+$ ]] && printf 'io\t%s\t%s\t%s\n' "$k" "$rs" "$ws"
done
