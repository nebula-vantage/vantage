#!/bin/bash
# Sign and upload on a disposable GitHub-hosted Mac. Never run this on a developer's login keychain.
set -euo pipefail
set +x
umask 077

fail() { printf '::error::%s\n' "$*" >&2; exit 1; }
[[ ${GITHUB_ACTIONS:-} == true && ${RUNNER_ENVIRONMENT:-} == github-hosted && ${GITHUB_REF:-} == refs/heads/main ]] \
    || fail 'TestFlight uploads run on a GitHub-hosted runner from main only.'
[[ ${1:-} =~ ^[1-9][0-9]{0,3}$ ]] || fail 'Provide a positive build number of at most four digits.'
build_number=$1
cd "$(dirname "$0")/../.."

for name in APPLE_TEAM_ID ASC_KEY_ID ASC_ISSUER_ID ASC_PRIVATE_KEY \
    IOS_DISTRIBUTION_P12_BASE64 IOS_DISTRIBUTION_P12_PASSWORD IOS_APPSTORE_PROFILE_BASE64; do
    [[ -n ${!name:-} ]] || fail "Missing $name in the testflight environment. See ios/TestFlight.md."
done
[[ $APPLE_TEAM_ID =~ ^[A-Z0-9]{10}$ ]] || fail 'Invalid APPLE_TEAM_ID.'
[[ $ASC_KEY_ID =~ ^[A-Z0-9]{10}$ ]] || fail 'Invalid ASC_KEY_ID.'
[[ $ASC_ISSUER_ID =~ ^[0-9a-fA-F-]{36}$ ]] || fail 'Invalid ASC_ISSUER_ID.'

bundle=com.vantage.detectorprototype
scratch=$(mktemp -d "$RUNNER_TEMP/vantage-testflight.XXXXXXXX")
keychain="$scratch/release.keychain-db"
profile_dest=''
cleanup() {
    security delete-keychain "$keychain" >/dev/null 2>&1 || true
    if [[ -n $profile_dest ]]; then rm -f "$profile_dest"; fi
    rm -rf "$scratch"
}
trap cleanup EXIT

printf '%s' "$IOS_DISTRIBUTION_P12_BASE64" | base64 -D > "$scratch/distribution.p12"
printf '%s' "$IOS_APPSTORE_PROFILE_BASE64" | base64 -D > "$scratch/distribution.mobileprovision"
printf '%s\n' "$ASC_PRIVATE_KEY" > "$scratch/AuthKey_$ASC_KEY_ID.p8"
unset ASC_PRIVATE_KEY IOS_DISTRIBUTION_P12_BASE64 IOS_APPSTORE_PROFILE_BASE64

security cms -D -i "$scratch/distribution.mobileprovision" > "$scratch/profile.plist"
read_profile() { /usr/libexec/PlistBuddy -c "Print :$1" "$scratch/profile.plist"; }
[[ $(read_profile TeamIdentifier:0) == "$APPLE_TEAM_ID" ]] || fail 'Provisioning profile is for a different team.'
# Older bundle IDs can have an App ID prefix different from the Team ID.
app_id_prefix=$(read_profile ApplicationIdentifierPrefix:0)
[[ $(read_profile Entitlements:application-identifier) == "$app_id_prefix.$bundle" ]] \
    || fail "Provisioning profile must match $bundle."
[[ $(read_profile Entitlements:get-task-allow) == false ]] || fail 'An App Store distribution profile is required.'
if read_profile ProvisionedDevices >/dev/null 2>&1 || [[ $(read_profile ProvisionsAllDevices 2>/dev/null || true) == true ]]; then
    fail 'Use an App Store Connect profile, not a development, ad hoc or enterprise profile.'
fi
uuid=$(read_profile UUID)
[[ $uuid =~ ^[0-9A-Fa-f-]{36}$ ]] || fail 'Invalid profile UUID.'
profile_dir="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
mkdir -p "$profile_dir"
if [[ ! -e "$profile_dir/$uuid.mobileprovision" ]]; then
    profile_dest="$profile_dir/$uuid.mobileprovision"
    cp "$scratch/distribution.mobileprovision" "$profile_dest"
fi

key_password=$(openssl rand -hex 24)
security create-keychain -p "$key_password" "$keychain"
security set-keychain-settings -lut 3600 "$keychain"
security unlock-keychain -p "$key_password" "$keychain"
security import "$scratch/distribution.p12" -k "$keychain" -P "$IOS_DISTRIBUTION_P12_PASSWORD" \
    -T /usr/bin/codesign -T /usr/bin/security
unset IOS_DISTRIBUTION_P12_PASSWORD
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$key_password" "$keychain" >/dev/null
security list-keychains -d user -s "$keychain"
identity=$(security find-identity -v -p codesigning "$keychain" | awk '/"Apple Distribution:/{ if (!seen++) print $2 }')
[[ $identity =~ ^[A-F0-9]{40}$ ]] || fail 'No valid Apple Distribution identity found. Export the certificate and private key as a .p12.'

archive="$scratch/Vantage.xcarchive"
# '$(CI_VANTAGE_USAGE_KEY)' stays unexpanded: xcodebuild reads the key from the environment,
# so it never appears in the command line or the log.
# shellcheck disable=SC2016
xcodebuild -project ios/VantageMobile.xcodeproj -scheme VantageMobile -configuration Release \
    -destination 'generic/platform=iOS' -archivePath "$archive" -derivedDataPath "$scratch/DerivedData" \
    "CURRENT_PROJECT_VERSION=$build_number" "DEVELOPMENT_TEAM=$APPLE_TEAM_ID" \
    'VANTAGE_USAGE_KEY=$(CI_VANTAGE_USAGE_KEY)' \
    CODE_SIGN_STYLE=Manual "CODE_SIGN_IDENTITY=$identity" "PROVISIONING_PROFILE_SPECIFIER=$uuid" \
    -quiet archive

archive_info="$archive/Products/Applications/VantageMobile.app/Info.plist"
[[ $(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$archive_info") == "$bundle" ]] \
    || fail 'Archive bundle ID differs from the TestFlight app.'
[[ $(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$archive_info") == "$build_number" ]] \
    || fail 'Archive build number differs from CI build number.'
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$archive_info")

cat > "$scratch/ExportOptions.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
    <key>method</key><string>app-store-connect</string>
    <key>destination</key><string>upload</string>
    <key>teamID</key><string>$APPLE_TEAM_ID</string>
    <key>signingStyle</key><string>manual</string>
    <key>signingCertificate</key><string>$identity</string>
    <key>provisioningProfiles</key><dict><key>$bundle</key><string>$uuid</string></dict>
    <key>manageAppVersionAndBuildNumber</key><false/>
    <key>uploadSymbols</key><true/>
</dict></plist>
EOF

xcodebuild -exportArchive -archivePath "$archive" -exportPath "$scratch/Export" \
    -exportOptionsPlist "$scratch/ExportOptions.plist" -allowProvisioningUpdates \
    -authenticationKeyPath "$scratch/AuthKey_$ASC_KEY_ID.p8" \
    -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID"

printf 'Uploaded Vantage %s (%s) to App Store Connect for TestFlight processing.\n' "$version" "$build_number" \
    >> "$GITHUB_STEP_SUMMARY"
