// Run with: node --test tests
const test = require("node:test")
const assert = require("node:assert")
const M = require("../Model.js")

const line = (mount, size, used, avail, extra = {}) =>
  ["disk", extra.device || "/dev/sda1", extra.fstype || "ext4", size, used, avail, mount,
    extra.label || "", extra.kind || "ssd", extra.model || "Disk"].join("\t")

test("parses disk lines and sorts / first", () => {
  const d = M.parse([line("/mnt/b", 100, 40, 60), line("/", 200, 50, 150, { kind: "nvme" }), line("/mnt/a", 10, 1, 9)].join("\n"))
  assert.deepStrictEqual(d.map(x => x.mount), ["/", "/mnt/a", "/mnt/b"])
  assert.strictEqual(d[0].kind, "nvme")
  assert.strictEqual(d[0].size, 200)
})

test("rejects bad numbers, wrong arity, relative mounts and unknown kinds", () => {
  const d = M.parse([
    line("/x", "-1", 0, 0), line("/x", "1e9", 0, 0), line("/x", 0, 0, 0), line("relative", 10, 1, 9),
    "disk\tonly\tfour\tfields", "evil\t" + line("/x", 10, 1, 9),
    line("/ok", 10, 1, 9, { kind: "<b>bold</b>" })
  ].join("\n"))
  assert.strictEqual(d.length, 1)
  assert.strictEqual(d[0].kind, "drive")
})

test("strips control characters and bounds input", () => {
  const d = M.parse(line("/mnt/x", 10, 1, 9, { label: "a\u0007b" }))
  assert.strictEqual(d[0].label, "ab")
  assert.strictEqual(M.parse("x".repeat(100000) + "\n" + line("/", 10, 1, 9)).length, 0)
})

test("keeps markup-shaped labels as literal text", () => {
  const d = M.parse(line("/mnt/x", 10, 1, 9, { label: '<img src="https://example.invalid/t">' }))
  assert.strictEqual(d[0].label, '<img src="https://example.invalid/t">')
})

test("hides mount points and their children", () => {
  const d = M.parse([line("/", 1, 0, 1), line("/boot", 1, 0, 1), line("/boot/efi", 1, 0, 1), line("/bootleg", 1, 0, 1)].join("\n"))
  assert.deepStrictEqual(M.visible(d, ["/boot/"]).map(x => x.mount), ["/", "/bootleg"])
  assert.strictEqual(M.visible(d, null).length, 4)
})

test("fraction matches df Use% and levels", () => {
  assert.strictEqual(M.fraction({ used: 90, avail: 10 }), 0.9)
  assert.strictEqual(M.fraction({ used: 0, avail: 0 }), 0)
  assert.strictEqual(M.level(0.5, 0.75, 0.9), "ok")
  assert.strictEqual(M.level(0.8, 0.75, 0.9), "warn")
  assert.strictEqual(M.level(0.9, 0.75, 0.9), "critical")
})

test("formats binary sizes like df -h", () => {
  const G = 1024 ** 3, T = 1024 ** 4
  assert.deepStrictEqual(M.bytes(717 * G), { value: 717, unit: "GB", decimals: 0 })
  assert.deepStrictEqual(M.bytes(1.4 * T), { value: 1.4, unit: "TB", decimals: 2 })
  assert.deepStrictEqual(M.bytes(12.34 * T), { value: 12.3, unit: "TB", decimals: 1 })
  assert.deepStrictEqual(M.bytes(5.5 * G), { value: 5.5, unit: "GB", decimals: 1 })
})

test("names come from the label, then the mount point", () => {
  assert.strictEqual(M.name({ label: "Games", mount: "/mnt/g" }), "Games")
  assert.strictEqual(M.name({ label: "", mount: "/mnt/backup" }), "backup")
  assert.strictEqual(M.name({ label: "", mount: "/" }), "")
})

test("reads named theme colors", () => {
  const toml = 'accent = "#f4a7c0"\nblue = "#8ea8d8"\nbright_blue = "#ffffff"\nred = "#e8707f" # comment\n'
  assert.strictEqual(M.themeColor(toml, "blue"), "#8ea8d8")
  assert.strictEqual(M.themeColor(toml, "red"), "#e8707f")
  assert.strictEqual(M.themeColor(toml, "yellow"), "")
  assert.strictEqual(M.themeColor('blue = "red; x"', "blue"), "")
})

test("reads the kernel name for activity, and still parses the old format", () => {
  const withK = M.parse(line("/", 10, 1, 9) + "\tdm-0")
  assert.strictEqual(withK[0].kname, "dm-0")
  assert.strictEqual(M.parse(line("/", 10, 1, 9))[0].kname, "")
  assert.strictEqual(M.parse(line("/", 10, 1, 9) + "\t../etc")[0].kname, "")
  assert.strictEqual(M.parse(line("/", 10, 1, 9) + "\t.hidden")[0].kname, "")
  assert.deepStrictEqual(M.knames(M.parse([line("/", 10, 1, 9) + "\tsda1", line("/x", 10, 1, 9) + "\tsda1", line("/y", 10, 1, 9) + "\t"].join("\n"))), ["sda1"])
})

test("parses io counters and rejects junk", () => {
  const io = M.parseIo("io\tsda1\t100\t200\nio\t../x\t1\t1\nio\tsdb\t-1\t2\nnope\tsdc\t1\t1\nio\tsdd\t1\n")
  assert.deepStrictEqual(io, { sda1: [100, 200] })
})

test("activity rates in bytes per second", () => {
  const r = M.rates({ sda1: [0, 0], sdb: [10, 10] }, { sda1: [2048, 1024], sdb: [5, 10], sdc: [1, 1] }, 2000)
  assert.deepStrictEqual(r.sda1, { read: 524288, write: 262144 })
  assert.strictEqual(r.sdb, undefined)   // counter went backwards
  assert.strictEqual(r.sdc, undefined)   // no earlier sample
  assert.deepStrictEqual(M.rates(null, { sda1: [1, 1] }, 1000), {})
})
