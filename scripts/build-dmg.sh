#!/bin/zsh
set -euo pipefail
umask 022
cd "${0:A:h:h}"

host_arch=arm64
installer_args=()
output="$PWD/build"
case "${1:-}" in
  --notarize)
    : "${APP_SIGN_IDENTITY:?Set the Developer ID Application identity}"
    : "${INSTALLER_SIGN_IDENTITY:?Set the Developer ID Installer identity}"
    : "${NOTARY_PROFILE:?Set the notarytool keychain profile name}"
    [[ $APP_SIGN_IDENTITY == 'Developer ID Application: '* && $INSTALLER_SIGN_IDENTITY == 'Developer ID Installer: '* ]] ||
      { echo "Expected Developer ID Application and Installer certificate names." >&2; exit 1; }
    installer_args=(--sign "$INSTALLER_SIGN_IDENTITY" --timestamp)
    suffix=""
    ;;
  --github)
    [[ ${RUNNER_ENVIRONMENT:-} == github-hosted && ${GITHUB_WORKFLOW:-} == Release &&
       ${GITHUB_REPOSITORY:-} == eddysaynun/Continuum &&
       ${GITHUB_REF:-} == refs/heads/main && ${CONTINUUM_CI_RUN_ID:-} == <-> ]] ||
      { echo "Use the GitHub Release workflow after CI passes." >&2; exit 1; }
    # Only a deliberately selected hosted Intel Mac may cross-build an installer.
    if [[ ${CONTINUUM_BUILD_ARCH:-} == x86_64 && ${RUNNER_ARCH:-} == X64 ]]; then
      host_arch=x86_64
    fi
    unset APP_SIGN_IDENTITY
    output="$PWD/build/github"
    suffix=""
    ;;
  "")
    unset APP_SIGN_IDENTITY
    suffix="-local"
    ;;
  *) echo "Usage: $0 [--github | --notarize]" >&2; exit 1 ;;
esac
[[ $(uname -m) == "$host_arch" ]] || { echo "Expected a native $host_arch build host." >&2; exit 1; }

mkdir -p "$output"
work=$(mktemp -d "$PWD/build/dmg.XXXXXXXX")
mounted=false
cleanup_dmg_staging() {
  if [[ $mounted == true ]]; then
    hdiutil detach -quiet "$work/mount" || return 1
  fi
  rm -rf "$work"
}
trap cleanup_dmg_staging EXIT
root="$work/root"
app="$root/Applications/Continuum.app"
state="$root/Library/Application Support/Continuum"
helper=Library/PrivilegedHelperTools/com.edward.continuum.helper
daemon=com.edward.continuum.helper.plist
mkdir -p "$root/Applications" "$root/Library/LaunchDaemons" "$root/${helper:h}" "$state" "$work/image"

./scripts/build-app.sh --arm64 "$work"
mv "$work/Continuum.app" "$app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
name="Continuum-$version-arm64$suffix"
pkg="$work/image/$name.pkg"
dmg="$work/$name.dmg"
install -m 755 "$app/Contents/$helper" "$root/$helper"
install -m 644 "packaging/$daemon" "$root/Library/LaunchDaemons/$daemon"
install -m 600 "$work/client.requirement" "$state/client.requirement"
chmod 700 "$state"
plutil -lint "$root/Library/LaunchDaemons/$daemon"
for script in packaging/pkg-scripts/{preinstall,postinstall}; do
  test -x "$script"
  zsh -n "$script"
done

# HelperListener requires the exact /Applications path and a matching client.
components="$work/components.plist"
pkgbuild --analyze --root "$root" "$components"
plutil -replace 0.BundleIsRelocatable -bool false "$components"
plutil -replace 0.BundleIsVersionChecked -bool false "$components"
pkgbuild --root "$root" --component-plist "$components" --ownership recommended \
  --identifier com.edward.continuum.pkg --version "$version" --install-location / \
  --scripts packaging/pkg-scripts "$work/ContinuumCore.pkg"
productbuild --distribution packaging/Distribution.xml --package-path "$work" \
  "${installer_args[@]}" "$pkg"

# Check the actual payload without running the privileged installer scripts.
pkgutil --expand-full "$pkg" "$work/expanded"
payload="$work/expanded/ContinuumCore.pkg/Payload"
client="$payload/Applications/Continuum.app"
requirement=$(cat "$payload/Library/Application Support/Continuum/client.requirement")
codesign --verify --strict --deep -R="$requirement" "$client"
codesign --verify --strict "$payload/$helper"
cmp "$payload/$helper" "$client/Contents/$helper"
cmp "$payload/Library/LaunchDaemons/$daemon" "packaging/$daemon"
[[ $(xmllint --nonet --xpath 'string(/installer-gui-script/options/@hostArchitectures)' "$work/expanded/Distribution") == arm64 ]] ||
  { echo "Expected an Apple Silicon installer." >&2; exit 1; }
for binary in "$client/Contents/MacOS/Continuum" "$payload/$helper"; do
  [[ $(lipo -archs "$binary") == arm64 ]] || { echo "Expected an arm64 binary: $binary" >&2; exit 1; }
done
lipo "$client/Contents/Frameworks/Sparkle.framework/Sparkle" -verify_arch arm64

notarize() {
  xcrun notarytool submit "$1" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$1"
  xcrun stapler validate "$1"
}
if [[ ${1:-} == --notarize ]]; then
  pkgutil --check-signature "$pkg"
  notarize "$pkg"
  spctl --assess --type install --verbose "$pkg"
fi
hdiutil create -quiet -volname "Continuum $version" -srcfolder "$work/image" -fs HFS+ -format UDZO "$dmg"
if [[ ${1:-} == --notarize ]]; then
  codesign --sign "$APP_SIGN_IDENTITY" --timestamp "$dmg"
  notarize "$dmg"
  spctl --assess --type open --context context:primary-signature --verbose "$dmg"
fi
hdiutil verify -quiet "$dmg"
if [[ ${1:-} == --github ]]; then
  mkdir "$work/mount"
  hdiutil attach -quiet -readonly -nobrowse -mountpoint "$work/mount" "$dmg"
  mounted=true
  inspect="$work/mount/$name.pkg"
  cmp "$pkg" "$inspect"
  if [[ $host_arch == x86_64 ]]; then
    # Installer enforces the product's arm64 restriction even for read-only queries.
    # Require that refusal on Intel, then inspect the component directly. The
    # Sparkle smoke test validates the actual product's choice and package link.
    if installer -showChoicesXML -pkg "$inspect" -target / >"$work/refusal.log" 2>&1; then
      echo "An Intel host unexpectedly accepted the Apple Silicon package." >&2
      exit 1
    fi
    grep -Eq "^installer: Error - Continuum can('t|’t|not) be installed on this computer[.]$" "$work/refusal.log" ||
      { cat "$work/refusal.log" >&2; exit 1; }
    inspect="$work/ContinuumCore.pkg"
  fi
  installer -showChoicesXML -pkg "$inspect" -target / >"$work/choices.plist"
  plutil -extract 0.choiceIdentifier raw -expect string "$work/choices.plist" >/dev/null
  if [[ $host_arch == arm64 ]]; then
    [[ $(plutil -extract 0.childItems.0.choiceIdentifier raw "$work/choices.plist") == continuum ]]
  fi
  hdiutil detach -quiet "$work/mount"
  mounted=false
fi
mv "$pkg" "$dmg" "$output/"
cd "$output"
shasum -a 256 "$name.dmg" > "$name.dmg.sha256"
echo "Built $PWD/$name.dmg"
