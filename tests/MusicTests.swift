import XCTest
@testable import Windify

final class LRCParserTests: XCTestCase {
    func testParsesTimestampsAndSorts() {
        let lrc = "[ar:Artist]\n[00:12.50]second\n[00:01.00]first\n[01:02.25]third\n"
        let lines = LRCParser.parse(lrc)
        XCTAssertEqual(lines.map(\.text), ["first", "second", "third"])
        XCTAssertEqual(lines.map(\.time), [1.0, 12.5, 62.25])
    }
    func testMultipleTimestampsPerLine() {
        let lines = LRCParser.parse("[00:10.00][00:30.00]chorus")
        XCTAssertEqual(lines, [LyricLine(time: 10, text: "chorus"), LyricLine(time: 30, text: "chorus")])
    }
    func testKeepsEmptyLinesAndHandlesOffset() {
        let lines = LRCParser.parse("[offset:+500]\n[00:05.00]\n[00:08.00]x")
        XCTAssertEqual(lines.first, LyricLine(time: 4.5, text: ""))
        XCTAssertEqual(lines.count, 2)
    }
    func testIndexLookup() {
        let l = [LyricLine(time: 1, text: "a"), LyricLine(time: 5, text: "b"), LyricLine(time: 9, text: "c")]
        XCTAssertNil(LRCParser.index(in: l, at: 0.5))
        XCTAssertEqual(LRCParser.index(in: l, at: 1), 0)
        XCTAssertEqual(LRCParser.index(in: l, at: 8.99), 1)
        XCTAssertEqual(LRCParser.index(in: l, at: 100), 2)
        XCTAssertNil(LRCParser.index(in: [], at: 3))
    }
}

final class NowPlayingTests: XCTestCase {
    private func line(_ payload: String, diff: Bool) -> Data {
        Data(#"{"type":"data","diff":\#(diff),"payload":\#(payload)}"#.utf8)
    }

    func testInfoFromPayload() {
        let i = NowPlayingInfo(payload: ["title": "T", "artist": "A", "playing": true, "duration": 100.0, "elapsedTime": 10.0,
                                         "bundleIdentifier": "b", "timestamp": "2026-01-01T00:00:00Z",
                                         "supportedCommands": [["id": 4, "enabled": true], ["id": 5, "enabled": false]]])!
        XCTAssertEqual(i.title, "T")
        XCTAssertEqual(i.rate, 1)
        XCTAssertEqual(i.enabledCommands, [4])
        XCTAssertTrue(i.supports(.next)); XCTAssertFalse(i.supports(.previous))
        XCTAssertNil(NowPlayingInfo(payload: ["artist": "x"]))
    }

    func testPositionInterpolatesWhilePlayingOnly() {
        var i = NowPlayingInfo(payload: ["title": "T", "playing": true, "duration": 100.0, "elapsedTime": 10.0, "bundleIdentifier": "b"])!
        i.timestamp = Date(timeIntervalSince1970: 1000)
        XCTAssertEqual(i.position(at: Date(timeIntervalSince1970: 1005)), 15, accuracy: 0.001)
        XCTAssertEqual(i.position(at: Date(timeIntervalSince1970: 5000)), 100, accuracy: 0.001)   // kẹp ở độ dài bài
        i.playing = false
        XCTAssertEqual(i.position(at: Date(timeIntervalSince1970: 1005)), 10, accuracy: 0.001)
    }

    func testStreamMergesDiffs() {
        var s = NowPlayingStream()
        let full = s.apply(line: line(#"{"title":"T","bundleIdentifier":"b","playing":true,"elapsedTime":1,"artworkData":"QUJD"}"#, diff: false))!
        XCTAssertEqual(full.info?.title, "T"); XCTAssertTrue(full.artworkChanged); XCTAssertEqual(full.artworkBase64, "QUJD")
        let d1 = s.apply(line: line(#"{"playing":false}"#, diff: true))!
        XCTAssertEqual(d1.info?.title, "T"); XCTAssertEqual(d1.info?.playing, false); XCTAssertFalse(d1.artworkChanged)
        let d2 = s.apply(line: line(#"{"artworkData":null}"#, diff: true))!
        XCTAssertTrue(d2.artworkChanged); XCTAssertNil(d2.artworkBase64)
        let empty = s.apply(line: line("{}", diff: false))!
        XCTAssertNil(empty.info)
        XCTAssertNil(s.apply(line: Data("not json".utf8)))
    }
}

final class LyricsServiceTests: XCTestCase {
    func testCleanTitleAndArtist() {
        XCTAssertEqual(LyricsService.cleanTitle("Song (feat. X)"), "Song")
        XCTAssertEqual(LyricsService.cleanTitle("Song - Remastered 2011"), "Song")
        XCTAssertEqual(LyricsService.cleanTitle("Song - 2011 Remaster"), "Song")
        XCTAssertEqual(LyricsService.cleanTitle("Plain Song"), "Plain Song")
        XCTAssertEqual(LyricsService.baseTitle("Tell Ur Mom II - Gii x Hiderway remake"), "Tell Ur Mom II")
        XCTAssertEqual(LyricsService.baseTitle("Song (Live at X)"), "Song")
        XCTAssertEqual(LyricsService.baseTitle("Plain"), "Plain")
        XCTAssertEqual(LyricsService.firstArtist("A, B & C"), "A")
        XCTAssertEqual(LyricsService.firstArtist("Solo"), "Solo")
    }

    func testBestPrefersSyncedAndCloseDuration() {
        let c: [[String: Any]] = [
            ["duration": 200.0, "plainLyrics": "plain only"],
            ["duration": 230.0, "syncedLyrics": "[00:01.00]far"],
            ["duration": 201.0, "syncedLyrics": "[00:01.00]near"],
        ]
        let r = LyricsService.best(of: c, duration: 200)
        XCTAssertEqual(r?.synced?.first?.text, "near")
        XCTAssertNil(LyricsService.best(of: [["duration": 300.0, "plainLyrics": "x"]], duration: 100))
        XCTAssertNil(LyricsService.result(from: ["instrumental": true, "plainLyrics": "x"]))
    }

    func testLookupFallsBackToSearchAndCaches() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("lyr-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let calls = Calls()
        let svc = LyricsService(directory: dir) { url in
            await calls.add(url.path)
            if url.path.hasSuffix("/get") { return (Data(), 404) }
            return (Data(#"[{"duration":200,"syncedLyrics":"[00:02.00]hi"}]"#.utf8), 200)
        }
        let r = await svc.lyrics(title: "Song (feat. X)", artist: "A, B", album: "", duration: 200)
        XCTAssertEqual(r?.synced, [LyricLine(time: 2, text: "hi")])
        let before = await calls.count
        let again = await svc.lyrics(title: "Song (feat. X)", artist: "A, B", album: "", duration: 200)
        XCTAssertEqual(again, r)
        let after = await calls.count
        XCTAssertEqual(before, after, "lần hai phải đọc từ cache, không gọi mạng")
    }

    func testMissIsRememberedForSession() async {
        let calls = Calls()
        let svc = LyricsService(directory: nil) { url in await calls.add(url.path); return (Data(), 404) }
        let a = await svc.lyrics(title: "Nope", artist: "Nobody", album: "", duration: 10)
        XCTAssertNil(a)
        let n = await calls.count
        _ = await svc.lyrics(title: "Nope", artist: "Nobody", album: "", duration: 10)
        let m = await calls.count
        XCTAssertEqual(n, m)
    }
}

private actor Calls { var paths: [String] = []; func add(_ p: String) { paths.append(p) }; var count: Int { paths.count } }

@MainActor
final class MusicIslandTests: XCTestCase {
    func testLivePeekCanBeSetAndRemoved() {
        let page = MusicPage(store: NowPlayingStore(adapter: nil, lyricsService: LyricsService(directory: nil)))
        let model = IslandModel(pages: [DemoActivity(id: "home.clock", title: "Giờ", detail: ""), page])
        model.setLive(page, true)
        XCTAssertEqual(model.phase, .peek)
        XCTAssertEqual(model.center.current?.id, "page.music")
        model.setLive(page, false)
        XCTAssertEqual(model.phase, .closed)
    }

    func testStoreTracksPlayingAndLyricIndex() {
        let store = NowPlayingStore(adapter: nil, lyricsService: LyricsService(directory: nil))
        var events: [Bool] = []
        store.onPlayingChange = { events.append($0) }
        store.lyricsEnabled = { false }
        let info = NowPlayingInfo(payload: ["title": "T", "playing": true, "duration": 100.0, "elapsedTime": 0.0, "bundleIdentifier": "b"])!
        store.apply(info: info, artwork: nil)
        store.apply(info: nil, artwork: .some(nil))
        XCTAssertEqual(events, [true, false])
        XCTAssertFalse(store.isPlaying)
    }
}

@MainActor
final class LyricSchedulerTests: XCTestCase {
    private let lines = [LyricLine(time: 5, text: "a"), LyricLine(time: 10, text: "b"), LyricLine(time: 15, text: "c")]

    func testNextDelayCountsDownToTheNextLineMinusLead() {
        let lead = NowPlayingStore.lyricLead
        XCTAssertEqual(NowPlayingStore.nextLyricDelay(lines: lines, position: 0, rate: 1)!, 5 - lead, accuracy: 1e-9)        // chưa tới dòng đầu
        XCTAssertEqual(NowPlayingStore.nextLyricDelay(lines: lines, position: 4.8, rate: 1)!, 10 - lead - 4.8, accuracy: 1e-9) // đã vào dòng 0 nhờ lead
        XCTAssertEqual(NowPlayingStore.nextLyricDelay(lines: lines, position: 12, rate: 1)!, 15 - lead - 12, accuracy: 1e-9)
        XCTAssertNil(NowPlayingStore.nextLyricDelay(lines: lines, position: 20, rate: 1))                                      // hết lời
        XCTAssertNil(NowPlayingStore.nextLyricDelay(lines: [], position: 0, rate: 1))
    }

    func testRateScalesTheDelay() {
        let one = NowPlayingStore.nextLyricDelay(lines: lines, position: 0, rate: 1)!
        let two = NowPlayingStore.nextLyricDelay(lines: lines, position: 0, rate: 2)!
        XCTAssertEqual(two, one / 2, accuracy: 1e-9)
    }

    private func playing(elapsed: Double) -> NowPlayingInfo {
        NowPlayingInfo(payload: ["title": "T", "playing": true, "duration": 100.0, "elapsedTime": elapsed, "playbackRate": 1.0, "bundleIdentifier": "b"])!
    }

    func testIndexAdvancesExactlyOnTimeWithoutPolling() async throws {
        let store = NowPlayingStore(adapter: nil, lyricsService: LyricsService(directory: nil))
        store.lyricsEnabled = { false }
        store.apply(info: playing(elapsed: 0), artwork: nil)
        store.setLyrics(.synced([LyricLine(time: 0.5, text: "a"), LyricLine(time: 0.9, text: "b"), LyricLine(time: 60, text: "c")]))
        XCTAssertNil(store.lyricIndex)                                   // 0 + lead(0,3) < 0,5
        try await Task.sleep(for: .milliseconds(330))                    // dòng a tới giờ ở ~0,2s
        XCTAssertEqual(store.lyricIndex, 0)
        try await Task.sleep(for: .milliseconds(450))                    // dòng b tới giờ ở ~0,6s
        XCTAssertEqual(store.lyricIndex, 1)
    }

    func testSeekJumpsImmediatelyAndPauseStopsTheClock() async throws {
        let store = NowPlayingStore(adapter: nil, lyricsService: LyricsService(directory: nil))
        store.lyricsEnabled = { false }
        store.apply(info: playing(elapsed: 0), artwork: nil)
        store.setLyrics(.synced([LyricLine(time: 1, text: "a"), LyricLine(time: 20, text: "b"), LyricLine(time: 40, text: "c")]))
        store.seek(to: 25)
        XCTAssertEqual(store.lyricIndex, 1)                              // tua: nhảy ngay, không chờ nhịp kế
        store.seek(to: 39.5)                                             // gần dòng c (40 - lead 0,3 = 39,7)
        XCTAssertEqual(store.lyricIndex, 1)
        store.togglePlayPause()                                          // tạm dừng: bộ hẹn giờ phải dừng
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(store.lyricIndex, 1)
        store.togglePlayPause()                                          // phát lại: tới dòng c trong ~0,2s
        try await Task.sleep(for: .milliseconds(350))
        XCTAssertEqual(store.lyricIndex, 2)
    }

    func testLyricsLoadedAfterTheTrackStartAreSyncedToThePosition() {
        let store = NowPlayingStore(adapter: nil, lyricsService: LyricsService(directory: nil))
        store.lyricsEnabled = { false }
        store.apply(info: playing(elapsed: 12), artwork: nil)
        store.setLyrics(.synced(lines))                                  // lời tải về trễ: phải khớp vị trí hiện tại ngay
        XCTAssertEqual(store.lyricIndex, 1)
        store.setLyrics(.notFound)
        XCTAssertNil(store.lyricIndex)
    }
}

@MainActor
final class EqualizerBarsTests: XCTestCase {
    func testAnimatesOnlyWhilePlayingAndUsesCoreAnimation() {
        let v = EqualizerNSView()
        v.update(playing: false, color: .white)
        XCTAssertTrue(v.layer?.sublayers?.allSatisfy { $0.animation(forKey: "eq") == nil } ?? false)        // dừng: không animation nào chạy
        v.update(playing: true, color: .white)
        let anims = v.layer?.sublayers?.compactMap { $0.animation(forKey: "eq") as? CABasicAnimation } ?? []
        XCTAssertEqual(anims.count, 4)
        XCTAssertTrue(anims.allSatisfy { $0.repeatCount == .infinity && $0.autoreverses })                  // lặp vô hạn trong render server
        XCTAssertEqual(Set(anims.map(\.duration)).count, 4)                                                  // mỗi thanh một nhịp
        v.update(playing: false, color: .white)
        XCTAssertTrue(v.layer?.sublayers?.allSatisfy { $0.animation(forKey: "eq") == nil } ?? false)
        XCTAssertEqual(v.layer?.sublayers?.first?.bounds.height, EqualizerNSView.restHeight)
    }

    func testNoSwiftUIAnimationLoopRemains() throws {
        // Nguyên nhân gốc của 10–16% CPU: `.animation(_, value: ctx.date)` trong TimelineView. Không được quay lại.
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("src/Music/MusicPage.swift")
        let src = try String(contentsOf: url, encoding: .utf8)
        XCTAssertFalse(src.contains("value: ctx.date"), "đừng gắn animation theo mỗi nhịp TimelineView")
    }
}
