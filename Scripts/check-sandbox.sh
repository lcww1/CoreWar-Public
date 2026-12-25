#!/bin/zsh
# Verify the local Release bundle from the shared Xcode scheme.
# Distribution profiles and App Store Connect validation are separate steps.
set -euo pipefail
if (( $# != 1 )); then
    echo 'Usage: zsh Scripts/check-sandbox.sh "/path/to/Core War.app"' >&2
    exit 2
fi
app="$1"
plist="$app/Contents/Info.plist"
/usr/bin/plutil -lint "$plist"
/usr/bin/codesign --verify --strict --all-architectures --verbose=2 "$app"
entitlements="$(/usr/bin/mktemp)"
trap '/bin/unlink "$entitlements"' EXIT
/usr/bin/codesign -d --entitlements - --xml "$app" > "$entitlements"
/usr/bin/python3 - "$app" "$entitlements" <<'PY'
from pathlib import Path
import plistlib
import sys

bundle = Path(sys.argv[1]) / 'Contents'
info = plistlib.loads((bundle / 'Info.plist').read_bytes())
grants = plistlib.loads(Path(sys.argv[2]).read_bytes())
for key in ('com.apple.security.app-sandbox', 'com.apple.security.files.user-selected.read-write'):
    if grants.get(key) is not True:
        sys.exit(f'Missing entitlement {key}')
for key in grants:
    if key.startswith('com.apple.security.') and key not in {
        'com.apple.security.app-sandbox', 'com.apple.security.files.user-selected.read-write'
    }:
        sys.exit(f'Unexpected sandbox or debug entitlement {key}')
if sorted(p.name for p in (bundle / 'MacOS').iterdir()) != [info['CFBundleExecutable']]:
    sys.exit('Unexpected executable in release bundle')
if any(p.name.lower() in ('pmars', 'corewar') for p in bundle.rglob('*') if p.is_file()):
    sys.exit('External simulator or CLI in application bundle')
print(info['CFBundleIdentifier'], info['CFBundleShortVersionString'], 'build', info['CFBundleVersion'])
print('Sandbox verified with user-selected file access.')
PY
