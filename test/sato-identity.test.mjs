import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync, readdirSync} from 'node:fs';
import {spawnSync} from 'node:child_process';
const ios = 'native/ios-app/';
const read = file => readFileSync(ios+file, 'utf8');
const catalog = file => JSON.parse(read(file)).strings;

test('The phone, widget and launcher share the Sato identity', () => {
  const project = read('project-base.yml');
  assert.match(project, /SATO_BUNDLE_ID: com\.chenjueci\.sato\n/);
  assert.match(project, /SATO_APP_GROUP: group\.com\.chenjueci\.sato\n/);
  assert.match(project, /CFBundleURLSchemes: \[sato\]/);
  assert.match(project, /SATO_DISPLAY_NAME: Sato\n/);
  const info = catalog('Sato/InfoPlist.xcstrings').CFBundleDisplayName.localizations;
  for (const locale of ['en','zh-Hans','zh-Hant']) assert.equal(info[locale].stringUnit.value, 'Sato');
  for (const dir of ['Sato','SatoTunnel','SatoWidgets','Shared']) {
    for (const file of readdirSync(ios+dir,{recursive:true})) {
      assert.doesNotMatch(file, /Poki|\.usdz$|Bear.*\.png$/i);
      if (file.endsWith('.xcstrings')) assert.doesNotMatch(read(dir+'/'+file), /poki/i);
    }
  }
  const icon=readFileSync(ios+'Artwork/Sato.png');
  assert.deepEqual([icon.readUInt32BE(16),icon.readUInt32BE(20),icon[25]], [1024,1024,2]);
  assert.match(read('Sato/App/WhatsNew.swift'),new RegExp('version: "'+read('VERSION').trim()+'"'));
});

test('Unsigned package validation accepts both Sato editions and rejects a mixed bundle before signing', () => {
  const validator = read('scripts/package-app.sh').split("<<'PY'\n")[1].split('\nPY\n')[0];
  for(const [edition,invalid] of [['local',false],['external',false],['external',true]]) {
    const fixture = String.raw`
import tempfile,sys,pathlib,plistlib
d=tempfile.TemporaryDirectory()
root=pathlib.Path(d.name)/"Sato.app"
edition=sys.argv[1]
for name,suffix in [("", ""),("SatoWidgets",".widgets")]+([("SatoTunnel",".tunnel")] if edition=="local" else []):
    b=root/"PlugIns"/(name+".appex") if name else root
    b.mkdir(parents=True,exist_ok=True)
    data=dict(CFBundleShortVersionString="0.1.0",CFBundleVersion="1",CFBundleDisplayName="Sato",CFBundleExecutable="Sato",
        CFBundleURLTypes=[dict(CFBundleURLSchemes=["sato"])],SatoAppGroup="group.com.chenjueci.sato",
        CFBundleIdentifier=("old.bundle" if name=="SatoWidgets" and sys.argv[2]=="true" else "com.chenjueci.sato")+suffix,
        NSExtension=dict(NSExtensionPointIdentifier="com.apple.networkextension.packet-tunnel",NSExtensionPrincipalClass="SatoTunnel.PacketTunnelProvider"))
    (b/"Info.plist").write_bytes(plistlib.dumps(data))
sys.argv=["check",str(root),edition,"0.1.0","1"]
`;
    const run=spawnSync('python3',['-c',fixture+validator,edition,String(invalid)],{encoding:'utf8'});
    if(invalid) assert.match(run.stderr,/Incorrect unsigned bundle ID for SatoWidgets/);
    else assert.equal(run.status,0,run.stderr);
  }
});
