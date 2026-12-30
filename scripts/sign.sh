#!/bin/sh
# .app を、同梱した whisper-cli と Sparkle の部品から順に署名する。
# 第 1 引数で .app のパスを受け取る。環境変数 SIGN_IDENTITY(証明書の SHA-1)と SIGN_KEYCHAIN で証明書を選ぶ。省略時はアドホック署名。
set -eu
app=$1
identity=${SIGN_IDENTITY:--}
sparkle=$app/Contents/Frameworks/Sparkle.framework

for target in "$sparkle/Versions/B/Autoupdate" "$sparkle/Versions/B/Updater.app" "$sparkle" "$app/Contents/MacOS/whisper-cli" "$app"; do
  codesign --force --sign "$identity" ${SIGN_KEYCHAIN:+--keychain "$SIGN_KEYCHAIN"} "$target"
done
