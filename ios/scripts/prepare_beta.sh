#!/bin/bash
# Build and inspect a Release archive. Does not upload, export an IPA, or publish a beta.
# Default is unsigned for local QA. --signed uses LOCAL signing, not a distribution guarantee.
set -euo pipefail
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
cd "$(dirname "$0")/../.."
signing=(CODE_SIGNING_ALLOWED=NO)
if [ "${1:-}" = "--signed" ]; then signing=(-allowProvisioningUpdates); shift; fi
if [ "$#" -ne 0 ]; then echo "Usage: $0 [--signed]" >&2; exit 2; fi
stamp="$(date -u +%Y%m%dT%H%M%SZ)"
archive="$HOME/Library/Developer/Xcode/Archives/Vantage-beta-$stamp.xcarchive"
log="${TMPDIR:-/tmp}/vantage-beta-archive-$stamp.log"
[ ! -e "$archive" ] || { echo "Archive already exists: $archive" >&2; exit 1; }
echo "Archive: $archive"
echo "Log: $log"
if ! xcodebuild -project ios/VantageMobile.xcodeproj -scheme VantageMobile -configuration Release \
    -destination 'generic/platform=iOS' -derivedDataPath "$HOME/Library/Caches/Vantage-beta-release" \
    -archivePath "$archive" "${signing[@]}" -quiet archive > "$log" 2>&1; then
    tail -n 60 "$log" >&2
    exit 1
fi
python3 - "$archive" <<'PY'
import json, plistlib, sys
from pathlib import Path
archive=Path(sys.argv[1]);app=archive/'Products/Applications/VantageMobile.app'
with (app/'Info.plist').open('rb') as f:info=plistlib.load(f)
with (app/'PrivacyInfo.xcprivacy').open('rb') as f:privacy=plistlib.load(f)
assert info.get('NSCameraUsageDescription') and info.get('NSMicrophoneUsageDescription')
assert 'processing' in info.get('UIBackgroundModes',[])
bundle=info['CFBundleIdentifier']
assert bundle+'.analysis' in info.get('BGTaskSchedulerPermittedIdentifiers',[])
assert bundle+'.continued.*' in info.get('BGTaskSchedulerPermittedIdentifiers',[])
assert (app/'VantageDetector.mlmodelc').is_dir(), 'Missing compiled detector'
assert privacy.get('NSPrivacyTracking') is False
assert privacy.get('NSPrivacyCollectedDataTypes')==[]
reasons={a['NSPrivacyAccessedAPIType']:a['NSPrivacyAccessedAPITypeReasons'] for a in privacy['NSPrivacyAccessedAPITypes']}
assert 'C617.1' in reasons['NSPrivacyAccessedAPICategoryFileTimestamp']
assert 'E174.1' in reasons['NSPrivacyAccessedAPICategoryDiskSpace']
summary=dict(archive=str(archive),bundle=bundle,version=info['CFBundleShortVersionString'],build=info['CFBundleVersion'],
             privacy_manifest_present=True,model_present=True,profile_present=(app/'embedded.mobileprovision').exists(),
             status='Release archive validated locally; NOT uploaded or approved for distribution',
             remaining=['paid Apple Developer/App Store Connect signing and export','physical iPhone camera/mic/background acceptance','owner-reviewed privacy/support URLs and beta metadata'])
(archive/'beta-readiness.json').write_text(json.dumps(summary,indent=2)+'\n')
print(json.dumps(summary,indent=2))
PY
