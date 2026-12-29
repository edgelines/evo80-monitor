#!/bin/sh
# 앱을 만들어 /Applications 에 넣는다. 다른 폴더에 넣으려면 첫 인자로 준다.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
app="${1:-/Applications}/EVO80 Monitor.app"
id=com.edgelines.evo80-monitor
swift build -c release --package-path "$here"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
stage="$tmp/app"
mkdir -p "$stage/Contents/MacOS" "$stage/Contents/Resources" "$(dirname "$app")"
swift "$here/icon.swift" "$tmp/AppIcon.iconset"
iconutil -c icns -o "$stage/Contents/Resources/AppIcon.icns" "$tmp/AppIcon.iconset"
cp "$here/.build/release/EVO80Monitor" "$stage/Contents/MacOS/EVO80Monitor"
plist="$stage/Contents/Info.plist"
plutil -create xml1 "$plist"
for pair in CFBundleIdentifier=$id CFBundleName="EVO80 Monitor" CFBundleExecutable=EVO80Monitor CFBundleIconFile=AppIcon \
  CFBundlePackageType=APPL CFBundleShortVersionString=1.0.0 CFBundleVersion=1 LSMinimumSystemVersion=15.0 \
  CFBundleDevelopmentRegion=ko; do
  plutil -insert "${pair%%=*}" -string "${pair#*=}" "$plist"
done
# 두 개가 함께 뜨면 같은 입력을 두 번 막고 기록을 서로 덮어쓴다.
plutil -insert LSMultipleInstancesProhibited -bool true "$plist"
codesign --force --sign - "$stage"
running="$app/Contents/MacOS/EVO80Monitor"
again=
if pkill -xf "$running"; then
  again=1
  for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -xf "$running" >/dev/null || break; sleep 0.5; done
  if pgrep -xf "$running" >/dev/null; then echo "앱이 끝나지 않아 바꾸지 않았다" >&2; exit 1; fi
fi
# 인증서 없이 서명하면 다시 만들 때마다 다른 앱으로 여겨, 켜 둔 권한이 켜진 채로 듣지 않는다. 지우고 새로 묻게 한다.
if [ -d "$app" ] && [ $# -eq 0 ]; then
  tccutil reset Accessibility $id >/dev/null
  echo "「손쉬운 사용」 권한을 다시 켜야 한다"
fi
rm -rf "$app"
mv "$stage" "$app"
[ -z "$again" ] || open "$app"
echo "$app"
