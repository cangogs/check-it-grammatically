#!/bin/bash
# local and local-dmg never contact Apple's notary service.
set -euo pipefail
cd "$(dirname "$0")/.."

die() { echo "$*" >&2; exit 1; }
mode=${1:-}
name="Check it Grammatically"
bundle_id=io.github.cangogs.check-it-grammatically
build="$PWD/build"
identity=${DEVELOPER_ID:-}
case "$mode" in
    local|local-dmg) ;;
    archive|notarize)
        [[ "$identity" == "Developer ID Application: "* ]] || die "Set DEVELOPER_ID to the full Developer ID Application identity."
        security find-identity -v -p codesigning | grep -F "\"$identity\"" >/dev/null || die "Developer ID Application signing identity unavailable."
        team=${identity##*(}
        team=${team%)}
        [[ "$team" =~ ^[A-Z0-9]{10}$ ]] || die "Missing Team ID in signing identity."
        if [[ "$mode" == notarize ]]; then
            : "${NOTARY_PROFILE:?Set NOTARY_PROFILE to an existing notarytool Keychain profile}"
        fi
        ;;
    organizer) [[ -d "${2:-}" ]] || die "Pass the path to the notarized app exported by Xcode." ;;
    *) die "Usage: scripts/package.sh local | local-dmg | archive | organizer APP | notarize [APP]" ;;
esac
[[ $# == 1 || ( $# == 2 && ( "$mode" == organizer || "$mode" == notarize ) ) ]] || die "Unexpected arguments."
mkdir -p "$build"
work=$(mktemp -d "$build/.package.XXXXXXXX")
mount="$work/mounted"
attached=false
cleanup() {
    if [[ "$attached" == true ]]; then
        hdiutil detach "$mount" -quiet || { echo "Detach $mount manually." >&2; return; }
    fi
    rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 1' INT TERM

check_app() {
    local bundle=$1
    [[ "$(plutil -extract CFBundleIdentifier raw "$bundle/Contents/Info.plist")" == "$bundle_id" ]] || die "Unexpected bundle identifier."
    lipo "$bundle/Contents/MacOS/$name" -verify_arch arm64 x86_64
    codesign --verify --strict --deep --all-architectures "$bundle"
}
check_distribution() {
    check_app "$1"
    codesign --display --verbose=4 "$1" 2>&1 | grep '^Authority=Developer ID Application: ' >/dev/null || die "Expected a Developer ID app."
    if [[ "$mode" == notarize ]]; then
        codesign --display --verbose=4 "$1" 2>&1 | grep -Fx "TeamIdentifier=$team" >/dev/null || die "App and disk image must share a Developer ID team."
    fi
    xcrun stapler validate "$1"
    spctl --assess --type execute --verbose=2 "$1"
}
submit() {
    local output="$work/submission.plist"
    xcrun notarytool submit "$1" --keychain-profile "$NOTARY_PROFILE" --wait --no-progress --output-format plist > "$output"
    plutil -extract id raw "$output"
    [[ "$(plutil -extract status raw "$output")" == Accepted ]] || die "Apple did not accept the submission. Review the notary log."
}

app="$build/Build/Products/Release/$name.app"
if [[ $# == 2 ]]; then
    # The Organizer export already has its own signature and ticket. Preserve both.
    app=$2
    check_distribution "$app"
else
    xcodegen
    args=(-scheme CheckItGrammatically -configuration Release -destination 'generic/platform=macOS'
          -derivedDataPath "$build" ONLY_ACTIVE_ARCH=NO 'ARCHS=arm64 x86_64')
    if [[ "$mode" == archive ]]; then
        dest="$build/CheckItGrammatically.xcarchive"
        xcodebuild "${args[@]}" -archivePath "$dest" CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM="$team" CODE_SIGN_IDENTITY="$identity" archive
        check_app "$dest/Products/Applications/$name.app"
        echo "In Xcode Organizer, choose Distribute App and Direct Distribution for $dest."
        exit 0
    fi
    xcodebuild "${args[@]}" CODE_SIGNING_ALLOWED=NO build
    if [[ "$mode" == notarize ]]; then
        codesign --force --sign "$identity" --timestamp --options runtime "$app"
        check_app "$app"
        ditto -c -k --keepParent "$app" "$work/submit.zip"
        submit "$work/submit.zip"
        xcrun stapler staple "$app"
        check_distribution "$app"
    else
        codesign --force --sign - --options runtime "$app"
        check_app "$app"
        if [[ "$mode" == local ]]; then
            ditto -c -k --keepParent "$app" "$build/CheckItGrammatically-local.zip"
            echo "Created $build/CheckItGrammatically-local.zip"
            exit 0
        fi
    fi
fi

version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "Unexpected app version."
output="CheckItGrammatically-$version.dmg"
case "$mode" in
    local-dmg) output="CheckItGrammatically-local.dmg" ;;
    organizer) output="CheckItGrammatically-$version-organizer.dmg" ;;
esac
dmg="$work/$output"
mkdir "$work/root" "$mount"
ditto "$app" "$work/root/$name.app"
ln -s /Applications "$work/root/Applications"
hdiutil create -quiet -volname "$name" -fs HFS+ -format UDZO -srcfolder "$work/root" "$dmg"
if [[ "$mode" == notarize ]]; then
    codesign --sign "$identity" --timestamp --identifier "$bundle_id.dmg" "$dmg"
    codesign --verify --strict "$dmg"
    submit "$dmg"
    xcrun stapler staple "$dmg"
    xcrun stapler validate "$dmg"
    codesign --verify --strict "$dmg"
    spctl --assess --type open --context context:primary-signature --verbose=2 "$dmg"
fi

hdiutil verify -quiet "$dmg"
hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$mount" "$dmg"
attached=true
[[ "$(readlink "$mount/Applications")" == /Applications ]] || die "Missing Applications link."
if [[ "$mode" == local-dmg ]]; then
    check_app "$mount/$name.app"
else
    check_distribution "$mount/$name.app"
fi
hdiutil detach -quiet "$mount"
attached=false
mv -f "$dmg" "$build/$output"
(cd "$build" && shasum -a 256 "$output")
