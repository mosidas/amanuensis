import Testing

@testable import Amanuensis

@Test(arguments: [("0.2.0", true), ("0.0.0", false), (nil, false)])
@MainActor func onlyReleasedVersionsUpdate(version: String?, expected: Bool) {
  #expect(AppUpdate.canUpdate(version: version) == expected)
}

@Test @MainActor func scheduledCheckWaitsWhileBusy() {
  var busy = true
  let update = AppUpdate(version: nil) { busy }
  #expect(!update.allowsCheck(.updatesInBackground))
  #expect(update.allowsCheck(.updates), "メニューからの確認は録音中でもできる")
  busy = false
  #expect(update.allowsCheck(.updatesInBackground))
}

@Test @MainActor func relaunchWaitsUntilIdle() async throws {
  var busy = true
  var installed = false
  let update = AppUpdate(version: nil) { busy }
  #expect(update.postponesRelaunch(checkingEvery: .milliseconds(5)) { installed = true })
  try await Task.sleep(for: .milliseconds(50))
  #expect(!installed)
  busy = false
  for _ in 0..<200 where !installed { try await Task.sleep(for: .milliseconds(5)) }
  #expect(installed)
}

@Test @MainActor func relaunchIsImmediateWhenIdle() {
  let update = AppUpdate(version: nil) { false }
  #expect(!update.postponesRelaunch { Issue.record("Sparkle が自分で再起動する") })
}
