// Windows desktop export (WINDOWS_DESKTOP_EXPORT_REPORT.md): writes the app's
// icon and version details (name "Last Light", version) into LastLight.exe.
//
// Godot does this itself during the export when the editor settings
// export/windows/rcedit (and, on Linux or macOS, export/windows/wine) point at
// rcedit. Where that isn't set up, or Wine can't run, this does the same with the
// pure-JavaScript "resedit" package (MIT). (The game data is in LastLight.pck,
// beside the .exe, so rewriting the .exe can't touch it.)
//   npm install resedit@2.0.3 pe-library@1.0.1     (once, anywhere on NODE_PATH)
//   node tools/set_exe_resources.cjs build/windows/LastLight.exe game/icon.ico 0.1.0 ["Product name" [OriginalFileName]]
// (the launcher: ... build/launcher/LastLightLauncher.exe launcher/icon.ico 0.1.0 "Last Light Launcher" LastLightLauncher)
const fs = require('fs');
const ResEdit = require('resedit');
const PELibrary = require('pe-library');

const [exePath, icoPath, version, productArg, baseArg] = process.argv.slice(2);
const product = productArg || 'Last Light';
const base = baseArg || 'LastLight';
if (!exePath || !icoPath || !version) {
  console.error('usage: node set_exe_resources.cjs <exe> <ico> <version>');
  process.exit(1);
}
const data = fs.readFileSync(exePath);
const exe = PELibrary.NtExecutable.from(data, { ignoreCert: true });
const res = PELibrary.NtExecutableResource.from(exe);

const ico = ResEdit.Data.IconFile.from(fs.readFileSync(icoPath));
const groups = ResEdit.Resource.IconGroupEntry.fromEntries(res.entries);
const groupId = groups.length ? groups[0].id : 1;
const lang = groups.length ? groups[0].lang : 1033;
ResEdit.Resource.IconGroupEntry.replaceIconsForResource(res.entries, groupId, lang, ico.icons.map((i) => i.data));

const vi = ResEdit.Resource.VersionInfo.fromEntries(res.entries)[0] || ResEdit.Resource.VersionInfo.createEmpty();
const [a, b, c] = version.split('.').map((n) => parseInt(n, 10) || 0);
vi.setFileVersion(a, b, c, 0, 1033);
vi.setProductVersion(a, b, c, 0, 1033);
vi.setStringValues({ lang: 1033, codepage: 1200 }, {
  ProductName: product,
  FileDescription: product,
  CompanyName: '',
  InternalName: base,
  OriginalFilename: `${base}.exe`,
  FileVersion: version,
  ProductVersion: version,
  LegalCopyright: '',
});
vi.outputToResourceEntries(res.entries);
res.outputResource(exe);
const out = Buffer.from(exe.generate());
fs.writeFileSync(exePath, out);
console.log(`resources set: ${exePath} (${data.length} -> ${out.length} bytes)`);
