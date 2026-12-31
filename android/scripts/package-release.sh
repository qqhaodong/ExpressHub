#!/usr/bin/env bash
# Run after emulator-test.sh on a dedicated API 36 emulator. Never embed the API key.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
if [[ -z ${JAVA_HOME:-} && -x /usr/libexec/java_home ]]; then
  export JAVA_HOME="$(/usr/libexec/java_home -v 17)"
fi
export ANDROID_HOME="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}"
tools="$ANDROID_HOME/build-tools/36.0.0"
[[ -x "$tools/apksigner" && -x "$tools/zipalign" ]] || { echo "需要 Android SDK Build-Tools 36.0.0" >&2; exit 1; }
keys="$HOME/.config/expresshub/android"
mkdir -p "$keys"
chmod 700 "$keys"
store="$keys/express-release.keystore"
password="$keys/store-password"
if [[ ! -e "$store" && ! -e "$password" ]]; then
  # Fail closed if another build starts concurrently. Preserve existing signing material.
  (set -C; openssl rand -hex 32 > "$password")
  "${JAVA_HOME:?需要 JDK 17}/bin/keytool" -genkeypair \
    -keystore "$store" -alias express -storetype PKCS12 -storepass:file "$password" \
    -keyalg RSA -keysize 3072 -sigalg SHA256withRSA -validity 9125 \
    -dname "CN=ExpressHub,OU=Mobile,O=ExpressHub,C=CN" -noprompt
fi
[[ -s "$store" && -s "$password" ]] || { echo "签名文件不完整，请从备份恢复 $keys" >&2; exit 1; }
chmod 600 "$store" "$password"
"$JAVA_HOME/bin/keytool" -list -alias express -keystore "$store" -storepass:file "$password" >/dev/null

./gradlew --console=plain "$@" :app:testDebugUnitTest :app:lintDebug :app:assembleRelease
out="$PWD/app/build/outputs/apk/release"
version=$(python3 -c 'import json,sys,re
value=json.load(open(sys.argv[1]))["elements"][0]["versionName"]
assert re.fullmatch(r"[0-9.]+", value)
print(value)' "$out/output-metadata.json")
apk="$out/ExpressHub-${version:?缺少版本号}.apk"
staging=$(mktemp -d "$out/.sign.XXXXXX")
trap 'python3 -c "import shutil,sys;shutil.rmtree(sys.argv[1])" "$staging"' EXIT
"$tools/zipalign" -P 16 -f 4 "$out/app-release-unsigned.apk" "$staging/aligned.apk"
"$tools/apksigner" sign --ks "$store" --ks-key-alias express --ks-pass "file:$password" \
  --v4-signing-enabled false --out "$staging/signed.apk" "$staging/aligned.apk"
"$tools/apksigner" verify --verbose --print-certs "$staging/signed.apk"
"$tools/zipalign" -c -P 16 4 "$staging/signed.apk"
"$tools/aapt" dump badging "$staging/signed.apk" > "$staging/manifest.txt"
grep -F "package: name='com.expresshub.app'" "$staging/manifest.txt"
grep -F "targetSdkVersion:'36'" "$staging/manifest.txt"
if grep -q 'application-debuggable' "$staging/manifest.txt"; then echo "拒绝调试包" >&2; exit 1; fi
mv "$staging/signed.apk" "$apk"
shasum -a 256 "$apk"
