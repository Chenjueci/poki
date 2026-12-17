#!/bin/bash
# Package an unsigned build. Checks that the app and every extension carry the release version, as
# xcodebuild set it (MARKETING_VERSION and CURRENT_PROJECT_VERSION); a build without it is refused,
# not fixed up here, so ios-app.yml's check of the IPA can catch it.
set -euo pipefail
if [ "$#" != 5 ]; then
  echo "Usage: package-app.sh Sato.app local|external output.ipa version build" >&2
  exit 2
fi
app="$1"; edition="$2"; output="$3"; version="$4"; build="$5"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/Payload"
ditto "$app" "$stage/Payload/Sato.app"
python3 - "$stage/Payload/Sato.app" "$edition" "$version" "$build" <<'PY'
import pathlib, plistlib, sys
app, edition, version, build = pathlib.Path(sys.argv[1]), *sys.argv[2:]
if edition not in ('local', 'external'):
    raise SystemExit('Expected local or external connection edition')
extensions = {p.name for p in (app / 'PlugIns').glob('*.appex')}
expected = {'SatoWidgets.appex'} | ({'SatoTunnel.appex'} if edition == 'local' else set())
if extensions != expected:
    raise SystemExit(f'Wrong extensions for {edition}: {sorted(extensions)}')
if edition == 'local':
    with (app / 'PlugIns/SatoTunnel.appex/Info.plist').open('rb') as f:
        extension = plistlib.load(f).get('NSExtension', {})
    if extension.get('NSExtensionPointIdentifier') != 'com.apple.networkextension.packet-tunnel':
        raise SystemExit('Missing packet-tunnel extension point')
    if extension.get('NSExtensionPrincipalClass') != 'SatoTunnel.PacketTunnelProvider':
        raise SystemExit('Wrong packet-tunnel entry point')
for bundle in [app, *sorted((app / 'PlugIns').glob('*.appex'))]:
    with (bundle / 'Info.plist').open('rb') as f:
        info = plistlib.load(f)
    suffix = {'Sato.app': '', 'SatoWidgets.appex': '.widgets', 'SatoTunnel.appex': '.tunnel'}[bundle.name]
    if info.get('CFBundleIdentifier') != 'com.chenjueci.sato' + suffix:
        raise SystemExit(f'Incorrect unsigned bundle ID for {bundle.name}')
    if info.get('SatoAppGroup') != 'group.com.chenjueci.sato' and suffix != '.tunnel':
        raise SystemExit(f'Incorrect shared app group for {bundle.name}')
    if bundle == app:
        if info.get('CFBundleDisplayName') != 'Sato' or info.get('CFBundleExecutable') != 'Sato':
            raise SystemExit('Unexpected iOS application identity')
        schemes = {s for entry in info.get('CFBundleURLTypes', []) for s in entry.get('CFBundleURLSchemes', [])}
        if 'sato' not in schemes or 'poki' in schemes:
            raise SystemExit('Invalid Sato deep links')
        if any(bundle.rglob('*.usdz')) or any(bundle.rglob('*Bear*.png')):
            raise SystemExit('Unexpected legacy character asset')
    found = (info.get('CFBundleShortVersionString'), info.get('CFBundleVersion'))
    if found != (version, build):
        raise SystemExit(f'{bundle.name} was built as {found[0]} ({found[1]}), expected {version} ({build}): pass MARKETING_VERSION and CURRENT_PROJECT_VERSION to xcodebuild')
print(f'{edition}: app and {len(extensions)} extensions, version {version} ({build})')
PY
mkdir -p "$(dirname "$output")"
ditto -c -k --keepParent --norsrc "$stage/Payload" "$output"
