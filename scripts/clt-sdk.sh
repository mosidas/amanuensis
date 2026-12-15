# Command Line Tools だけの環境で、SwiftUI の @State を型検査できる SDK を選び、SDKROOT に設定する。source して使う。
# SDK 27 の @State はマクロで、そのプラグイン(SwiftUIMacros)が Command Line Tools に無く、既定の SDK ではビルドに失敗するため。
# Xcode がある環境と、SDKROOT を設定済みの環境では何もしない。

# 第 1 引数で SDK のパスを受け取る。省略時は既定の SDK を使う。
swiftui_state_compiles() {
  swiftc -typecheck ${1:+-sdk "$1"} - >/dev/null 2>&1 <<'SWIFT'
import SwiftUI
struct Probe: View {
  @State private var value = 0
  var body: some View { EmptyView() }
}
SWIFT
}

if [ ! -d "$(xcode-select -p)/Platforms" ] && [ -z "${SDKROOT-}" ] && ! swiftui_state_compiles; then
  for sdk in $(printf '%s\n' "$(xcode-select -p)"/SDKs/MacOSX*.*.sdk | sort -rV); do
    if swiftui_state_compiles "$sdk"; then
      export SDKROOT="$sdk"
      break
    fi
  done
  if [ -z "${SDKROOT-}" ]; then
    echo "SwiftUI をビルドできる SDK が Command Line Tools に無い。Xcode をインストールし、xcode-select で選ぶ。" >&2
    exit 1
  fi
  echo "SDKROOT=$SDKROOT"
fi
