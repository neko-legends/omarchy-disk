// Pure helpers for Panel.qml, also loaded by the node tests.
// Everything read from disks.sh is treated as untrusted: only "disk" lines,
// only whole non-negative byte counts, short strings, bounded counts.

var MAX_INPUT = 65536
var MAX_DISKS = 64
var KINDS = ["nvme", "ssd", "hdd", "usb", "sd", "optical", "network", "drive"]

function text(raw, max) {
  return String(raw == null ? "" : raw).replace(/[\u0000-\u001f\u007f]/g, "").trim().slice(0, max)
}

function count(raw) {
  if (!/^[0-9]{1,20}$/.test(String(raw))) return NaN
  var v = Number(raw)
  return isFinite(v) ? v : NaN
}

function parse(input) {
  var out = []
  var lines = String(input || "").slice(0, MAX_INPUT).split("\n")
  for (var i = 0; i < lines.length && out.length < MAX_DISKS; i++) {
    var f = lines[i].split("\t")
    if (f.length !== 10 || f[0] !== "disk") continue
    var size = count(f[3]), used = count(f[4]), avail = count(f[5])
    if (isNaN(size) || isNaN(used) || isNaN(avail) || size <= 0) continue
    var mount = text(f[6], 200)
    if (mount.charAt(0) !== "/") continue
    var kind = text(f[8], 16)
    out.push({
      device: text(f[1], 120),
      fstype: text(f[2], 24),
      size: size,
      used: used,
      avail: avail,
      mount: mount,
      label: text(f[7], 64),
      kind: KINDS.indexOf(kind) >= 0 ? kind : "drive",
      model: text(f[9], 80)
    })
  }
  return sortDisks(out)
}

// "/" first, then by mount point, so the order stays put between refreshes.
function sortDisks(disks) {
  return disks.slice().sort(function(a, b) {
    if (a.mount === "/") return -1
    if (b.mount === "/") return 1
    return a.mount < b.mount ? -1 : (a.mount > b.mount ? 1 : 0)
  })
}

// Drop mount points the user hid; a hidden "/boot" also hides "/boot/efi".
function visible(disks, hidden) {
  var list = Array.isArray(hidden) ? hidden.map(function(h) { return String(h).replace(/\/+$/, "") || "/" }) : []
  return disks.filter(function(d) {
    for (var i = 0; i < list.length; i++) {
      if (d.mount === list[i]) return false
      if (list[i] !== "/" && d.mount.indexOf(list[i] + "/") === 0) return false
    }
    return true
  })
}

// Same figure df shows as Use%: the space reserved for root is not "free".
function fraction(d) {
  var denom = d.used + d.avail
  return denom > 0 ? Math.min(1, Math.max(0, d.used / denom)) : 0
}

function level(f, warnAt, criticalAt) {
  if (f >= criticalAt) return "critical"
  if (f >= warnAt) return "warn"
  return "ok"
}

// Binary units labelled the way Windows and df -h do it: 1 GB = 1024^3 bytes.
function bytes(n) {
  var units = ["B", "KB", "MB", "GB", "TB", "PB"]
  var v = Math.max(0, Number(n) || 0)
  var i = 0
  while (v >= 1024 && i < units.length - 1) { v /= 1024; i++ }
  var decimals = i === 0 ? 0 : (v < 10 ? (i >= 4 ? 2 : 1) : (v < 100 && i >= 4 ? 1 : 0))
  var p = Math.pow(10, decimals)
  return { value: Math.round(v * p) / p, unit: units[i], decimals: decimals }
}

// Display name: the filesystem label, else the mount point's last part.
function name(d) {
  if (d.label) return d.label
  if (d.mount === "/") return ""
  var parts = d.mount.split("/").filter(function(p) { return p.length > 0 })
  return parts.length ? parts[parts.length - 1] : d.mount
}

function totals(disks) {
  var t = { size: 0, used: 0, avail: 0 }
  for (var i = 0; i < disks.length; i++) {
    t.size += disks[i].size
    t.used += disks[i].used
    t.avail += disks[i].avail
  }
  return t
}

// Reads a named color ("blue = \"#7aa2f7\"") from an Omarchy colors.toml.
function themeColor(toml, key) {
  var re = new RegExp("^\\s*" + key + "\\s*=\\s*[\"']?(#[0-9a-fA-F]{6})[\"']?\\s*(#.*)?$", "m")
  var m = re.exec(String(toml || "").slice(0, MAX_INPUT))
  return m ? m[1] : ""
}

if (typeof module !== "undefined") {
  module.exports = { parse: parse, visible: visible, fraction: fraction, level: level, bytes: bytes,
    name: name, totals: totals, themeColor: themeColor, sortDisks: sortDisks }
}
