#!/usr/bin/env bash
# Build a real iPhoneOS app for re-signing by SideStore.
set -euo pipefail
cd "$(dirname "$0")/.."
variant=${1:-public}
[[ "$variant" == public || "$variant" == local ]] || { echo '用法 package.sh [public|local]' >&2; exit 2; }
mkdir -p build
out="$PWD/build"
project="$PWD/ExpressHub.xcodeproj"
test -d "$project"
xcodebuild -quiet -project "$project" -scheme ExpressHub -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath "$out/ReleaseData" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
app="$out/ReleaseData/Build/Products/Release-iphoneos/ExpressHub.app"
staging=$(mktemp -d "$out/.payload.XXXXXX")
trap 'python3 -c "import shutil,sys;shutil.rmtree(sys.argv[1])" "$staging"' EXIT
plist="$app/Info.plist"
plutil -lint "$plist"
[[ $(plutil -extract CFBundleIdentifier raw "$plist") == com.expresshub.app ]]
[[ $(plutil -extract DTPlatformName raw "$plist") == iphoneos ]]
version=$(plutil -extract CFBundleShortVersionString raw "$plist")
xcrun lipo "$app/ExpressHub" -verify_arch arm64
xcrun vtool -show-build "$app/ExpressHub" | tee "$staging/platform"
grep -qE 'platform +IOS$' "$staging/platform"
test ! -f "$app/embedded.mobileprovision"
test ! -d "$app/PlugIns/ExpressHubTests.xctest"
mkdir "$staging/Payload"
ditto "$app" "$staging/Payload/ExpressHub.app"
payload="$staging/Payload/ExpressHub.app"
# Standalone xcodebuild leaves N_OSO debug paths in the executable. Strip
# just the payload copy, keeping the local build and its dSYM for diagnostics.
xcrun strip -S -x "$payload/ExpressHub"
xcrun lipo "$payload/ExpressHub" -verify_arch arm64
xcrun vtool -show-build "$payload/ExpressHub" > "$staging/final-platform"
grep -qE 'platform +IOS$' "$staging/final-platform"
python3 - "$payload/ExpressHub" "$PWD" <<'PY'
import sys
from pathlib import Path
binary=Path(sys.argv[1]).read_bytes()
if any(v in binary for v in (b'/Users/', b'/private/tmp/', sys.argv[2].encode())):
    sys.exit("拒绝打包包含本地构建路径的程序")
PY
suffix=""
for resource in LocalService.plist express_ca.der express_server.der; do
  [[ ! -e "$payload/$resource" ]] || { echo "禁止将本机配置加入通用构建" >&2; exit 1; }
done
if [[ "$variant" == local ]]; then
  profile="${EXPRESS_IOS_PROFILE:-$HOME/.config/expresshub/ios}"
  plutil -lint "$profile/LocalService.plist"
  python3 - "$profile" <<'PY'
from pathlib import Path
from urllib.parse import urlsplit
import plistlib,sys,subprocess
p=Path(sys.argv[1])
data=plistlib.loads((p/'LocalService.plist').read_bytes())
url=urlsplit(data['endpoint'])
if set(data) != {'endpoint'} or url.scheme != 'https' or not url.hostname or url.username is not None or url.password is not None or url.query or url.fragment or not url.path.endswith('/api/v1'):
    sys.exit("本地配置仅允许 endpoint 字段和有效的 HTTPS 接口地址")
for name in ['express_ca.der','express_server.der']:
    subprocess.run(['openssl','x509','-in',str(p/name),'-inform','DER','-noout','-checkend','0'],check=True)
PY
  cp "$profile"/{LocalService.plist,express_ca.der,express_server.der} "$payload/"
  suffix="-local"
fi
ditto -c -k --norsrc --keepParent "$staging/Payload" "$staging/build.ipa"
unzip -tq "$staging/build.ipa"
file="$out/ExpressHub-${version}${suffix}-unsigned.ipa"
mv "$staging/build.ipa" "$file"
shasum -a 256 "$file"
