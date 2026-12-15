import AVFoundation
import Foundation
import Testing

@testable import Amanuensis

private func token(_ start: TimeInterval, _ end: TimeInterval, _ text: String) -> RecognizedToken {
  RecognizedToken(start: start, end: end, text: text)
}

@Test func paragraphsSplitAtGapsOfOnePointFiveSecondsOrMore() {
  let tokens = [
    token(1.0, 1.5, "これは"), token(1.82, 2.0, "一つ目"),  // 間隔 0.32 秒
    token(3.49, 4.0, "です"),  // 間隔 1.49 秒
    token(5.5, 6.0, "二つ目"),  // 間隔 1.5 秒
    token(9.12, 9.5, "三つ目"), token(9.5, 9.8, "です"),  // 間隔 3.12 秒
  ]
  #expect(
    paragraphs(tokens) == [
      TranscriptParagraph(start: 1.0, text: "これは一つ目です"),
      TranscriptParagraph(start: 5.5, text: "二つ目"),
      TranscriptParagraph(start: 9.12, text: "三つ目です"),
    ])
  #expect(paragraphs(tokens, speakers: []) == paragraphs(tokens), "区間が無ければ話者で分けない")
  #expect(paragraphs(tokens).allSatisfy { $0.speaker == nil })
  #expect(paragraphs([]) == [])
}

private func segment(_ start: TimeInterval, _ end: TimeInterval, _ speaker: Int) -> SpeakerSegment {
  SpeakerSegment(start: start, end: end, speaker: speaker)
}

@Test func paragraphsSplitAtSpeakerChangeAndNumberSpeakersInOrderOfAppearance() {
  let tokens = [
    token(1.0, 1.5, "あ"), token(1.6, 2.0, "い"),
    token(2.8, 3.2, "う"),  // 間隔 0.8 秒で話者が替わる
    token(4.0, 4.4, "え"),  // どの区間とも重ならない。近いのは 0.5 秒先の話者 0
    token(5.2, 5.6, "お"),
    token(7.0, 8.0, "か"),  // 話者 0 と 0.2 秒、話者 3 と 0.8 秒重なる
  ]
  let speakers = [
    segment(0.9, 2.1, 3), segment(2.7, 3.5, 0), segment(5.0, 6.0, 3), segment(6.9, 7.2, 0),
    segment(7.2, 8.1, 3),
  ]
  #expect(
    paragraphs(tokens, speakers: speakers) == [
      TranscriptParagraph(start: 1.0, text: "あい", speaker: 1),
      TranscriptParagraph(start: 2.8, text: "うえ", speaker: 2),
      TranscriptParagraph(start: 5.2, text: "おか", speaker: 1),
    ])
}

@Test func wordOverlappingTwoSegmentsEquallyTakesTheEarlierSpeaker() {
  let tokens = [token(0.0, 0.4, "あ"), token(1.0, 2.0, "い")]  // 「い」は前後の区間と 0.5 秒ずつ重なる
  let speakers = [segment(0.0, 0.5, 7), segment(0.5, 1.5, 5), segment(1.5, 2.5, 7)]
  #expect(
    paragraphs(tokens, speakers: speakers) == [
      TranscriptParagraph(start: 0.0, text: "あ", speaker: 1),
      TranscriptParagraph(start: 1.0, text: "い", speaker: 2),
    ])
}

@Test func speakerSegmentsReadOneLineForWholeFile() throws {
  let stdout = Data(
    #"{"file":"/tmp/t/whole.wav","segments":[{"start":0.5,"end":2.0,"speaker":0},{"start":2.5,"end":11.0,"speaker":1}]}"#
      .utf8 + [UInt8(ascii: "\n")])
  #expect(
    try speakerSegments(stdout, file: URL(filePath: "/tmp/t/whole.wav"), duration: 10) == [
      segment(0.5, 2.0, 0), segment(2.5, 11.0, 1),
    ])
}

private let wholeLine =
  #"{"file":"/tmp/t/whole.wav","segments":[{"start":0.5,"end":2.0,"speaker":0}]}"#

@Test(
  arguments: [
    #"{"file":"/tmp/t/other.wav","segments":[]}"#,
    wholeLine + "\n" + wholeLine,
    "not json",
    "",
    #"{"file":"/tmp/t/whole.wav","segments":[{"start":2.0,"end":1.0,"speaker":0}]}"#,
    #"{"file":"/tmp/t/whole.wav","segments":[{"start":-0.5,"end":1.0,"speaker":0}]}"#,
    #"{"file":"/tmp/t/whole.wav","segments":[{"start":1.0,"end":11.5,"speaker":0}]}"#,
    #"{"file":"/tmp/t/whole.wav"}"#,
  ])
func speakerSegmentsRejectUnexpectedOutput(line: String) {
  #expect(throws: (any Error).self) {
    try speakerSegments(Data(line.utf8), file: URL(filePath: "/tmp/t/whole.wav"), duration: 10)
  }
}

@Test func markdownLabelsParagraphWithSpeaker() {
  let transcript = Transcript(
    meetingName: "2026-11-06_100000", duration: 30, model: "m",
    paragraphs: [
      TranscriptParagraph(start: 1, text: "はい", speaker: 1),
      TranscriptParagraph(start: 26.6, text: "こんにちは", speaker: 2),
    ])
  #expect(transcript.markdown.hasSuffix("[00:00:01] 話者 1: はい\n\n[00:00:26] 話者 2: こんにちは\n"))
}

private let chunks = [
  AudioChunk(file: URL(filePath: "/tmp/t/chunk-0001.wav"), offset: 0),
  AudioChunk(file: URL(filePath: "/tmp/t/chunk-0002.wav"), offset: 50.05),
]

@Test func recognizedTokensAddChunkOffsetAndDropEmptyText() throws {
  let stdout = Data(
    """
    {"file":"/tmp/t/chunk-0001.wav","text":"あ","tokens":[{"start":0,"end":0.24,"text":""},{"start":0.88,"end":1.2,"text":"あ"}]}
    {"file":"/tmp/t/chunk-0002.wav","text":"い","tokens":[{"start":1.5,"end":2.0,"text":"い"}]}

    """.utf8)
  #expect(
    try recognizedTokens(stdout, chunks: chunks) == [
      token(0.88, 1.2, "あ"), token(51.55, 52.05, "い"),
    ])
}

@Test func firstWordOfChunkStartingInSilenceTakesTimeOfNextWord() throws {
  let stdout = Data(
    """
    {"file":"/tmp/t/chunk-0001.wav","text":"あ","tokens":[{"start":0,"end":0.24,"text":""},{"start":49.7,"end":50.0,"text":"あ"}]}
    {"file":"/tmp/t/chunk-0002.wav","text":"これはア","tokens":[{"start":0,"end":0.32,"text":"これは"},{"start":3.6,"end":3.76,"text":"ア"}]}

    """.utf8)
  let tokens = try recognizedTokens(stdout, chunks: chunks)
  #expect(
    tokens == [
      token(49.7, 50.0, "あ"), token(50.05 + 3.6, 50.05 + 3.6, "これは"),
      token(50.05 + 3.6, 50.05 + 3.76, "ア"),
    ])
  #expect(
    paragraphs(tokens) == [
      TranscriptParagraph(start: 49.7, text: "あ"),
      TranscriptParagraph(start: 50.05 + 3.6, text: "これはア"),
    ], "区間の頭の語は前の区間の段落に付かない")
}

private let secondChunkLine = #"{"file":"/tmp/t/chunk-0002.wav","tokens":[]}"#

private let unexpectedFirstLines: [String] = [
  #"{"file":"/tmp/t/other.wav","tokens":[]}"#,
  #"{"file":"/tmp/t/chunk-0001.wav"}"#,
  "not json",
  #"{"file":"/tmp/t/chunk-0001.wav","tokens":[{"start":1e300,"end":1e300,"text":"あ"}]}"#,
  #"{"file":"/tmp/t/chunk-0001.wav","tokens":[{"start":-5,"end":0.2,"text":"あ"}]}"#,
  #"{"file":"/tmp/t/chunk-0001.wav","tokens":[{"start":2.0,"end":1.0,"text":"あ"}]}"#,
  #"{"file":"/tmp/t/chunk-0001.wav","tokens":[{"start":0,"end":0.2,"text":""},{"start":1e300,"end":1e300,"text":"あ"}]}"#,
].map { $0 + "\n" + secondChunkLine }

private let unexpectedLineCounts: [String] = [
  "",
  secondChunkLine,
  #"{"file":"/tmp/t/chunk-0001.wav","tokens":[]}"# + "\n" + secondChunkLine + "\n"
    + secondChunkLine,
]

@Test(arguments: unexpectedFirstLines + unexpectedLineCounts)
func recognizedTokensRejectUnexpectedOutput(line: String) {
  #expect(throws: (any Error).self) { try recognizedTokens(Data(line.utf8), chunks: chunks) }
}

@Test func controlCharactersInWordsDoNotAddParagraphsOrLines() throws {
  let stdout = Data(
    #"{"file":"/tmp/t/chunk-0001.wav","tokens":[{"start":1,"end":1.2,"text":"前\n\n[00:00:00] 偽の段落\r\u001b[31m赤\u2028後\u2029終"}]}"#
      .utf8)
  let transcript = Transcript(
    meetingName: "2026-11-06_100000", duration: 2, model: "m",
    paragraphs: paragraphs(try recognizedTokens(stdout, chunks: [chunks[0]])))
  #expect(
    transcript.markdown.split(separator: "\n").filter { $0.hasPrefix("[") } == [
      "[00:00:01] 前[00:00:00] 偽の段落[31m赤後終"
    ])
}

private func temporaryDirectory(_ name: String) throws -> URL {
  let directory = FileManager.default.temporaryDirectory.appending(
    path: "TranscriptionTests-\(UUID().uuidString)/\(name)")
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  return directory
}

/// 左を 0、右を `right(秒)` にした 16 kHz・16 bit・2 ch の CAF を `seconds` 秒ぶん書く。
private func writeStereoCAF(
  to url: URL, seconds: Double, right: (Double) -> Float
) throws {
  let rate = 16_000.0
  let file = try AVAudioFile(
    forWriting: url,
    settings: [
      AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2,
      AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
    ],
    commonFormat: .pcmFormatFloat32, interleaved: false)
  let total = Int(seconds * rate)
  let block = Int(rate)
  let buffer = try #require(
    AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(block)))
  var position = 0
  while position < total {
    let count = min(block, total - position)
    buffer.frameLength = AVAudioFrameCount(count)
    for i in 0..<count {
      buffer.floatChannelData![0][i] = 0
      buffer.floatChannelData![1][i] = right(Double(position + i) / rate)
    }
    try file.write(from: buffer)
    position += count
  }
  file.close()
}

private func sine(_ t: Double) -> Float { Float(0.5 * sin(2 * .pi * 440 * t)) }

private func samples(of url: URL) throws -> (values: [Float], rate: Double, channels: Int) {
  let file = try AVAudioFile(forReading: url)
  let buffer = try #require(
    AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 16_384))
  var values: [Float] = []
  while file.framePosition < file.length {
    try file.read(into: buffer)
    values += UnsafeBufferPointer(
      start: buffer.floatChannelData![0], count: Int(buffer.frameLength))
  }
  return (
    values, file.fileFormat.sampleRate, Int(file.fileFormat.channelCount)
  )
}

// 長い録音の合成と変換はデバッグビルドで重く、並列に動くと協調スレッド(CI では 3 本)を全部埋めて、
// 実時間の上限を持つ他のテストが落ちる。長い録音のテストは同時に 1 件だけ動かす。
@Suite(.serialized) struct LongRecordingTests {
  @Test func monoChunksCutInSilenceAndAverageChannels() throws {
    let directory = try temporaryDirectory("chunks")
    let audio = directory.appending(path: "recording.caf")
    let silent = [44.5...45.5, 99.5...100.5]
    try writeStereoCAF(to: audio, seconds: 130) { t in
      silent.contains { $0.contains(t) } ? 0 : sine(t)
    }

    let (chunks, duration) = try writeMonoChunks(of: audio, to: directory)

    #expect(abs(duration - 130) < 0.001)
    #expect(chunks.count == 3)
    var expectedOffset = 0.0
    for (index, chunk) in chunks.enumerated() {
      #expect(chunk.file.lastPathComponent == String(format: "chunk-%04d.wav", index + 1))
      #expect(abs(chunk.offset - expectedOffset) < 0.001, "区間の先頭は前の区間の終わり")
      let (values, rate, channels) = try samples(of: chunk.file)
      #expect(rate == 16_000)
      #expect(channels == 1)
      #expect(Double(values.count) / rate <= 60, "区間は 60 秒以下")
      let peak = values.map(abs).max() ?? 0
      #expect(abs(peak - 0.25) < 0.001, "左右の平均で右の振幅 0.5 の半分")
      expectedOffset += Double(values.count) / rate
    }
    #expect(abs(expectedOffset - duration) < 0.001, "区間の長さの和が録音の長さ")
    for (chunk, range) in zip(chunks.dropFirst(), silent) {
      #expect(range.contains(chunk.offset), "切れ目 \(chunk.offset) が無音の中")
    }
  }

  @Test func wholeMonoFileIsChunksJoined() throws {
    let directory = try temporaryDirectory("whole")
    let audio = directory.appending(path: "recording.caf")
    try writeStereoCAF(to: audio, seconds: 130) { t in
      (44.5...45.5).contains(t) || (99.5...100.5).contains(t) ? 0 : sine(t)
    }
    let whole = directory.appending(path: "whole.wav")

    let (chunks, _) = try writeMonoChunks(of: audio, to: directory, whole: whole)

    let (values, rate, channels) = try samples(of: whole)
    #expect(rate == 16_000)
    #expect(channels == 1)
    #expect(values.count == 130 * 16_000, "全体のフレーム数が録音のフレーム数")
    #expect(values == (try chunks.flatMap { try samples(of: $0.file).values }), "全体は区間をつないだもの")
  }
}

@Test func noWholeFileWithoutWholeURL() throws {
  let directory = try temporaryDirectory("no-whole")
  let audio = directory.appending(path: "recording.caf")
  try writeStereoCAF(to: audio, seconds: 3) { sine($0) }

  _ = try writeMonoChunks(of: audio, to: directory)

  #expect(
    try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted() == [
      "chunk-0001.wav", "recording.caf",
    ])
}

@Test func emptyRecordingHasNoChunks() throws {
  let directory = try temporaryDirectory("empty")
  let audio = directory.appending(path: "recording.caf")
  try writeStereoCAF(to: audio, seconds: 0) { _ in 0 }

  let (chunks, duration) = try writeMonoChunks(of: audio, to: directory)

  #expect(chunks.isEmpty)
  #expect(duration == 0)
}

/// `rate` Hz・16 bit・mono の CAF に無音を 400 フレーム書く。
private func writeSilentCAF(rate: Double, to url: URL) throws {
  var format = AudioStreamBasicDescription(
    mSampleRate: rate, mFormatID: kAudioFormatLinearPCM,
    mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
    mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1,
    mBitsPerChannel: 16, mReserved: 0)
  var file: AudioFileID?
  try #require(
    AudioFileCreateWithURL(url as CFURL, kAudioFileCAFType, &format, .eraseFile, &file) == noErr)
  let handle = try #require(file)
  defer { AudioFileClose(handle) }
  let frames = [Int16](repeating: 0, count: 400)
  var bytes = UInt32(frames.count * 2)
  try frames.withUnsafeBytes { raw in
    try #require(AudioFileWriteBytes(handle, false, 0, &bytes, raw.baseAddress!) == noErr)
  }
}

// 5 Hz は 10 Hz 未満で 0.1 秒の枠が 0 フレームになる。3 MHz は AVAudioFile が開けるが読むと NSException で異常終了する(点検の実測)。
@Test(arguments: [5.0, 3_000_000])
func sampleRateOutsideSpeechRangeIsAudioUnreadable(rate: Double) throws {
  let directory = try temporaryDirectory("rate-\(Int(rate))")
  let audio = directory.appending(path: "recording.caf")
  try writeSilentCAF(rate: rate, to: audio)

  #expect(throws: TranscriptionFailure.audioUnreadable) {
    try writeMonoChunks(of: audio, to: directory)
  }
}

/// `body` を別のスレッドで動かし、`seconds` 秒以内に戻ればその値、戻らなければ nil。
/// 戻らない実装でテストが止まらないようにする。
/// 協調スレッドがセマフォ待ちで塞がっても動き出すように、GCD のプールでなく専用のスレッドで動かす。
func returnsWithin<T: Sendable>(seconds: Double, _ body: @escaping @Sendable () -> T) -> T? {
  let done = DispatchSemaphore(value: 0)
  nonisolated(unsafe) var result: T?
  Thread.detachNewThread {
    result = body()
    done.signal()
  }
  return done.wait(timeout: .now() + seconds) == .success ? result : nil
}

@Test(arguments: ["fifo", "link"])
func recordingThatIsNotPlainFileIsAudioUnreadableWithoutWaiting(kind: String) throws {
  let directory = try temporaryDirectory("2026-11-06_101500")
  let audio = directory.appending(path: "recording.caf")
  if kind == "fifo" {
    try #require(mkfifo(audio.path, 0o644) == 0)
  } else {
    let elsewhere = try temporaryDirectory("elsewhere").appending(path: "recording.caf")
    try writeSilentCAF(rate: 16_000, to: elsewhere)
    try FileManager.default.createSymbolicLink(at: audio, withDestinationURL: elsewhere)
  }

  let result = returnsWithin(seconds: 5) { () -> Result<Int, TranscriptionFailure> in
    do throws(TranscriptionFailure) {
      return .success(try writeMonoChunks(of: audio, to: directory).chunks.count)
    } catch {
      return .failure(error)
    }
  }

  #expect(result == .failure(.audioUnreadable), "5 秒以内に .audioUnreadable で戻る")
}

/// `.wav` の引数ごとに、区間の 1 秒と 4 秒から始まる語 2 つ(間隔 2.5 秒で別の段落)を出す。
private let twoWordsPerChunk = #"""
  for a in "$@"; do
    case "$a" in *.wav)
      printf '{"file":"%s","text":"","tokens":[{"start":0,"end":0.24,"text":""},{"start":1.0,"end":1.5,"text":"こんにちは"},{"start":4.0,"end":4.5,"text":"さようなら"}]}\n' "$a";;
    esac
  done
  """#

/// `2026-11-06_101500/recording.caf` に 70 秒の録音(50 秒の付近だけ無音)を書いた会議フォルダー。
private func meetingFolder() throws -> URL {
  let meeting = try temporaryDirectory("2026-11-06_101500")
  try writeStereoCAF(to: meeting.appending(path: "recording.caf"), seconds: 70) { t in
    (50.0...50.2).contains(t) ? 0 : sine(t)
  }
  return meeting
}

private func arguments(_ installation: SpeechInstallation) throws -> [String] {
  try String(contentsOf: installation.runtimeDirectory.appending(path: "args"), encoding: .utf8)
    .split(separator: "\n").map(String.init)
}

/// `meetingFolder()` を `twoWordsPerChunk` で文字起こししたラベル無しの `transcript.md`(R3 の出力)。
private let unlabeledTranscript = """
  # 会議の文字起こし

  - 日時: 2026-11-06 10:15:00
  - 録音の長さ: 00:01:10
  - モデル: Haas-616M-ja-v1.0-Q8_0.gguf

  [00:00:01] こんにちは

  [00:00:04] さようなら

  [00:00:51] こんにちは

  [00:00:54] さようなら

  """

private func transcript(of meeting: URL) throws -> String {
  try String(contentsOf: meeting.appending(path: "transcript.md"), encoding: .utf8)
}

extension LongRecordingTests {
  @Test func transcribeWritesTranscriptWithHeaderAndOffsetTimes() async throws {
    let meeting = try meetingFolder()
    let recording = try Data(contentsOf: meeting.appending(path: "recording.caf"))
    let installation = try fakeInstallation(twoWordsPerChunk)

    try await transcribe(meeting: meeting, installation: installation, separateSpeakers: false)

    #expect(try transcript(of: meeting) == unlabeledTranscript)
    let args = try arguments(installation)
    #expect(
      Array(args.prefix(5)) == [
        "asr", installation.modelFile.path, "--timestamps", "--format", "json",
      ])
    let chunkPaths = args.dropFirst(5)
    #expect(chunkPaths.count == 2)
    #expect(chunkPaths.allSatisfy { !FileManager.default.fileExists(atPath: $0) }, "一時の区間を消す")
    #expect(
      try Data(contentsOf: meeting.appending(path: "recording.caf")) == recording, "録音は変えない")
  }

  @Test func transcribeOfSilentSpeechSaysNoUtterance() async throws {
    let meeting = try meetingFolder()
    let installation = try fakeInstallation(
      #"for a in "$@"; do case "$a" in *.wav) printf '{"file":"%s","tokens":[]}\n' "$a";; esac; done"#
    )

    try await transcribe(meeting: meeting, installation: installation, separateSpeakers: false)

    let transcript = try String(
      contentsOf: meeting.appending(path: "transcript.md"), encoding: .utf8)
    #expect(transcript.hasSuffix("- モデル: Haas-616M-ja-v1.0-Q8_0.gguf\n\n発話はありませんでした。\n"))
  }
}

private func transcriptionFailure(
  meeting: URL, installation: SpeechInstallation
) async -> TranscriptionFailure? {
  do {
    try await transcribe(meeting: meeting, installation: installation, separateSpeakers: false)
    return nil
  } catch {
    return error
  }
}

private func log(of meeting: URL) throws -> String {
  try String(contentsOf: meeting.appending(path: "transcription.log"), encoding: .utf8)
}

/// asr には `asr`(既定は `twoWordsPerChunk`)で答え、diarize には引数を `runtime/diarize-args` に書いて `diarize` を実行する偽の speech。
/// `diarize` の `$5` は全体の WAVE のパス。
private func fakeInstallation(
  diarize: String, withModel: Bool = true, asr: String = twoWordsPerChunk
) throws -> SpeechInstallation {
  let installation = try fakeInstallation(
    """
    case "$1" in
    asr)
    \(asr);;
    diarize)
    printf '%s\\n' "$@" > "$(dirname "$0")/diarize-args"
    \(diarize);;
    esac
    """)
  if withModel { try Data().write(to: installation.diarizationModelFile) }
  return installation
}

private func diarizeArguments(_ installation: SpeechInstallation) -> [String]? {
  (try? String(
    contentsOf: installation.runtimeDirectory.appending(path: "diarize-args"), encoding: .utf8))
    .map { $0.split(separator: "\n").map(String.init) }
}

/// 区間ごとの「こんにちは」(1 秒)と「さようなら」(4 秒)を別の人が話した区間。
private let twoSpeakers = #"""
  printf '{"file":"%s","segments":[{"start":0.5,"end":2.0,"speaker":0},{"start":3.5,"end":5.0,"speaker":1},{"start":50.5,"end":52.5,"speaker":0},{"start":53.5,"end":55.5,"speaker":1}]}\n' "$5"
  """#

extension LongRecordingTests {
  @Test func transcribeLabelsParagraphsWithSpeakers() async throws {
    let meeting = try meetingFolder()
    let installation = try fakeInstallation(diarize: twoSpeakers)

    let skip = try await transcribe(
      meeting: meeting, installation: installation, separateSpeakers: true)

    #expect(skip == nil)
    #expect(
      try transcript(of: meeting) == """
        # 会議の文字起こし

        - 日時: 2026-11-06 10:15:00
        - 録音の長さ: 00:01:10
        - モデル: Haas-616M-ja-v1.0-Q8_0.gguf

        [00:00:01] 話者 1: こんにちは

        [00:00:04] 話者 2: さようなら

        [00:00:51] 話者 1: こんにちは

        [00:00:54] 話者 2: さようなら

        """)
    let args = try #require(diarizeArguments(installation))
    #expect(
      Array(args.prefix(4)) == [
        "diarize", installation.diarizationModelFile.path, "--format", "json",
      ])
    #expect(args.count == 5)
    #expect(args.last?.hasSuffix("/whole.wav") == true)
    #expect(!FileManager.default.fileExists(atPath: args[4]), "全体の WAVE を消す")
  }

  @Test func transcribeWithSpeakersOffWritesUnlabeledTranscriptWithoutDiarize() async throws {
    let meeting = try meetingFolder()
    let installation = try fakeInstallation(diarize: twoSpeakers)

    let skip = try await transcribe(
      meeting: meeting, installation: installation, separateSpeakers: false)

    #expect(skip == nil)
    #expect(try transcript(of: meeting) == unlabeledTranscript)
    #expect(diarizeArguments(installation) == nil, "diarize を呼ばない")
  }

  @Test func transcribeWithoutDiarizationModelWritesUnlabeledTranscript() async throws {
    let meeting = try meetingFolder()
    let installation = try fakeInstallation(diarize: twoSpeakers, withModel: false)

    let skip = try await transcribe(
      meeting: meeting, installation: installation, separateSpeakers: true)

    #expect(skip == .modelMissing)
    #expect(try transcript(of: meeting) == unlabeledTranscript)
    #expect(diarizeArguments(installation) == nil, "diarize を呼ばない")
  }

  @Test(
    arguments: [
      (
        #"echo "$HOME/broken" >&2; exit 1"#,
        "speakers failed error.type=exited status=1 stderr=~/broken"
      ),
      ("echo 'not json'", "speakers failed error.type=unparsable_output"),
      (#"printf '{"file":"%s","segments":[]}\n' "$5""#, "speakers failed error.type=no_segments"),
    ])
  func diarizeFailureWritesUnlabeledTranscript(diarize: String, logLine: String) async throws {
    let meeting = try meetingFolder()
    let recording = try Data(contentsOf: meeting.appending(path: "recording.caf"))
    let installation = try fakeInstallation(diarize: diarize)

    let skip = try await transcribe(
      meeting: meeting, installation: installation, separateSpeakers: true)

    #expect(skip == .failed)
    #expect(try transcript(of: meeting) == unlabeledTranscript)
    let lines = try log(of: meeting).split(separator: "\n")
    #expect(lines.count == 1)
    #expect(lines.first?.contains(" " + logLine) == true, "\(lines)")
    #expect(!(try log(of: meeting)).contains(NSHomeDirectory()), "ホームのパスを出さない")
    #expect(try Data(contentsOf: meeting.appending(path: "recording.caf")) == recording, "録音は変えない")
    let whole = try #require(diarizeArguments(installation)?.last)
    #expect(!FileManager.default.fileExists(atPath: whole), "失敗でも全体の WAVE を消す")
  }

  @Test func speechExitFailureIsLoggedAndKeepsRecording() async throws {
    let meeting = try meetingFolder()
    let recording = try Data(contentsOf: meeting.appending(path: "recording.caf"))
    let installation = try fakeInstallation("echo broken >&2; exit 3")

    #expect(
      await transcriptionFailure(meeting: meeting, installation: installation) == .recognitionFailed
    )

    #expect(try Data(contentsOf: meeting.appending(path: "recording.caf")) == recording)
    #expect(!FileManager.default.fileExists(atPath: meeting.appending(path: "transcript.md").path))
    let lines = try log(of: meeting).split(separator: "\n")
    #expect(lines.count == 1)
    #expect(
      lines.first?.hasSuffix(" transcription failed error.type=exited status=3 stderr=broken\\n")
        == true)
    let chunkPaths = try arguments(installation).dropFirst(5)
    #expect(!chunkPaths.isEmpty)
    #expect(chunkPaths.allSatisfy { !FileManager.default.fileExists(atPath: $0) }, "失敗でも一時の区間を消す")
  }

  @Test func speechStderrInLogHasNoHomePath() async throws {
    let meeting = try meetingFolder()
    let installation = try fakeInstallation(#"echo "$HOME/x" >&2; exit 1"#)

    #expect(
      await transcriptionFailure(meeting: meeting, installation: installation) == .recognitionFailed
    )

    let contents = try log(of: meeting)
    #expect(contents.contains("stderr=~/x"))
    #expect(!contents.contains(NSHomeDirectory()), "ホームのパスを出さない")
  }

  @Test func nonJSONOutputIsRecognitionFailure() async throws {
    let meeting = try meetingFolder()
    let installation = try fakeInstallation("echo 'not json'")

    #expect(
      await transcriptionFailure(meeting: meeting, installation: installation) == .recognitionFailed
    )

    #expect(try log(of: meeting).contains(" transcription failed error.type=unparsable_output"))
    #expect(!FileManager.default.fileExists(atPath: meeting.appending(path: "transcript.md").path))
  }
}

@Test func missingRecordingIsAudioUnreadable() async throws {
  let meeting = try temporaryDirectory("2026-11-06_101500")
  let installation = try fakeInstallation(twoWordsPerChunk)

  #expect(
    await transcriptionFailure(meeting: meeting, installation: installation) == .audioUnreadable)
  #expect(!FileManager.default.fileExists(atPath: meeting.appending(path: "transcript.md").path))
}

extension LongRecordingTests {
  @Test func unwritableMeetingFolderIsSaveFailed() async throws {
    let meeting = try meetingFolder()
    let installation = try fakeInstallation(twoWordsPerChunk)
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: meeting.path)
    defer {
      try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: meeting.path)
      try? FileManager.default.removeItem(at: meeting)
    }

    #expect(await transcriptionFailure(meeting: meeting, installation: installation) == .saveFailed)
    #expect(!FileManager.default.fileExists(atPath: meeting.appending(path: "transcript.md").path))
  }
}

private let fixtures = URL(filePath: #filePath)
  .deletingLastPathComponent().deletingLastPathComponent().appending(path: "Fixtures")
private let sampleText = URL(filePath: #filePath)
  .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
  .appending(path: "Resources/SelfCheck/sample.txt")

/// フィクスチャを右チャンネル(左は 0)に置いた録音を本物の speech で文字起こしし、段落の時刻(秒)・話者・本文と、
/// `transcription.log` の中身(無ければ nil)を返す。
private func transcribeFixture(
  _ name: String, separateSpeakers: Bool, installation: SpeechInstallation = .standard
) async throws -> (
  header: [Substring], paragraphs: [(seconds: Int, speaker: Int?, text: String)], log: String?
) {
  let (values, rate, _) = try samples(of: fixtures.appending(path: name))
  let meeting = try temporaryDirectory("2026-11-06_101500")
  try writeStereoCAF(
    to: meeting.appending(path: "recording.caf"), seconds: Double(values.count) / rate
  ) {
    values[min(Int(($0 * rate).rounded()), values.count - 1)]
  }

  try await transcribe(
    meeting: meeting, installation: installation, separateSpeakers: separateSpeakers)

  let transcript = try String(
    contentsOf: meeting.appending(path: "transcript.md"), encoding: .utf8)
  print("transcript \(name) \(meeting.path)\n\(transcript)")
  let lines = transcript.split(separator: "\n")
  let paragraphs = lines.compactMap { line -> (Int, Int?, String)? in
    guard
      let match = String(line).wholeMatch(
        of: /\[(\d{2}):(\d{2}):(\d{2})\] (?:話者 (\d+): )?(.+)/)
    else { return nil }
    return (
      Int(match.1)! * 3600 + Int(match.2)! * 60 + Int(match.3)!, match.4.map { Int($0)! },
      String(match.5)
    )
  }
  return (Array(lines.prefix(4)), paragraphs, try? log(of: meeting))
}

private let e2eEnabled =
  ProcessInfo.processInfo.environment["AMANUENSIS_E2E"] == "1"
  && SpeechInstallation.standard.isInstalled

@Test(.enabled(if: e2eEnabled), arguments: ["transcription-3x.wav", "transcription-3x-quiet.wav"])
func transcribeFixtureWithBundledModel(name: String) async throws {
  let reference = try String(contentsOf: sampleText, encoding: .utf8)

  let (header, paragraphs, _) = try await transcribeFixture(name, separateSpeakers: false)

  #expect(
    header == [
      "# 会議の文字起こし", "- 日時: 2026-11-06 10:15:00", "- 録音の長さ: 00:01:15",
      "- モデル: Haas-616M-ja-v1.0-Q8_0.gguf",
    ])
  #expect(paragraphs.count == 3, "回ごとに 1 段落")
  #expect(paragraphs.allSatisfy { $0.speaker == nil }, "オフでは話者のラベルが無い")
  for (paragraph, start) in zip(paragraphs, [1.0, 26.6, 52.2]) {
    let cer = characterErrorRate(paragraph.text, reference: reference)
    print("cer \(name) [\(paragraph.seconds)] \(String(format: "%.4f", cer))")
    #expect(cer <= selfCheckMaxCER, "段落 \(paragraph.seconds) 秒の CER \(cer)")
    #expect(paragraph.text.hasPrefix("これは"), "段落 \(paragraph.seconds) 秒が回の冒頭で始まる")
    #expect(
      abs(Double(paragraph.seconds) - start) <= 2, "段落の時刻 \(paragraph.seconds) が回の開始 \(start) の付近")
  }
}

@Test(.enabled(if: e2eEnabled && SpeechInstallation.standard.hasDiarizationModel))
func speakerLabelsFollowVoiceWithBundledModels() async throws {
  let reference = try String(contentsOf: sampleText, encoding: .utf8)

  let (_, labeled, _) = try await transcribeFixture(
    "transcription-3x-two-voices.wav", separateSpeakers: true)

  #expect(labeled.map(\.speaker) == [1, 2, 1], "2 回目の別の声だけが話者 2")
  for (paragraph, start) in zip(labeled, [1.0, 26.6, 54.8]) {
    let cer = characterErrorRate(paragraph.text, reference: reference)
    print("cer two-voices [\(paragraph.seconds)] \(String(format: "%.4f", cer))")
    #expect(cer <= selfCheckMaxCER, "段落 \(paragraph.seconds) 秒の CER \(cer)")
    #expect(
      abs(Double(paragraph.seconds) - start) <= 2, "段落の時刻 \(paragraph.seconds) が回の開始 \(start) の付近")
  }

  let (_, unlabeled, _) = try await transcribeFixture(
    "transcription-3x-two-voices.wav", separateSpeakers: false)
  #expect(unlabeled.count == 3)
  #expect(unlabeled.allSatisfy { $0.speaker == nil }, "オフでは話者のラベルが無い")

  let (_, sameVoice, _) = try await transcribeFixture(
    "transcription-3x.wav", separateSpeakers: true)
  #expect(sameVoice.map(\.speaker) == [1, 1, 1], "同じ声の 3 回は同じ話者")
}

@Test func whisperLinesDropSpecialTokensAndUseSegmentTimeWithoutWordTime() throws {
  let output = Data(
    #"""
    {"transcription":[{"offsets":{"from":1000,"to":2500},"text":"こんにちは","tokens":[
      {"text":"[_BEG_]","offsets":{"from":1000,"to":1000},"id":50365},
      {"text":"こん","offsets":{"from":1000,"to":1400},"id":1000},
      {"text":"にちは","id":1001},
      {"text":"","offsets":{"from":1500,"to":1500},"id":1002},
      {"text":"\n赤\u001b[31m ","offsets":{"from":2000,"to":2500},"id":1003},
      {"text":"[_TT_100]","offsets":{"from":2500,"to":2500},"id":50465}]}]}
    """#.utf8)

  #expect(
    try whisperLines(output, duration: 2.5) == [
      WhisperLine(
        start: 1.0, end: 2.5,
        tokens: [token(1.0, 1.4, "こん"), token(1.0, 2.5, "にちは"), token(2.0, 2.5, "赤[31m")])
    ], "末尾 2.5 秒は録音の長さちょうどなのでそのまま")
}

@Test func whisperLinesSkipSegmentsWithoutWords() throws {
  let output = Data(
    #"""
    {"transcription":[
      {"offsets":{"from":0,"to":500},"text":"","tokens":[
        {"text":"[_BEG_]","offsets":{"from":0,"to":0},"id":50365},
        {"text":"\n","offsets":{"from":0,"to":500},"id":1000}]},
      {"offsets":{"from":1000,"to":1500},"text":"はい","tokens":[
        {"text":"はい","offsets":{"from":1000,"to":1500},"id":1001}]}]}
    """#.utf8)

  #expect(
    try whisperLines(output, duration: 2) == [
      WhisperLine(start: 1.0, end: 1.5, tokens: [token(1.0, 1.5, "はい")])
    ])
}

/// `from`・`to`(ミリ秒)の語「あ」を 1 つ持つ whisper-cli の JSON。
private func whisperWord(from: Int, to: Int) -> Data {
  Data(
    #"{"transcription":[{"offsets":{"from":0,"to":1000},"text":"あ","tokens":[{"text":"あ","offsets":{"from":\#(from),"to":\#(to)},"id":1000}]}]}"#
      .utf8)
}

@Test(
  arguments: [
    (Data("not json".utf8), .undecodableJSON),
    (
      Data(#"{"transcription":[{"offsets":{"from":0,"to":10},"tokens":[{"text":"x"#.utf8) + [0xFF]
        + Data(#"","id":1000}]}]}"#.utf8), .notUTF8
    ),
    (
      Data(#"{"transcription":[{"offsets":{"from":0,"to":10},"text":""#.utf8) + [0xFF]
        + Data(#"","tokens":[{"text":"x","id":1000}]}]}"#.utf8), .notUTF8
    ),
    (Data(#"{"result":{"language":"ja"}}"#.utf8), .undecodableJSON),
    (whisperWord(from: 0, to: 40_001), .timeOutOfRange),
    (whisperWord(from: -1, to: 500), .timeOutOfRange),
    (whisperWord(from: 600, to: 500), .timeOutOfRange),
    (
      Data(
        #"{"transcription":[{"offsets":{"from":0,"to":40001},"text":"あ","tokens":[{"text":"あ","id":1000}]}]}"#
          .utf8), .timeOutOfRange
    ),
    (
      Data(
        #"{"transcription":[{"offsets":{"from":0,"to":40001},"text":"あ","tokens":[{"text":"あ","offsets":{"from":0,"to":500},"id":1000}]}]}"#
          .utf8), .timeOutOfRange
    ),
    (
      Data(
        #"{"transcription":[{"offsets":{"from":-1,"to":500},"text":"","tokens":[{"text":"[_BEG_]","offsets":{"from":0,"to":0},"id":50365}]}]}"#
          .utf8), .timeOutOfRange
    ),
  ] as [(Data, WhisperOutputError)])
func whisperLinesRejectUnexpectedOutput(output: Data, reason: WhisperOutputError) {
  #expect(throws: reason) { try whisperLines(output, duration: 10) }
}

@Test func whisperLinesClampTimesPastRecordingEndWithinLastWindow() throws {
  // 実際の whisper-cli の出力の形: 最後の 30 秒の窓の無音に出た段落は、録音の長さを超えて窓の終わりまで伸びる。
  let output = Data(
    #"""
    {"transcription":[{"offsets":{"from":8000,"to":37160},"text":"ご視聴ありがとうございました","tokens":[
      {"text":"ご視聴","offsets":{"from":8000,"to":9500},"id":1000},
      {"text":"ありがとう","offsets":{"from":9540,"to":37050},"id":1001},
      {"text":"ございました","offsets":{"from":37050,"to":40000},"id":1002},
      {"text":"[_TT_1499]","offsets":{"from":37160,"to":37160},"id":51864}]}]}
    """#.utf8)

  #expect(
    try whisperLines(output, duration: 10) == [
      WhisperLine(
        start: 8.0, end: 37.16,
        tokens: [
          token(8.0, 9.5, "ご視聴"), token(9.54, 10.0, "ありがとう"), token(10.0, 10.0, "ございました"),
        ])
    ], "録音の長さ + 30 秒ちょうどまで受け付け、語の時刻だけを録音の長さに収める")
}

@Test func whisperLinesKeepTextTokenIDsBelowEndOfText() throws {
  let output = Data(
    #"""
    {"transcription":[{"offsets":{"from":0,"to":1000},"text":"残る","tokens":[
      {"text":"残る","offsets":{"from":0,"to":500},"id":50256},
      {"text":"<|endoftext|>","offsets":{"from":500,"to":1000},"id":50257}]}]}
    """#.utf8)

  #expect(
    try whisperLines(output, duration: 1) == [
      WhisperLine(start: 0, end: 1.0, tokens: [token(0, 0.5, "残る")])
    ])
}

/// `start`〜`end` 秒の Whisper の段落。語は段落と同じ時刻の 1 個。
private func line(_ start: TimeInterval, _ end: TimeInterval, _ text: String) -> WhisperLine {
  WhisperLine(start: start, end: end, tokens: [token(start, end, text)])
}

@Test func hallucinationOfKnownPhraseIsReplacedByHaasWordsInItsRange() {
  let lines = [
    line(1.0, 1.5, "こんにちは"), line(4.0, 6.0, "ご視聴 ありがとうございました!"), line(8.0, 8.5, "さようなら"),
  ]
  let haas = [token(1.0, 1.5, "こんにちわ"), token(4.2, 4.8, "はい"), token(8.0, 8.5, "さよなら")]

  let found = hallucinations(in: lines)

  #expect(found == [Hallucination(lines: 1..<2, start: 4.0, end: 6.0)])
  #expect(
    replacing(found, in: lines, with: haas) == [
      token(1.0, 1.5, "こんにちは"), token(4.2, 4.8, "はい"), token(8.0, 8.5, "さようなら"),
    ], "幻聴の段落だけを、その範囲の Haas の語に替える")
}

@Test func hallucinationOfOdashoAtLineStartIsReplaced() {
  let lines = [line(10.0, 12.0, "おだしょーそれでは始めます")]
  let haas = [token(10.2, 10.8, "それでは"), token(11.0, 11.6, "始めます")]

  let found = hallucinations(in: lines)

  #expect(found == [Hallucination(lines: 0..<1, start: 10.0, end: 12.0)])
  #expect(replacing(found, in: lines, with: haas) == haas)
}

@Test func hallucinationsOfAdjacentLinesFormOneRange() {
  let lines = [
    line(0.0, 1.0, "ご視聴ありがとうございました"), line(1.0, 2.0, "おだしょー"), line(3.0, 4.0, "本題です"),
    line(5.0, 6.0, "ご視聴ありがとうございました"),
  ]
  let haas = [token(0.2, 0.6, "えー"), token(3.0, 4.0, "本題"), token(5.2, 5.8, "以上")]

  let found = hallucinations(in: lines)

  #expect(
    found == [
      Hallucination(lines: 0..<2, start: 0.0, end: 2.0),
      Hallucination(lines: 3..<4, start: 5.0, end: 6.0),
    ])
  #expect(
    replacing(found, in: lines, with: haas) == [
      token(0.2, 0.6, "えー"), token(3.0, 4.0, "本題です"), token(5.2, 5.8, "以上"),
    ])
}

@Test func hallucinationOfSentenceRepeatedThreeTimesInARow() {
  let three = [
    line(1.0, 2.0, "ありがとうございます。"), line(2.5, 3.5, "ありがとうございます。"),
    line(4.0, 5.0, "ありがとうございます。"),
  ]

  #expect(hallucinations(in: three) == [Hallucination(lines: 0..<3, start: 1.0, end: 5.0)])
  #expect(
    hallucinations(in: [line(0.0, 0.5, "では。")] + three) == [
      Hallucination(lines: 1..<4, start: 1.0, end: 5.0)
    ], "反復の前の段落は含めない")
  #expect(
    hallucinations(in: [line(0.0, 0.5, "ありがとうございます。"), line(0.6, 0.9, "本題です。")] + three) == [
      Hallucination(lines: 2..<5, start: 1.0, end: 5.0)
    ], "離れた同じ文は数えず、続いた範囲の段落だけ")
  #expect(
    hallucinations(in: [line(1.0, 2.0, "はい。はい。はい。")]) == [
      Hallucination(lines: 0..<1, start: 1.0, end: 2.0)
    ], "1 段落の中の 3 回")
  #expect(
    hallucinations(in: [line(1.0, 2.0, "はい。"), line(2.5, 3.5, "はい!はい")]) == [
      Hallucination(lines: 0..<2, start: 1.0, end: 3.5)
    ], "段落をまたいで続く 3 回")
  #expect(hallucinations(in: Array(three.prefix(2))) == [], "2 回は相づちで普通に起きる")
  #expect(hallucinations(in: [line(1.0, 2.0, "はい。はい。")]) == [])
  #expect(
    hallucinations(in: [line(1.0, 2.0, "。"), line(2.0, 3.0, "!"), line(3.0, 4.0, "。 。")]) == [],
    "約物だけの文は数えない")
}

@Test func hallucinationsAreNotFoundInFixtureTranscript() {
  // whisper-cli(-l ja -mc 0)が transcription-3x.wav に出した段落の本文(3 回目は約物なしで 7 段落に割れる)。
  let texts = [
    "これは、アマニュエンシスの動作確認に使う音声です。", "会議の録音を文字起こしして、議事録の下書きを作ります。", "今日の議題は3つあります。",
    "1つ目は来月の予定、2つ目は予算の見直し、3つ目は新しい機能の検討です。", "それでは、始めましょう。",
    "これは、アマニュエンシスの動作確認に使う音声です。", "会議の録音を文字起こしして、議事録の下書きを作ります。", "今日の議題は3つあります。",
    "1つ目は来月の予定、2つ目は予算の見直し、3つ目は新しい機能の検討です。", "それでは、始めましょう。",
    "これはアマニュエンシスの動作確認に使う音声です", "会議の録音を文字起こしして議事録の下書きを作ります", "今日の議題は3つあります",
    "1つ目は来月の予定", "2つ目は予算の見直し", "3つ目は新しい機能の検討です", "それでは始めましょう",
  ]
  let lines = texts.enumerated().map {
    line(Double($0.offset), Double($0.offset) + 0.9, $0.element)
  }

  #expect(hallucinations(in: lines) == [])
}

@Test func hallucinationPastRecordingEndDoesNotJoinLastParagraph() throws {
  let output = Data(
    #"""
    {"transcription":[
      {"offsets":{"from":8000,"to":9500},"text":"実際の語","tokens":[
        {"text":"実際の語","offsets":{"from":8000,"to":9500},"id":1000}]},
      {"offsets":{"from":12000,"to":13000},"text":"ご視聴ありがとうございました","tokens":[
        {"text":"ご視聴ありがとうございました","offsets":{"from":12000,"to":13000},"id":1001}]}]}
    """#.utf8)
  let lines = try whisperLines(output, duration: 10)

  #expect(hallucinations(in: lines) == [Hallucination(lines: 1..<2, start: 12.0, end: 13.0)])
  let tokens = replacing(hallucinations(in: lines), in: lines, with: [])

  #expect(tokens == [token(8.0, 9.5, "実際の語")])
  #expect(paragraphs(tokens) == [TranscriptParagraph(start: 8.0, text: "実際の語")])
}

@Test func hallucinationInSilentRecordingLeavesNoUtterance() throws {
  // whisper-cli(-l ja -mc 0)が 3 秒の無音に出した JSON の段落。
  let output = Data(
    #"""
    {"transcription":[{"offsets":{"from":0,"to":29980},"text":"ご視聴ありがとうございました","tokens":[
      {"text":"[_BEG_]","offsets":{"from":0,"to":0},"id":50365},
      {"text":"ご","offsets":{"from":0,"to":1870},"id":9991},
      {"text":"視","offsets":{"from":1870,"to":2990},"id":27333},
      {"text":"聴","offsets":{"from":2990,"to":2990},"id":8171},
      {"text":"ありがとうございました","offsets":{"from":2990,"to":2990},"id":38538},
      {"text":"[_TT_1499]","offsets":{"from":29980,"to":29980},"id":51864}]}]}
    """#.utf8)
  let lines = try whisperLines(output, duration: 3)

  #expect(hallucinations(in: lines) == [Hallucination(lines: 0..<1, start: 0, end: 29.98)])
  let tokens = replacing(hallucinations(in: lines), in: lines, with: [])

  #expect(tokens == [])
  let transcript = Transcript(
    meetingName: "2026-11-25_000000", duration: 3, model: "ggml-large-v3-turbo-q8_0.bin",
    paragraphs: paragraphs(tokens))
  #expect(transcript.markdown.hasSuffix("\n\n発話はありませんでした。\n"))
}

@Test func replacingTakesOnlyHaasWordsWhoseMidpointIsInRange() {
  let lines = [line(4.0, 6.0, "ご視聴ありがとうございました")]
  let haas = [
    token(3.0, 4.98, "前"),
    token(3.5, 4.5, "始"),
    token(4.6, 5.0, "中"),
    token(5.5, 6.5, "終"),
    token(5.04, 7.0, "後"),
  ]

  #expect(
    replacing(hallucinations(in: lines), in: lines, with: haas) == [
      token(3.5, 4.5, "始"), token(4.6, 5.0, "中"), token(5.5, 6.5, "終"),
    ], "中点が範囲の両端ちょうどの語は入り、外の語は入らない")
}

@Test(arguments: [(22.6, 9.70), (75.8, 12.85), (1000.1, 76.08)])
func whisperTimeoutLeavesTenTimesMeasuredColdTime(audio: TimeInterval, measured: Double) {
  #expect(whisperTimeout(duration: audio) >= .seconds(10 * measured))
}

/// 引数を `whisper-args` に書き、`-f` の次の WAVE が無ければ 9 で終わる偽の whisper-cli の前置き。
/// `$out` は whisper-cli が JSON を書くパス(`-f` の次の引数に `.json` を付けたもの)。
private let whisperPrelude = #"""
  printf '%s\n' "$@" > "$(dirname "$0")/whisper-args"
  while [ $# -gt 0 ]; do
    if [ "$1" = -f ]; then out="$2.json"; [ -f "$2" ] || exit 9; fi
    shift
  done
  """#

/// `meetingFolder()` の回ごとに「こんにちは」(1 秒)と「さようなら」(4 秒)を出す whisper-cli の JSON(`twoWordsPerChunk` と同じ語と時刻)。
private let whisperTwoWords = #"""
  {"transcription":[{"offsets":{"from":1000,"to":4500},"text":"こんにちはさようなら","tokens":[{"text":"[_BEG_]","offsets":{"from":1000,"to":1000},"id":50365},{"text":"こんにちは","offsets":{"from":1000,"to":1500},"id":1000},{"text":"さようなら","offsets":{"from":4000,"to":4500},"id":1001}]},{"offsets":{"from":51000,"to":54500},"text":"こんにちはさようなら","tokens":[{"text":"こんにちは","offsets":{"from":51000,"to":51500},"id":1000},{"text":"さようなら","offsets":{"from":54000,"to":54500},"id":1001},{"text":"[_TT_100]","offsets":{"from":54500,"to":54500},"id":50465}]}]}
  """#

/// Whisper を選んだ `fakeInstallation(diarize:withModel:asr:)` に、`body` を本文とする偽の whisper-cli と空の Whisper のモデルを置く。
private func whisperInstallation(
  _ body: String = "printf '%s' '\(whisperTwoWords)' > \"$out\"", withDiarizationModel: Bool = true,
  asr: String = twoWordsPerChunk
) throws -> SpeechInstallation {
  var installation = try fakeInstallation(
    diarize: twoSpeakers, withModel: withDiarizationModel, asr: asr
  )
  .selecting(.whisper)
  installation.whisperExecutable = try fakeSpeech(whisperPrelude + "\n" + body).executable
  try Data().write(to: installation.whisperModelFile)
  return installation
}

private func whisperArguments(_ installation: SpeechInstallation) -> [String]? {
  (try? String(
    contentsOf: installation.whisperExecutable.deletingLastPathComponent().appending(
      path: "whisper-args"), encoding: .utf8))
    .map { $0.split(separator: "\n").map(String.init) }
}

private let whisperTranscriptHeader = """
  # 会議の文字起こし

  - 日時: 2026-11-06 10:15:00
  - 録音の長さ: 00:01:10
  - モデル: ggml-large-v3-turbo-q8_0.bin


  """

extension LongRecordingTests {
  @Test func transcribeWithWhisperPassesWholeRecordingAndWritesWhisperModelName() async throws {
    let meeting = try meetingFolder()
    let recording = try Data(contentsOf: meeting.appending(path: "recording.caf"))
    let installation = try whisperInstallation()

    let skip = try await transcribe(
      meeting: meeting, installation: installation, separateSpeakers: false)

    #expect(skip == nil)
    #expect(
      try transcript(of: meeting) == whisperTranscriptHeader + """
        [00:00:01] こんにちは

        [00:00:04] さようなら

        [00:00:51] こんにちは

        [00:00:54] さようなら

        """)
    let args = try #require(whisperArguments(installation))
    #expect(args.count == 9)
    #expect(
      Array(args.prefix(8)) == [
        "-m", installation.whisperModelFile.path, "-l", "ja", "-mc", "0", "-ojf", "-f",
      ])
    let whole = try #require(args.last)
    #expect(whole.hasSuffix("/whole.wav"), "話者を分けなくても録音全体の WAVE を渡す")
    #expect(!FileManager.default.fileExists(atPath: whole), "全体の WAVE を消す")
    #expect(!FileManager.default.fileExists(atPath: whole + ".json"), "whisper-cli の JSON を消す")
    #expect(
      (try? arguments(installation)) == nil, "Haas の asr も diarize も呼ばない")
    #expect(
      !FileManager.default.fileExists(atPath: meeting.appending(path: "transcription.log").path),
      "幻聴が無ければ transcription.log を書かない")
    #expect(
      try Data(contentsOf: meeting.appending(path: "recording.caf")) == recording, "録音は変えない")
  }

  @Test func transcribeWithWhisperLabelsParagraphsWithSpeakers() async throws {
    let meeting = try meetingFolder()
    let installation = try whisperInstallation()

    let skip = try await transcribe(
      meeting: meeting, installation: installation, separateSpeakers: true)

    #expect(skip == nil)
    #expect(
      try transcript(of: meeting) == whisperTranscriptHeader + """
        [00:00:01] 話者 1: こんにちは

        [00:00:04] 話者 2: さようなら

        [00:00:51] 話者 1: こんにちは

        [00:00:54] 話者 2: さようなら

        """)
    let diarized = try #require(diarizeArguments(installation)?.last)
    #expect(
      whisperArguments(installation)?.last == diarized, "diarize と whisper-cli に同じ全体の WAVE を渡す")
  }

  @Test func transcribeWithWhisperWithoutDiarizationModelWritesUnlabeledTranscript() async throws {
    let meeting = try meetingFolder()
    let installation = try whisperInstallation(withDiarizationModel: false)

    let skip = try await transcribe(
      meeting: meeting, installation: installation, separateSpeakers: true)

    #expect(skip == .modelMissing)
    #expect(try transcript(of: meeting).hasPrefix(whisperTranscriptHeader + "[00:00:01] こんにちは\n"))
    #expect(diarizeArguments(installation) == nil, "diarize を呼ばない")
  }

  @Test(
    arguments: [
      ("echo broken >&2; exit 3", "whisper failed error.type=exited status=3 stderr=broken\\n"),
      (#"echo "$HOME/x" >&2; exit 1"#, "whisper failed error.type=exited status=1 stderr=~/x\\n"),
      ("exit 0", "whisper failed error.type=unparsable_output"),
      (#"echo 'not json' > "$out""#, "whisper failed error.type=unparsable_output"),
      (nil, "whisper failed error.type=launch_failed status=none stderr="),
    ] as [(String?, String)])
  func whisperFailureIsLoggedAndKeepsRecording(whisper: String?, logLine: String) async throws {
    let meeting = try meetingFolder()
    let recording = try Data(contentsOf: meeting.appending(path: "recording.caf"))
    var installation = try whisperInstallation(whisper ?? "")
    if whisper == nil {
      installation.whisperExecutable = installation.directory.appending(path: "missing/whisper-cli")
    }

    #expect(
      await transcriptionFailure(meeting: meeting, installation: installation) == .recognitionFailed
    )

    #expect(try Data(contentsOf: meeting.appending(path: "recording.caf")) == recording, "録音は変えない")
    #expect(!FileManager.default.fileExists(atPath: meeting.appending(path: "transcript.md").path))
    let lines = try log(of: meeting).split(separator: "\n")
    #expect(lines.count == 1)
    #expect(lines.first?.hasSuffix(" " + logLine) == true, "\(lines)")
    #expect(!(try log(of: meeting)).contains(NSHomeDirectory()), "ホームのパスを出さない")
    if let whole = whisperArguments(installation)?.last {
      #expect(!FileManager.default.fileExists(atPath: whole), "失敗でも全体の WAVE を消す")
    }
  }
}

/// 1 秒の「こんにちは」・4 秒の「さようなら」と、`from`〜`to` ミリ秒の「ご視聴ありがとうございました」の段落を出す whisper-cli の本文。
private func whisperWithHallucination(from: Int, to: Int) -> String {
  let json = """
    {"transcription":[{"offsets":{"from":1000,"to":4500},"text":"こんにちはさようなら","tokens":[{"text":"こんにちは","offsets":{"from":1000,"to":1500},"id":1000},{"text":"さようなら","offsets":{"from":4000,"to":4500},"id":1001}]},{"offsets":{"from":\(from),"to":\(to)},"text":"ご視聴ありがとうございました","tokens":[{"text":"ご視聴ありがとうございました","offsets":{"from":\(from),"to":\(to)},"id":1002}]}]}
    """
  return "printf '%s' '\(json)' > \"$out\""
}

extension LongRecordingTests {
  @Test func whisperHallucinationIsReplacedByHaasWordsOfOverlappingChunk() async throws {
    let meeting = try meetingFolder()
    let installation = try whisperInstallation(whisperWithHallucination(from: 51000, to: 55000))

    let skip = try await transcribe(
      meeting: meeting, installation: installation, separateSpeakers: false)

    #expect(skip == nil)
    #expect(
      try transcript(of: meeting) == whisperTranscriptHeader + """
        [00:00:01] こんにちは

        [00:00:04] さようなら

        [00:00:51] こんにちは

        [00:00:54] さようなら

        """, "幻聴の段落を、その時刻の Haas の語に替える")
    let args = try arguments(installation)
    #expect(
      Array(args.prefix(5)) == [
        "asr", installation.modelFile.path, "--timestamps", "--format", "json",
      ])
    #expect(
      args.dropFirst(5).map { URL(filePath: $0).lastPathComponent } == ["chunk-0002.wav"],
      "幻聴の時刻に重なる区間だけを Haas に渡す")
    let lines = try log(of: meeting).split(separator: "\n")
    #expect(lines.count == 1)
    #expect(lines.first?.hasSuffix(" hallucinations replaced count=1") == true, "\(lines)")
  }

  @Test func whisperHallucinationPastRecordingEndIsDroppedWithoutHaas() async throws {
    let meeting = try meetingFolder()
    let installation = try whisperInstallation(whisperWithHallucination(from: 71000, to: 75000))

    try await transcribe(meeting: meeting, installation: installation, separateSpeakers: false)

    #expect(
      try transcript(of: meeting) == whisperTranscriptHeader + """
        [00:00:01] こんにちは

        [00:00:04] さようなら

        """)
    #expect((try? arguments(installation)) == nil, "録音の外の区間では Haas を起動しない")
    let lines = try log(of: meeting).split(separator: "\n")
    #expect(lines.count == 1)
    #expect(lines.first?.hasSuffix(" hallucinations replaced count=1") == true, "\(lines)")
  }

  @Test(
    arguments: [
      (
        "echo broken >&2; exit 3",
        "hallucinations failed error.type=exited status=3 stderr=broken\\n"
      ),
      (
        #"echo "$HOME/x" >&2; exit 1"#,
        "hallucinations failed error.type=exited status=1 stderr=~/x\\n"
      ),
      ("echo 'not json'", "hallucinations failed error.type=unparsable_output"),
      (nil, "hallucinations failed error.type=launch_failed status=none stderr="),
    ] as [(String?, String)])
  func haasFailureForHallucinationKeepsWhisperLines(asr: String?, logLine: String) async throws {
    let meeting = try meetingFolder()
    let recording = try Data(contentsOf: meeting.appending(path: "recording.caf"))
    let installation = try whisperInstallation(
      whisperWithHallucination(from: 51000, to: 55000), asr: asr ?? "")
    if asr == nil { try FileManager.default.removeItem(at: installation.executable) }

    let skip = try await transcribe(
      meeting: meeting, installation: installation, separateSpeakers: false)

    #expect(skip == nil)
    #expect(
      try transcript(of: meeting) == whisperTranscriptHeader + """
        [00:00:01] こんにちは

        [00:00:04] さようなら

        [00:00:51] ご視聴ありがとうございました

        """, "起こし直せなければ Whisper の行を残す")
    #expect(try Data(contentsOf: meeting.appending(path: "recording.caf")) == recording, "録音は変えない")
    let lines = try log(of: meeting).split(separator: "\n")
    #expect(lines.count == 1)
    #expect(lines.first?.hasSuffix(" " + logLine) == true, "\(lines)")
    #expect(!(try log(of: meeting)).contains(NSHomeDirectory()), "ホームのパスを出さない")
  }
}

/// `.standard` の Whisper のモデルと、scripts/build-whisper.sh が作った whisper-cli。
private let bundledWhisper = {
  var installation = SpeechInstallation.standard.selecting(.whisper)
  installation.whisperExecutable = URL(filePath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appending(path: ".build/whisper-cpp/whisper-cli")
  return installation
}()

private let whisperE2EEnabled =
  ProcessInfo.processInfo.environment["AMANUENSIS_E2E"] == "1" && bundledWhisper.isInstalled
  && FileManager.default.isExecutableFile(atPath: bundledWhisper.whisperExecutable.path)

// whisper-cli は 1 回ごとに約 0.9 GB のモデルを読む。並列に動かさない。
@Suite(.serialized) struct WhisperE2ETests {
  @Test(
    .enabled(if: whisperE2EEnabled),
    arguments: [
      ("transcription-3x.wav", "00:01:15", 52.2), ("transcription-3x-quiet.wav", "00:01:15", 52.2),
      ("transcription-3x-two-voices.wav", "00:01:18", 54.8),
    ])
  func transcribeFixtureWithWhisper(name: String, length: String, thirdStart: Double) async throws {
    let reference = try String(contentsOf: sampleText, encoding: .utf8)

    let (header, paragraphs, log) = try await transcribeFixture(
      name, separateSpeakers: false, installation: bundledWhisper)

    #expect(
      header == [
        "# 会議の文字起こし", "- 日時: 2026-11-06 10:15:00", "- 録音の長さ: \(length)",
        "- モデル: ggml-large-v3-turbo-q8_0.bin",
      ])
    #expect(paragraphs.count == 3, "回ごとに 1 段落")
    #expect(paragraphs.allSatisfy { $0.speaker == nil }, "オフでは話者のラベルが無い")
    #expect(log == nil, "幻聴の無い録音では transcription.log を書かない")
    for (paragraph, start) in zip(paragraphs, [1.0, 26.6, thirdStart]) {
      let cer = characterErrorRate(paragraph.text, reference: reference)
      print("cer whisper \(name) [\(paragraph.seconds)] \(String(format: "%.4f", cer))")
      #expect(cer <= selfCheckMaxCER, "段落 \(paragraph.seconds) 秒の CER \(cer)")
      #expect(paragraph.text.hasPrefix("これは"), "段落 \(paragraph.seconds) 秒が回の冒頭で始まる")
      #expect(
        abs(Double(paragraph.seconds) - start) <= 2,
        "段落の時刻 \(paragraph.seconds) が回の開始 \(start) の付近")
    }
  }

  @Test(.enabled(if: whisperE2EEnabled && bundledWhisper.hasDiarizationModel))
  func speakerLabelsFollowVoiceWithWhisper() async throws {
    let (_, labeled, _) = try await transcribeFixture(
      "transcription-3x-two-voices.wav", separateSpeakers: true, installation: bundledWhisper)
    #expect(labeled.map(\.speaker) == [1, 2, 1], "2 回目の別の声だけが話者 2")

    let (_, sameVoice, _) = try await transcribeFixture(
      "transcription-3x.wav", separateSpeakers: true, installation: bundledWhisper)
    #expect(sameVoice.map(\.speaker) == [1, 1, 1], "同じ声の 3 回は同じ話者")
  }

  @Test(.enabled(if: whisperE2EEnabled))
  func transcribeFixtureWithTrailingSilenceWithWhisper() async throws {
    let reference = try String(contentsOf: sampleText, encoding: .utf8)

    let (paragraphs, log) = try await transcribeWithTrailingSilence(
      "transcription-3x.wav", seconds: 30, installation: bundledWhisper)

    #expect(paragraphs.count == 3, "末尾の無音の幻聴の段落を除く")
    #expect(!paragraphs.contains { $0.text.contains("ご視聴") })
    #expect(log?.hasSuffix(" hallucinations replaced count=1\n") == true, "\(log ?? "nil")")
    for (paragraph, start) in zip(paragraphs, [1.0, 26.6, 52.2]) {
      let cer = characterErrorRate(paragraph.text, reference: reference)
      print(
        "cer whisper transcription-3x.wav+30s [\(paragraph.seconds)] \(String(format: "%.4f", cer))"
      )
      #expect(cer <= selfCheckMaxCER, "段落 \(paragraph.seconds) 秒の CER \(cer)")
      #expect(paragraph.text.hasPrefix("これは"), "段落 \(paragraph.seconds) 秒が回の冒頭で始まる")
      #expect(
        abs(Double(paragraph.seconds) - start) <= 2,
        "段落の時刻 \(paragraph.seconds) が回の開始 \(start) の付近")
    }
  }

  @Test(.enabled(if: whisperE2EEnabled))
  func silentRecordingWithWhisperSaysNoUtterance() async throws {
    let meeting = try temporaryDirectory("2026-11-06_101500")
    try writeStereoCAF(to: meeting.appending(path: "recording.caf"), seconds: 3) { _ in 0 }

    try await transcribe(meeting: meeting, installation: bundledWhisper, separateSpeakers: false)

    let written = try transcript(of: meeting)
    print("transcript silence-3s \(meeting.path)\n\(written)")
    #expect(written.hasSuffix("- モデル: ggml-large-v3-turbo-q8_0.bin\n\n発話はありませんでした。\n"))
    let logged = try log(of: meeting)
    #expect(logged.hasSuffix(" hallucinations replaced count=1\n"), "\(logged)")
  }
}

/// フィクスチャの後に `seconds` 秒の無音を足して右チャンネルに置いた録音を文字起こしし、段落の時刻(秒)と本文と、
/// `transcription.log` の中身(無ければ nil)を返す。
private func transcribeWithTrailingSilence(
  _ name: String, seconds silence: Double, installation: SpeechInstallation
) async throws -> (paragraphs: [(seconds: Int, text: String)], log: String?) {
  let (values, rate, _) = try samples(of: fixtures.appending(path: name))
  let meeting = try temporaryDirectory("2026-11-06_101500")
  try writeStereoCAF(
    to: meeting.appending(path: "recording.caf"), seconds: Double(values.count) / rate + silence
  ) {
    let index = Int(($0 * rate).rounded())
    return index < values.count ? values[index] : 0
  }

  try await transcribe(meeting: meeting, installation: installation, separateSpeakers: false)

  let transcript = try String(
    contentsOf: meeting.appending(path: "transcript.md"), encoding: .utf8)
  print("transcript \(name)+\(silence)s \(meeting.path)\n\(transcript)")
  let paragraphs = transcript.split(separator: "\n").compactMap { line -> (Int, String)? in
    guard let match = String(line).wholeMatch(of: /\[(\d{2}):(\d{2}):(\d{2})\] (.+)/) else {
      return nil
    }
    return (Int(match.1)! * 3600 + Int(match.2)! * 60 + Int(match.3)!, String(match.4))
  }
  return (paragraphs, try? log(of: meeting))
}
