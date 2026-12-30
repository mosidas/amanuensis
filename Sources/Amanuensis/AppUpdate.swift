import Foundation
import Sparkle

@MainActor let appUpdate = AppUpdate {
  recorder.state != .idle || transcriber.current != nil
}

/// アプリの更新。録音中と文字起こし中は、自動の確認も再起動もしない。
@MainActor final class AppUpdate: NSObject, SPUUpdaterDelegate {
  private let isBusy: @MainActor () -> Bool
  private var controller: SPUStandardUpdaterController?

  /// 配布した版だけを更新の対象にする。手元でビルドした版(0.0.0)と `swift run`(nil)は、作業中のコードを
  /// 配布の版で置き換えないため対象から外す。
  static func canUpdate(version: String?) -> Bool {
    guard let version else { return false }
    return version != "0.0.0"
  }

  init(
    version: String? = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")
      as? String, isBusy: @escaping @MainActor () -> Bool
  ) {
    self.isBusy = isBusy
    super.init()
    guard Self.canUpdate(version: version) else { return }
    controller = SPUStandardUpdaterController(
      startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
  }

  var isAvailable: Bool { controller != nil }

  func check() { controller?.checkForUpdates(nil) }

  /// 自動の確認だけを止める。メニューからの確認は録音中でもできる。
  func allowsCheck(_ check: SPUUpdateCheck) -> Bool { check == .updates || !isBusy() }

  /// 録音と文字起こしが終わってから `install` を呼ぶ。すぐに再起動してよければ false を返し、`install` を呼ばない。
  func postponesRelaunch(
    checkingEvery interval: Duration = .seconds(1), install: @escaping () -> Void
  ) -> Bool {
    guard isBusy() else { return false }
    Task {
      while isBusy() { try? await Task.sleep(for: interval) }
      install()
    }
    return true
  }

  func updater(_ updater: SPUUpdater, mayPerform updateCheck: SPUUpdateCheck) throws {
    guard allowsCheck(updateCheck) else { throw CancellationError() }
  }

  func updater(
    _ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem,
    untilInvokingBlock installHandler: @escaping () -> Void
  ) -> Bool {
    postponesRelaunch(install: installHandler)
  }
}
