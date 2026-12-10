@testable import AnnouncerCore
import CoreGraphics
import Foundation
import Testing

@Suite struct ParserTests {
    @Test func textOnlyTakesTheDefaults() throws {
        let a = try AnnouncementParser.parse(["text": "  Build done  "])
        #expect(a.text == "Build done")
        let r = a.resolved(AnnouncementDefaults())
        #expect(r.volume == 70 && r.showFor == .seconds(10) && r.flash && r.chime && r.speak && r.title == nil)
    }

    @Test func everyField() throws {
        let a = try AnnouncementParser.parse(["text": "Hi", "title": "CI", "voice": "Zoe", "volume": 85, "duration": "until clicked",
                                              "flash": false, "chime": false, "speak": true])
        #expect(a.title == "CI" && a.voice == "Zoe" && a.volume == 85 && a.showFor == .untilClicked)
        #expect(a.flash == false && a.chime == false && a.speak == true)
    }

    @Test func durations() throws {
        #expect(try AnnouncementParser.duration(30) == .seconds(30))
        #expect(try AnnouncementParser.duration("2.5") == .seconds(2.5))
        #expect(try AnnouncementParser.duration("until_clicked") == .untilClicked)
        #expect(throws: AnnounceError.self) { try AnnouncementParser.duration(0) }
        #expect(throws: AnnounceError.self) { try AnnouncementParser.duration(4000) }
        #expect(throws: AnnounceError.self) { try AnnouncementParser.duration("forever") }
    }

    @Test func refusals() {
        func code(_ o: [String: Any]) -> String? {
            do { _ = try AnnouncementParser.parse(o); return nil } catch { return error.code }
        }
        #expect(code([:]) == "text_required")
        #expect(code(["text": "   "]) == "text_required")
        #expect(code(["text": 3]) == "bad_text")
        #expect(code(["text": String(repeating: "a", count: 1001)]) == "text_too_long")
        #expect(code(["text": "x", "volume": 101]) == "bad_volume")
        #expect(code(["text": "x", "volume": true]) == "bad_volume")
        #expect(code(["text": "x", "flash": "maybe"]) == "bad_flash")
        #expect(code(["text": "x", "colour": "red"]) == "unknown_field")
        #expect(code(["text": "x", "_via": "http"]) == nil)
    }

    @Test func errorsFollowTheCopyRules() {
        do { _ = try AnnouncementParser.parse(["text": "x", "colour": "red"]) } catch {
            #expect(!error.message.hasSuffix("."))
            #expect(!error.message.contains(". "))
        }
    }
}

@Suite struct QueueTests {
    @Test func oneAtATimeInOrder() throws {
        var q = AnnouncementQueue()
        let (a, pa) = try q.enqueue(Announcement(text: "one"))
        let (b, pb) = try q.enqueue(Announcement(text: "two"))
        #expect(a.id == "a1" && b.id == "a2" && pa == 0 && pb == 1)
        #expect(q.startNext()?.id == "a1")
        #expect(q.startNext() == nil, "never two at once")
        let (_, pc) = try q.enqueue(Announcement(text: "three"))
        #expect(pc == 2)
        #expect(q.finishCurrent(.finished)?.id == "a1")
        #expect(q.startNext()?.id == "a2")
        #expect(q.recent.first?.closedBy == .finished)
    }

    @Test func staleFinishIsIgnored() throws {
        var q = AnnouncementQueue()
        _ = try q.enqueue(Announcement(text: "one"))
        _ = q.startNext()
        #expect(q.finishCurrent(.finished, id: "a9") == nil)
        #expect(q.current?.id == "a1")
    }

    @Test func clearAndRemove() throws {
        var q = AnnouncementQueue()
        for t in ["a", "b", "c"] { _ = try q.enqueue(Announcement(text: t)) }
        _ = q.startNext()
        #expect(q.remove("a3")?.text == "c")
        #expect(q.find("a3")?.state == "dismissed")
        #expect(q.clear().map(\.id) == ["a1", "a2"])
        #expect(q.isIdle)
        #expect(q.find("a1")?.state == "cleared")
    }

    @Test func fullQueueRefuses() throws {
        var q = AnnouncementQueue()
        for _ in 0..<AnnouncementQueue.maxWaiting { _ = try q.enqueue(Announcement(text: "x")) }
        #expect(throws: AnnounceError.self) { try q.enqueue(Announcement(text: "x")) }
    }
}

@Suite struct VoiceTests {
    let voices = [
        VoiceInfo(id: "com.apple.voice.compact.en-GB.Daniel", name: "Daniel", language: "en-GB", quality: .standard),
        VoiceInfo(id: "com.apple.voice.enhanced.en-GB.Daniel", name: "Daniel", language: "en-GB", quality: .enhanced),
        VoiceInfo(id: "com.apple.voice.premium.en-US.Zoe", name: "Zoe (Premium)", language: "en-US", quality: .premium),
        VoiceInfo(id: "com.apple.speech.synthesis.voice.Bubbles", name: "Bubbles", language: "en-US", quality: .premium, novelty: true),
        VoiceInfo(id: "com.apple.voice.premium.it-IT.Federica", name: "Federica (Premium)", language: "it-IT", quality: .premium),
    ]

    @Test func qualityWinsWithinTheLanguage() {
        #expect(VoicePicker.best(voices, language: "en-GB")?.name == "Zoe (Premium)")
        #expect(VoicePicker.best(voices, language: "it_IT")?.name == "Federica (Premium)")
    }

    @Test func regionBreaksTies() {
        let two = [VoiceInfo(id: "a", name: "Ava", language: "en-US", quality: .premium),
                   VoiceInfo(id: "b", name: "Serena", language: "en-GB", quality: .premium)]
        #expect(VoicePicker.best(two, language: "en-GB")?.name == "Serena")
    }

    @Test func noveltyNeverWins() {
        let only = [voices[0], voices[3]]
        #expect(VoicePicker.best(only, language: "en-US")?.name == "Daniel")
        #expect(!VoicePicker.hasGoodVoice(only, language: "en-US"))
        #expect(VoicePicker.hasGoodVoice(voices, language: "en-US"))
    }

    @Test func unknownLanguageFallsBackToEnglish() {
        #expect(VoicePicker.best(voices, language: "fi-FI")?.name == "Zoe (Premium)")
    }

    @Test func matching() {
        #expect(VoicePicker.match("Zoe", in: voices)?.quality == .premium)
        #expect(VoicePicker.match("daniel", in: voices)?.quality == .enhanced)
        #expect(VoicePicker.match("com.apple.voice.compact.en-GB.Daniel", in: voices)?.quality == .standard)
        #expect(VoicePicker.match("Zo", in: voices) == nil)
    }
}

@Suite struct TypeScaleTests {
    @Test func shortIsBiggerThanLong() {
        let w = 1180.0
        #expect(TypeScale.message(characters: 20, width: w) > TypeScale.message(characters: 100, width: w))
        #expect(TypeScale.message(characters: 100, width: w) > TypeScale.message(characters: 900, width: w))
    }

    @Test func scalesWithTheDisplay() {
        #expect(TypeScale.message(characters: 20, width: 600) < TypeScale.message(characters: 20, width: 1200))
        #expect(TypeScale.cardWidth(screenWidth: 5120) == 1280)
        #expect(TypeScale.cardWidth(screenWidth: 1512) == 1179)
    }
}

@Suite struct KokoroVoiceTests {
    let apple = VoiceInfo(id: "com.apple.voice.premium.en-GB.Serena", name: "Serena (Premium)", language: "en-GB", quality: .premium)

    @Test func namesAndRegions() {
        #expect(VoiceInfo.kokoro("af_heart") == VoiceInfo(id: "kokoro:af_heart", name: "Heart (Kokoro)", language: "en-US", quality: .neural))
        #expect(VoiceInfo.kokoro("bm_george")?.language == "en-GB")
        #expect(VoiceInfo.kokoro("jf_alpha") == nil, "the phonemizer is English only")
    }

    @Test func kokoroHeartIsTheDefaultWhenPresent() {
        let voices = ["bf_emma", "af_heart", "am_adam"].compactMap(VoiceInfo.kokoro) + [apple]
        #expect(VoicePicker.best(voices, language: "en-GB")?.id == "kokoro:af_heart")
        #expect(VoicePicker.best([apple], language: "en-GB")?.id == apple.id, "Apple when Kokoro is missing")
    }

    @Test func requestsFindKokoroByIdOrName() {
        let voices = ["bf_emma", "af_heart"].compactMap(VoiceInfo.kokoro) + [apple]
        #expect(VoicePicker.match("bf_emma", in: voices)?.id == "kokoro:bf_emma")
        #expect(VoicePicker.match("kokoro:af_heart", in: voices)?.id == "kokoro:af_heart")
        #expect(VoicePicker.match("Emma", in: voices)?.id == "kokoro:bf_emma")
        #expect(VoicePicker.match("Serena", in: voices)?.id == apple.id)
    }
}

@Suite struct ScreenTests {
    // A laptop at the origin, a 4K display to its right at another scale, a third above.
    let laptop = ScreenInfo(id: 1, frame: CGRect(x: 0, y: 0, width: 1512, height: 982), scale: 2)
    let wide = ScreenInfo(id: 2, frame: CGRect(x: 1512, y: 0, width: 2560, height: 1440), scale: 1)
    let top = ScreenInfo(id: 3, frame: CGRect(x: 0, y: 982, width: 1920, height: 1080), scale: 2)
    var all: [ScreenInfo] { [laptop, wide, top] }

    @Test func choices() {
        #expect(ScreenPicker.select(.all, screens: all, pointer: .zero).map(\.id) == [1, 2, 3])
        #expect(ScreenPicker.select(.main, screens: all, pointer: CGPoint(x: 2000, y: 100)).map(\.id) == [1])
        #expect(ScreenPicker.select(.pointer, screens: all, pointer: CGPoint(x: 2000, y: 100)).map(\.id) == [2])
        #expect(ScreenPicker.select(.pointer, screens: all, pointer: CGPoint(x: 100, y: 1500)).map(\.id) == [3])
    }

    @Test func pointerInAGapFallsBackToMain() {
        #expect(ScreenPicker.select(.pointer, screens: all, pointer: CGPoint(x: 3000, y: 1800)).map(\.id) == [1])
    }

    @Test func noScreensNoPanels() {
        #expect(ScreenPicker.select(.all, screens: [], pointer: .zero).isEmpty)
        #expect(ScreenPicker.select(.pointer, screens: [], pointer: .zero).isEmpty)
    }

    @Test func pluggingInAddsAPanelForAll() {
        let c = ScreenPicker.update(.all, showing: [laptop], screens: [laptop, wide], pointer: .zero)
        #expect(c.remove.isEmpty && c.add.map(\.id) == [2] && c.move.isEmpty)
    }

    @Test func unpluggingRemovesItsPanel() {
        let c = ScreenPicker.update(.all, showing: [laptop, wide], screens: [laptop], pointer: .zero)
        #expect(c.remove == [2] && c.add.isEmpty)
    }

    @Test func oneScreenChoiceStaysPutUntilItsScreenGoes() {
        let stays = ScreenPicker.update(.pointer, showing: [wide], screens: all, pointer: CGPoint(x: 10, y: 10))
        #expect(stays.remove.isEmpty && stays.add.isEmpty)
        let moves = ScreenPicker.update(.pointer, showing: [wide], screens: [laptop, top], pointer: CGPoint(x: 10, y: 10))
        #expect(moves.remove == [2] && moves.add.map(\.id) == [1])
    }

    @Test func resolutionOrScaleChangeRedrawsThePanel() {
        var sharper = wide
        sharper.scale = 2
        let c = ScreenPicker.update(.all, showing: [laptop, wide], screens: [laptop, sharper], pointer: .zero)
        #expect(c.move.map(\.id) == [2] && c.remove.isEmpty && c.add.isEmpty)
    }

    @Test func allScreensGoneThenOneReturns() {
        let gone = ScreenPicker.update(.all, showing: [laptop], screens: [], pointer: .zero)
        #expect(gone.remove == [1])
        let back = ScreenPicker.update(.all, showing: [], screens: [laptop], pointer: .zero)
        #expect(back.add.map(\.id) == [1])
    }

    @Test func requestWords() throws {
        #expect(try AnnouncementParser.parse(["text": "x", "screens": "pointer"]).screens == .pointer)
        #expect(try AnnouncementParser.parse(["text": "x", "screens": "Main screen"]).screens == .main)
        #expect(try AnnouncementParser.parse(["text": "x"]).resolved(AnnouncementDefaults()).screens == .all)
        #expect(throws: AnnounceError.self) { try AnnouncementParser.parse(["text": "x", "screens": "left"]) }
    }
}

@Suite struct VoiceLabelTests {
    // What this Mac lists, trimmed: Daniel twice (compact and super-compact), Eddy in two regions,
    // a premium Ava and a plain one, and Kokoro voices.
    let voices = [
        VoiceInfo(id: "com.apple.voice.compact.en-GB.Daniel", name: "Daniel", language: "en-GB", quality: .standard),
        VoiceInfo(id: "com.apple.voice.super-compact.en-GB.Daniel", name: "Daniel", language: "en-GB", quality: .standard),
        VoiceInfo(id: "com.apple.eloquence.en-GB.Eddy", name: "Eddy", language: "en-GB", quality: .standard),
        VoiceInfo(id: "com.apple.eloquence.en-US.Eddy", name: "Eddy", language: "en-US", quality: .standard),
        VoiceInfo(id: "com.apple.voice.premium.en-US.Ava", name: "Ava (Premium)", language: "en-US", quality: .premium),
        VoiceInfo(id: "com.apple.voice.compact.en-US.Ava", name: "Ava", language: "en-US", quality: .standard),
        VoiceInfo(id: "com.apple.voice.compact.en-US.Samantha", name: "Samantha", language: "en-US", quality: .standard),
    ] + ["bf_emma", "af_heart"].compactMap(VoiceInfo.kokoro)

    @Test func duplicatesGoKeepingTheFullerOne() {
        let (kept, dropped) = VoiceLabels.dedupe(voices + [voices[0]])
        #expect(dropped.map(\.id).sorted() == ["com.apple.voice.compact.en-GB.Daniel", "com.apple.voice.super-compact.en-GB.Daniel"])
        #expect(kept.filter { $0.name == "Daniel" }.map(\.id) == ["com.apple.voice.compact.en-GB.Daniel"])
    }

    @Test func labelsNameSourceRegionAndQuality() {
        let kept = VoiceLabels.dedupe(voices).kept
        let l = VoiceLabels.labels(kept)
        #expect(l["com.apple.voice.compact.en-US.Samantha"] == "Samantha (Apple, US)")
        #expect(l["com.apple.voice.compact.en-GB.Daniel"] == "Daniel (Apple, UK)")
        #expect(l["com.apple.eloquence.en-GB.Eddy"] == "Eddy (Apple, UK)")
        #expect(l["com.apple.eloquence.en-US.Eddy"] == "Eddy (Apple, US)")
        #expect(l["com.apple.voice.premium.en-US.Ava"] == "Ava (Apple, US, Premium)")
        #expect(l["com.apple.voice.compact.en-US.Ava"] == "Ava (Apple, US)")
        #expect(l["kokoro:bf_emma"] == "Emma (Kokoro, UK)")
        #expect(l["kokoro:af_heart"] == "Heart (Kokoro, US)")
        #expect(Set(l.values).count == l.count, "every row reads differently")
    }

    @Test func kokoroFirstThenRegionThenName() {
        let order = VoiceLabels.sorted(VoiceLabels.dedupe(voices).kept).map { VoiceLabels.labels(voices)[$0.id] ?? "" }
        #expect(order.prefix(2) == ["Emma (Kokoro, UK)", "Heart (Kokoro, US)"])
        #expect(order.dropFirst(2).first == "Daniel (Apple, UK)")
    }

    @Test func requestsCanUseTheDisplayName() {
        #expect(VoicePicker.match("Eddy (Apple, US)", in: voices)?.id == "com.apple.eloquence.en-US.Eddy")
    }
}

@Suite struct ChimeTests {
    let files = ["Glass.aiff", "Basso.aiff", "Ping.aiff", "README.txt"]

    @Test func catalogOrderAndLabels() {
        let all = ChimeCatalog.all(systemFiles: files)
        #expect(all.map(\.displayName) == ["None", "Soft", "Bell", "Triple", "Gong", "Rise", "Basso (macOS)", "Glass (macOS)", "Ping (macOS)"])
        #expect(all.first { $0.name == "Glass" }?.id == "macos:glass")
        #expect(ChimeCatalog.defaultID == "soft")
    }

    @Test func matching() {
        let all = ChimeCatalog.all(systemFiles: files)
        #expect(ChimeCatalog.match("bell", in: all)?.id == "bell")
        #expect(ChimeCatalog.match("Glass", in: all)?.id == "macos:glass")
        #expect(ChimeCatalog.match("glass (macos)", in: all)?.id == "macos:glass")
        #expect(ChimeCatalog.match("macos:basso", in: all)?.id == "macos:basso")
        #expect(ChimeCatalog.match("Trumpet", in: all) == nil)
    }

    @Test func requests() throws {
        let d = AnnouncementDefaults()
        #expect(try AnnouncementParser.parse(["text": "x"]).resolved(d).chimeSound == "soft")
        let bell = try AnnouncementParser.parse(["text": "x", "chime": "bell"]).resolved(d)
        #expect(bell.chime && bell.chimeSound == "bell")
        #expect(try AnnouncementParser.parse(["text": "x", "chime": "none"]).resolved(d).chime == false)
        #expect(try AnnouncementParser.parse(["text": "x", "chime": false]).resolved(d).chime == false)
        #expect(try AnnouncementParser.parse(["text": "x", "chime": "true"]).resolved(d).chime == true)
        #expect(throws: AnnounceError.self) { try AnnouncementParser.parse(["text": "x", "chime": 3]) }
    }

    /// Rendered and measured, never played: each is short, never clips, and they differ in pitch and rhythm.
    @Test func originalsSoundDifferent() throws {
        var m: [String: ChimeSynth.Measure] = [:]
        for c in ChimeCatalog.originals {
            let s = try #require(ChimeSynth.render(c.id))
            let x = ChimeSynth.measure(s)
            #expect(x.seconds > 0.3 && x.seconds < 2.5, "\(c.id) length")
            #expect(x.peak <= 0.71 && x.peak > 0.5, "\(c.id) peak")
            #expect(abs(s.last ?? 1) < 0.01, "\(c.id) ends in silence")
            m[c.id] = x
        }
        #expect(m["triple"]!.onsets == 3)
        #expect(m["soft"]!.pitch > 500 && m["soft"]!.pitch < 800, "the soft one starts on E5")
        #expect(m["bell"]!.onsets == 1)
        #expect(m["gong"]!.pitch < 300, "the gong is low")
        #expect(m["bell"]!.pitch > 900, "the bell is bright")
        #expect(m["gong"]!.seconds > m["triple"]!.seconds)
    }
}
