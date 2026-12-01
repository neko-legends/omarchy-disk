# Omarchy Disks

A "This PC" drive view for the [Omarchy](https://omarchy.org/) bar. Click the
drive icon and you get every mounted drive with a usage bar, the space used
and free, which drives are busy reading or writing right now, and a click to
open one in your file manager.

![The Disks panel: a usage bar per drive colored by how full it is, with live read/write activity under each](docs/panel.png)

## What it does

- **One row per drive.** Internal NVMe and SATA drives, USB drives, SD cards
  and network shares (NFS, SMB, SSHFS) each get an icon for their kind.
- **A bar for each drive.** The filled part on the left is the space in use;
  the empty part on the right is what's free. Under it: `716 GB used` and
  `1.12 TB free of 1.82 TB`. The percent at the top right says how full the
  drive is: `62% full`.
- **Colors that warn you.** The bar uses your theme's blue, turns yellow at
  75% full and red at 90%. When any drive is past 90%, the bar icon turns red
  too, so you notice before it fills up.
- **See which drive is busy.** While the panel is open, each drive shows how
  fast it's reading and writing right now (`Read 362 MB/s · Write 0 B/s`),
  updated every 3 seconds. A small light on the drive icon turns green while
  the drive is working, like the activity light on a PC case. Quiet drives
  say `Idle`. Activity is always a speed, never a percent, so it can't be
  mixed up with how full a drive is. Network shares have no activity line.
- **Click to open.** Click a drive and it opens in your file manager (Files
  on a stock Omarchy). Arrow keys or `j`/`k` move between drives, Enter opens
  one, `r` refreshes, Esc closes.
- **Follows your theme.** Colors and fonts come from the current Omarchy
  theme and change with it.
- **Starts with your desktop.** It's a bar widget, so it loads whenever the
  Omarchy shell does. No service or autostart entry needed.

Each drive appears once, even when it's mounted in several places (btrfs
subvolumes like `/` and `/home` show up as one "System" drive). `/boot` and
`/efi` are hidden by default.

## Install

```bash
omarchy plugin add https://github.com/neko-legends/omarchy-disk.git --enable
```

Pick where it goes in the bar when asked (it defaults to the right side). Or
move it later:

```bash
omarchy bar move nekolegends.disks --section right
```

### Update / remove

```bash
omarchy plugin update nekolegends.disks
omarchy plugin remove nekolegends.disks
```

## Using it

| Action | What happens |
| --- | --- |
| Left-click the bar icon | Open or close the panel |
| Right-click the bar icon | Show or hide the free space on `/` next to the icon |
| Hover the bar icon | Total free space, and how many drives are nearly full |
| Click a drive | Open it in your file manager |
| `↑`/`↓` or `j`/`k`, then Enter | Same, from the keyboard |
| `r` | Refresh now |

From a terminal or keybinding:

```bash
omarchy-shell nekolegends.disks toggle
omarchy-shell nekolegends.disks refresh
```

## Settings

Add any of these to the widget's entry in `~/.config/omarchy/shell.json`.
The shell reloads it as soon as you save.

```json
{
  "id": "nekolegends.disks",
  "hidden": ["/boot", "/efi"],
  "warnAt": 0.75,
  "criticalAt": 0.9,
  "alertInBar": true,
  "showLabel": false,
  "fileManager": "",
  "activityInterval": 3
}
```

| Setting | Default | Meaning |
| --- | --- | --- |
| `hidden` | `["/boot", "/efi"]` | Mount points to leave out (anything under them is hidden too). Use `[]` to show everything. |
| `warnAt` | `0.75` | How full (0–1) a drive is before its bar turns yellow. |
| `criticalAt` | `0.9` | How full before it turns red. |
| `alertInBar` | `true` | Turn the bar icon red when any drive is past `criticalAt`. |
| `showLabel` | `false` | Show the free space on `/` next to the bar icon. Right-click toggles it. |
| `activityInterval` | `3` | Seconds between activity updates while the panel is open (1–60). |
| `fileManager` | `""` | Command to open a drive with, e.g. `"nautilus"` or `"thunar"`. Empty means `xdg-open`, your default file manager. |

## How it works

The bundled `disks.sh` runs `findmnt` for sizes and `lsblk` to work out what
kind of drive each one is (it follows LUKS and LVM down to the physical disk).
It doesn't write anything, needs no root, and makes no network calls. It runs
when you open the panel, every 10 seconds while the panel is open, and once a
minute otherwise. A stuck network mount can't hang it: the scan gives up after
5 seconds.

Activity comes from `io.sh`, which reads each drive's read and write counters
from `/sys/class/block/<device>/stat` and nothing else. The panel compares
two readings to get bytes per second. It only runs while the panel is open,
so a closed panel costs nothing. For an encrypted drive (LUKS) the activity
is measured on the unlocked volume, which is the drive you're using.

Sizes use binary units with the familiar labels (1 GB = 1024³ bytes), the same
way `df -h` and Windows Explorer show them. "Free" is the space you can
actually write to, so it matches `df`'s Avail column and Use%.

The code is plain QML on top of Omarchy's shell kit (`Panel`,
`KeyboardPanel`, `CursorSurface`), so it looks and behaves like the built-in
panels. Drive names and mount points are shown as plain text only.

## Development

```bash
git clone https://github.com/neko-legends/omarchy-disk.git
cd omarchy-disk
node --test tests                 # parsing, sizes, colors, activity rates
omarchy plugin validate .         # manifest check
bash disks.sh                     # what the panel will see
bash io.sh sda1 nvme0n1p2         # raw activity counters
```

To try changes, copy the folder to `~/.config/omarchy/plugins/nekolegends.disks/`
and enable it with `omarchy plugin enable nekolegends.disks --section right`.
If an edit doesn't show up, run `omarchy restart shell`.

Translations go in `i18n/<language>.json` (see `i18n/en.json` for the keys).
Pull requests welcome.

## License

MIT, see [LICENSE](LICENSE).
