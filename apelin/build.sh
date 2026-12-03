#!/bin/sh
set -eu
: "${APELIN_PACKAGE_DIR:?run this through apelin_project_build}"
: "${APELIN_PROJECT_ROOT:?}" "${APELIN_BOOTSTRAP:?}" "${APELIN_ARCHITECTURE:?}"
: "${APELIN_BUILD_ID:?}" "${TMPDIR:?}" "${SDKROOT:?}"
: "${APELIN_PREFIX?}"
case "$APELIN_BOOTSTRAP:$APELIN_ARCHITECTURE:$APELIN_PREFIX" in
    rootless:iphoneos-arm64:/var/jb)
        archs='arm64 arm64e'; define=APELIN_BOOTSTRAP_ROOTLESS
        substrate_rpath=/var/jb/Library/Frameworks
        altlist_install_name=@rpath/AltList.framework/AltList
        altlist_rpath=/var/jb/Library/Frameworks ;;
    roothide:iphoneos-arm64e:)
        archs=arm64e; define=APELIN_BOOTSTRAP_ROOTHIDE
        substrate_rpath=; altlist_install_name=@rpath/AltList.framework/AltList
        altlist_rpath=@loader_path/.jbroot/Library/Frameworks ;;
    *) echo 'Unexpected package target' >&2; exit 1 ;;
esac
# The selected package target does not change where this device's extensions live.
if [ -d /var/jb/usr/share/apelin/development/wiki.qaq.apelin.dev.tweak ]; then
    development=/var/jb/usr/share/apelin/development
else
    development=/usr/share/apelin/development
fi
case "${APELIN_CONFIGURATION:-debug}" in release) opt=-Os;; *) opt=-O0;; esac
work="$(mktemp -d "${TMPDIR%/}/avs.XXXXXX")"
trap 'rm -rf -- "${work:?}"' EXIT
stage="${work:?}/package"
tweak=3DAppVersionSpoofer
prefs=3DAppVersionSpooferPrefs
pref_src=3dappversionspooferprefs
substrate="$development/wiki.qaq.apelin.dev.tweak/support"
preferences="$development/wiki.qaq.apelin.dev.preferences/support"
layout="${stage:?}${APELIN_PREFIX}/Library"
dylib="${layout:?}/MobileSubstrate/DynamicLibraries"
bundle="${layout:?}/PreferenceBundles/$prefs.bundle"
mkdir -p "${stage:?}/DEBIAN" "${dylib:?}" "${bundle:?}" "${layout:?}/PreferenceLoader/Preferences"

# Use the public AltList runtime class symbol without redistributing its binary.
cat > "${work:?}/AltList.tbd" <<EOF
--- !tapi-tbd
tbd-version: 4
targets: [ arm64-ios, arm64e-ios ]
install-name: '$altlist_install_name'
exports:
  - targets: [ arm64-ios, arm64e-ios ]
    objc-classes: [ ATLApplicationListSubcontrollerController ]
...
EOF
compile() {
    clang -arch "$arch" -miphoneos-version-min=16.0 -fobjc-arc -fvisibility=hidden -Wall -Wextra "$opt" \
        "-D$define=1" "-DAPELIN_BUILD_ID=\"$APELIN_BUILD_ID\"" "$@"
}
for arch in $archs; do
    set --
    if [ -n "$substrate_rpath" ]; then set -- "-Wl,-rpath,$substrate_rpath"; fi
    compile -dynamiclib -I. -I"$substrate/include" -L"$substrate/lib/$APELIN_BOOTSTRAP" \
        -Wl,-install_name,@rpath/$tweak.dylib "$@" -lsubstrate \
        -framework Foundation -framework UIKit -framework CoreFoundation \
        apelin/Entry.m AVSTweak.m Shared/AVSConfig.m -o "${work:?}/tweak.$arch"
    compile -bundle -I"$preferences/include" -F"$preferences/stubs" -Wl,-rpath,"$altlist_rpath" \
        -framework Foundation -framework UIKit -framework Preferences "$work/AltList.tbd" \
        "$pref_src"/AVS*.m Shared/AVSConfig.m -o "${work:?}/prefs.$arch"
done
if [ "$APELIN_BOOTSTRAP" = rootless ]; then
    lipo -create "$work/tweak.arm64" "$work/tweak.arm64e" -output "${dylib:?}/$tweak.dylib"
    lipo -create "$work/prefs.arm64" "$work/prefs.arm64e" -output "${bundle:?}/$prefs"
else
    cp "$work/tweak.arm64e" "${dylib:?}/$tweak.dylib"
    cp "$work/prefs.arm64e" "${bundle:?}/$prefs"
fi
ldid -S "${dylib:?}/$tweak.dylib"
ldid -S "${bundle:?}/$prefs"
lipo -archs "${dylib:?}/$tweak.dylib"
lipo -archs "${bundle:?}/$prefs"
cp "$tweak.plist" "${dylib:?}/"
cp -R "$pref_src"/Resources/. "${bundle:?}/"
cp "$pref_src/layout/Library/PreferenceLoader/Preferences/$prefs.plist" "${layout:?}/PreferenceLoader/Preferences/"
app_support="${layout:?}/Application Support"
mkdir -p "${app_support:?}"
cp -R "layout/Library/Application Support/$tweak.bundle" "${app_support:?}/"
test -s "${bundle:?}/zh-Hans.lproj/AVS.strings"
test -s "${app_support:?}/$tweak.bundle/zh-Hans.lproj/AVS.strings"
sed "s/^Architecture:.*/Architecture: $APELIN_ARCHITECTURE/" control > "${stage:?}/DEBIAN/control"
dpkg-deb -b --root-owner-group "${stage:?}" "${APELIN_PACKAGE_DIR:?}/"
