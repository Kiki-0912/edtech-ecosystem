// Packages the extension for the stores, with no dependencies:
//   node apps/extension/build.mjs
// writes apps/extension/dist/integrity-lens-<version>-firefox.xpi (upload to
// addons.mozilla.org) and ...-chrome.zip (Chrome Web Store / Edge Add-ons).
// Each gets a manifest trimmed to what that browser reads, so neither store
// warns about the other browser's keys. The source files are copied unchanged.
import { mkdirSync, readFileSync, readdirSync, statSync, writeFileSync } from "node:fs";
import { dirname, join, relative } from "node:path";
import { fileURLToPath } from "node:url";
import { crc32, deflateRawSync } from "node:zlib";

const ROOT = dirname(fileURLToPath(import.meta.url));
const INCLUDE = ["icons", "src"];

function listFiles(dir) {
  return readdirSync(dir)
    .sort()
    .flatMap((name) => {
      const path = join(dir, name);
      return statSync(path).isDirectory() ? listFiles(path) : [path];
    });
}

export function firefoxManifest(manifest) {
  const copy = structuredClone(manifest);
  delete copy.minimum_chrome_version;
  delete copy.background.service_worker;
  return copy;
}

export function chromeManifest(manifest) {
  const copy = structuredClone(manifest);
  delete copy.browser_specific_settings;
  delete copy.background.scripts;
  return copy;
}

/** A plain ZIP archive (deflate, fixed 1980 timestamps, so builds are reproducible). */
export function zip(entries) {
  const locals = [];
  const centrals = [];
  let offset = 0;
  for (const { name, data } of entries) {
    const nameBytes = Buffer.from(name, "utf8");
    const packed = deflateRawSync(data, { level: 9 });
    const crc = crc32(data);
    const header = (signature, extra) => {
      const fields = Buffer.alloc(extra ? 46 : 30);
      let at = 0;
      const u32 = (v) => (fields.writeUInt32LE(v >>> 0, at), (at += 4));
      const u16 = (v) => (fields.writeUInt16LE(v, at), (at += 2));
      u32(signature);
      if (extra) u16(20); // version made by
      u16(20); // version needed
      u16(0x0800); // UTF-8 names
      u16(8); // deflate
      u16(0); // time
      u16(0x21); // date: 1980-01-01
      u32(crc);
      u32(packed.length);
      u32(data.length);
      u16(nameBytes.length);
      u16(0); // extra length
      if (extra) {
        u16(0); // comment length
        u16(0); // disk
        u16(0); // internal attributes
        u32(0); // external attributes
        u32(offset);
      }
      return fields;
    };
    const local = Buffer.concat([header(0x04034b50, false), nameBytes, packed]);
    locals.push(local);
    centrals.push(Buffer.concat([header(0x02014b50, true), nameBytes]));
    offset += local.length;
  }
  const central = Buffer.concat(centrals);
  const end = Buffer.alloc(22);
  end.writeUInt32LE(0x06054b50, 0);
  end.writeUInt16LE(entries.length, 8);
  end.writeUInt16LE(entries.length, 10);
  end.writeUInt32LE(central.length, 12);
  end.writeUInt32LE(offset, 16);
  return Buffer.concat([...locals, central, end]);
}

function build() {
  const manifest = JSON.parse(readFileSync(join(ROOT, "manifest.json"), "utf8"));
  const files = INCLUDE.flatMap((dir) => listFiles(join(ROOT, dir))).map((path) => ({
    name: relative(ROOT, path).split("\\").join("/"),
    data: readFileSync(path),
  }));
  const outDir = join(ROOT, "dist");
  mkdirSync(outDir, { recursive: true });

  const targets = [
    ["firefox.xpi", firefoxManifest(manifest)],
    ["chrome.zip", chromeManifest(manifest)],
  ];
  for (const [suffix, targetManifest] of targets) {
    const entries = [
      { name: "manifest.json", data: Buffer.from(`${JSON.stringify(targetManifest, null, 2)}\n`) },
      ...files,
    ];
    const out = join(outDir, `integrity-lens-${manifest.version}-${suffix}`);
    writeFileSync(out, zip(entries));
    console.log(`${relative(process.cwd(), out)} (${entries.length} files)`);
  }
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  build();
}
