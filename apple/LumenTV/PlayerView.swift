import SwiftUI
import TVVLCKit
import LumenCore

/// VLCKit behind a small observable surface: time, state and audio tracks.
final class PlayerController: NSObject, ObservableObject, VLCMediaPlayerDelegate {
    let player = VLCMediaPlayer()
    @Published var time: Double = 0
    @Published var duration: Double = 0
    @Published var playing = false
    @Published var buffering = true
    @Published var ended = false
    @Published var error: String?
    @Published var audio: [AudioTrackInfo] = []
    @Published var subTracks: [(id: Int32, name: String)] = []
    @Published var subTrack: Int32 = -1

    /// Where a resumed stream is headed, until it is there. Its place isn't saved while this waits: the stream
    /// opens at its start, and a save then would put the profile back at the beginning.
    private var pendingStart = 0.0
    private var startTries = 0
    private var startTried = Date.distantPast
    var resuming: Bool { pendingStart > 0 }
    /// Stopped by the page (it is closing): what VLC reports after that is not where the profile was.
    private(set) var stopped = false

    override init() {
        super.init()
        player.delegate = self
    }

    func load(_ url: URL, from start: Double = 0) {
        time = max(0, start); duration = 0; ended = false; error = nil; buffering = true; audio = []; subTracks = []; subTrack = -1
        // Opening, so nothing is playing yet: a stale "playing" from the stream before made a new one look started.
        playing = false
        stopped = false
        pendingStart = max(0, start); startTries = 0; startTried = .distantPast
        let m = VLCMedia(url: url)
        m.addOptions(["network-caching": 3000])
        // A resume is asked of the stream itself, so it opens on the right picture. Where that is ignored, the
        // first time updates seek there (mediaPlayerTimeChanged).
        if start > 0 { m.addOptions(["start-time": Int(start)]) }
        player.media = m
        player.play()
    }
    func stop() { stopped = true; player.stop() }
    func toggle() { player.isPlaying ? player.pause() : player.play() }
    func seek(to t: Double) { pendingStart = 0; player.time = VLCTime(int: Int32(max(0, t) * 1000)); time = t }
    /// Until VLC knows the length, duration is 0: clamping to it sent every skip back to the start.
    func jump(_ s: Double) { let t = max(0, time + s); seek(to: duration > 0 ? min(t, max(0, duration - 1)) : t) }

    func mediaPlayerTimeChanged(_ n: Notification) {
        if stopped { return }
        let now = Double(player.time.intValue) / 1000
        if let len = player.media?.length.intValue, len > 0 { duration = Double(len) / 1000 }
        if buffering { buffering = false }
        if pendingStart > 0 {
            // There, or a stream that can't be moved (four tries, 1.5 s apart): it plays from where it is.
            if now >= pendingStart - 5 || startTries >= 4 { pendingStart = 0 }
            else {
                if Date().timeIntervalSince(startTried) > 1.5 { startTries += 1; startTried = Date(); player.time = VLCTime(int: Int32(pendingStart * 1000)) }
                return
            }
        }
        time = now
        if audio.isEmpty { refreshAudio() }
        if subTracks.isEmpty { refreshSubs() }
        if player.currentVideoSubTitleIndex != subTrack && (subTrack >= 0 || player.currentVideoSubTitleIndex >= 0) { player.currentVideoSubTitleIndex = subTrack }
    }
    /// Subtitle tracks inside the stream. VLC turns the first one on by itself; Lumen starts with them off, like the web.
    func refreshSubs() {
        let names = (player.videoSubTitlesNames as? [String]) ?? []
        let ids = (player.videoSubTitlesIndexes as? [NSNumber]) ?? []
        let list = zip(ids, names).filter { $0.0.int32Value >= 0 }.map { (id: $0.0.int32Value, name: $0.1.replacingOccurrences(of: #"^Track \d+\s*-?\s*"#, with: "", options: .regularExpression).replacingOccurrences(of: #"\s*-\s*\[[^\]]+\]$"#, with: "", options: .regularExpression)) }
        guard !list.isEmpty else { return }
        subTracks = list
    }
    func setSub(_ id: Int32) { player.currentVideoSubTitleIndex = id; subTrack = id }
    func mediaPlayerStateChanged(_ n: Notification) {
        switch player.state {
        case .playing: playing = true; buffering = false
        case .paused: playing = false
        case .opening, .buffering: if time == 0 { buffering = true }
        case .ended: playing = false; ended = true
        case .error: playing = false; error = "This stream could not be played."
        case .stopped: playing = false
        default: break
        }
    }

    /// VLC names tracks like "Track 1 - [English]" or "English 5.1 - [eng]". Pull out the language.
    func refreshAudio() {
        let names = (player.audioTrackNames as? [String]) ?? []
        let ids = (player.audioTrackIndexes as? [NSNumber]) ?? []
        let cur = player.currentAudioTrackIndex
        var out: [AudioTrackInfo] = []
        for (name, id) in zip(names, ids) where id.int32Value >= 0 {
            let bracket = name.range(of: #"\[([^\]]+)\]"#, options: .regularExpression).map { String(name[$0].dropFirst().dropLast()) } ?? ""
            let lang = Self.code(for: bracket)
            var label = name.replacingOccurrences(of: #"\s*-?\s*\[[^\]]+\]"#, with: "", options: .regularExpression)
            label = label.replacingOccurrences(of: #"^Track \d+\s*-?\s*"#, with: "", options: .regularExpression)
            if label.isEmpty { label = bracket.count > 3 ? bracket : "" }
            out.append(AudioTrackInfo(id: id.stringValue, lang: lang, label: label, on: id.int32Value == cur))
        }
        audio = AudioLabel.display(out)
    }
    func setAudio(_ t: AudioTrackInfo) {
        player.currentAudioTrackIndex = Int32(t.id) ?? -1
        refreshAudio()
    }
    static func code(for s: String) -> String {
        if s.count <= 3 { return s }
        let en = Locale(identifier: "en")
        return Locale.LanguageCode.isoLanguageCodes.first { en.localizedString(forLanguageCode: $0.identifier)?.caseInsensitiveCompare(s) == .orderedSame }?.identifier ?? ""
    }
}

struct VLCSurface: UIViewRepresentable {
    let player: VLCMediaPlayer
    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.backgroundColor = .black
        player.drawable = v
        return v
    }
    func updateUIView(_ v: UIView, context: Context) {}
}

/// The full-screen player, with the remote as tv.js has it. Watching: ←/→ skip 10 s on every press and only show
/// the bar, Select plays or pauses and opens the controls, ↑/↓ open them too. In the controls the arrows move
/// between the buttons and they stay up; Menu goes back one step (panel, controls, then out).
struct PlayerView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var router: Router
    /// Leave the player: the router drops it and hands focus back to what started it.
    private func dismiss() { router.playing = nil }
    let request: PlayRequest

    @StateObject private var pc = PlayerController()
    @State private var episode: Episode?
    /// The title and progress bar are up (pokeChrome: gone 3.2 s after the last press).
    @State private var controls = true
    /// The remote is in the row of buttons (TV.controls): they stay up until Menu.
    @State private var inControls = false
    @State private var panel: Panel?
    @State private var skipVisible = false
    @State private var hideTask: Task<Void, Never>?
    @State private var epSeason = 1
    // Subtitles Lumen loaded (OpenSubtitles), drawn over the picture like native.js does on Android.
    @State private var cues: [Cue] = []
    @State private var subOn = false
    @State private var subLang = ""
    /// The OpenSubtitles file on screen (SUB.fileId), so the list can tick it.
    @State private var subFileId = 0
    @State private var subOffset = 0.0
    @State private var autoFor = ""
    // The Audio and subtitles panel (SP and SUB_FOUND in subs.js): the page it's on, the file being loaded, the files
    // that failed for this title, what went wrong, and every search made for this title, by language.
    @State private var subPage: SubPage = .main
    @State private var subBusy = 0
    @State private var subBad: Set<Int> = []
    @State private var subErr = ""
    @State private var subFound: [String: [Subs.Result]] = [:]
    enum SubPage: Equatable { case main, files(String), langs }
    @FocusState private var focus: Focus?
    @State private var rescued = Date.distantPast
    /// When the profile's place was last saved (lastSave in media.js).
    @State private var saved = Date.distantPast
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.scenePhase) private var phase

    enum Panel { case episodes, audio }
    var itemKey: String { episode?.key ?? request.movie?.key ?? "" }
    enum Focus: Hashable { case surface, play, rewind, forward, scrub, skip, episodes, audio, next, panel, error, row(String), sub(String) }
    /// The last press on the scrubber: which way, and when (a held key repeats within Lamp.heldKey).
    @State private var lastScrub: (dir: Double, at: Date) = (0, .distantPast)

    var title: String { episode?.seriesName ?? request.movie?.name ?? "" }
    var series: SeriesInfo? { episode.flatMap { model.cachedSeries($0.seriesKey) } }
    var next: Episode? { episode.flatMap { e in series?.next(after: e) } }

    var body: some View {
        let _ = Perf.hit("PlayerView") // PERF
        ZStack {
            VLCSurface(player: pc.player).ignoresSafeArea()

            // Focus target while the controls rest: catches the remote. Select plays or pauses and opens the controls.
            Button { pc.toggle(); showControls() } label: { Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity) }
                .buttonStyle(NoChrome())
                .focused($focus, equals: .surface)
                .disabled(inControls || panel != nil || pc.error != nil)

            if subOn, let c = Subs.cue(cues, at: pc.time, offset: subOffset) { subtitle(c.t) }
            if controls && panel == nil { controlsView.transition(.opacity) }
            // Over the chrome's scrim, which would dim them.
            if pc.buffering && pc.error == nil { ProgressView().scaleEffect(1.6) }
            if let err = pc.error { errorView(err) }

            if skipVisible && panel == nil {
                VStack { Spacer(); HStack { Spacer()
                    Button("Skip intro") { skipIntro() }
                        .buttonStyle(.lamp())
                        .focused($focus, equals: .skip)
                } }
                // The safe area is the side margin (the gutter on top of it doubled it); above the controls when they're up.
                .padding(.bottom, controls ? 200 : 30)
            }

            if panel == .episodes, let s = series, let e = episode { episodesPanel(s, current: e) }
            if panel == .audio { audioPanel }
        }
        .background(Color.black)
        .onMoveCommand { dir in
            // In the controls the arrows belong to the buttons, but for the scrubber: from it Left and Right move
            // through the film. Out of the controls, left and right seek on every press (showing the bar used to
            // take the remote into the buttons, so only the first press skipped).
            guard panel == nil, pc.error == nil else { return }
            if inControls {
                if focus == .scrub, dir == .left || dir == .right { scrub(dir == .right ? 1 : -1) }
                return
            }
            if dir == .left { pc.jump(-10); flash(); save(force: true) } else if dir == .right { pc.jump(10); flash(); save(force: true) } else { showControls() }
        }
        .onPlayPauseCommand { pc.toggle(); if !inControls { flash() } }
        .onExitCommand {
            // The Audio and subtitles panel steps back a page first (subsPanelBack).
            if panel == .audio { subsBack() }
            else if panel != nil { closePanel() }
            else if inControls { hideControls() }
            else { close() }
        }
        .onAppear { start() }
        .onDisappear { leave(); hideTask?.cancel() }
        .onChange(of: pc.time) { _, t in save(); tick(t) }
        // The TV button sends the app away with the film still open: its place is kept, and written at once.
        .onChange(of: phase) { _, p in if p != .active { save(force: true); model.flush() } }
        .onChange(of: focus) { _, f in
            // Never leave the remote with nothing to act on (at most twice a second, so a target that can't take focus doesn't loop).
            if f == nil, Date().timeIntervalSince(rescued) > 0.5 { rescued = Date(); setFocus(restFocus) }
        }
        .onChange(of: pc.ended) { _, done in
            guard done else { return }
            save(force: true)
            if let n = next { model.toast("Up next: S\(n.season):E\(n.num) \(n.title)"); play(n) } else { dismiss() }
        }
        // Playing (again): the bar goes after its 3.2 s. It waits while paused or still opening.
        .onChange(of: pc.playing) { _, p in if p && !inControls { scheduleHide() }; if !p { save(force: true) } }
        // The message's Back button takes the remote (it sits inside the picture's own focus area, out of the arrows' reach).
        .onChange(of: pc.error) { _, e in if e != nil { panel = nil; setFocus(.error) } }
        .onChange(of: pc.audio) { _, list in autoAudio(list) }
        .onChange(of: pc.duration) { _, d in if d > 0 { autoSubs() } }
        .animation(Theme.Motion.ease(Theme.Motion.panel), value: controls)
        .animation(Theme.Motion.ease(Theme.Motion.panel), value: inControls)
        .animation(Theme.Motion.ease(Theme.Motion.panel), value: panel)
    }

    // MARK: playback

    func start() {
        // Opens with the bar up and the remote on the picture, never on a button.
        setFocus(.surface)
        if let u = request.testURL {
            pc.load(u); scheduleHide()
            #if DEBUG
            // Scripted remote for the simulator (-lumenStep script, or panel to stop with the panel open): open the
            // panel, close it, then the Skip intro hand-off. Without it the test stream just plays, for the remote.
            if UserDefaults.standard.string(forKey: "lumenStep") != nil { Task { @MainActor in
                func log(_ s: String) { NSLog("Lumen focus: \(s) → \(String(describing: focus)) controls=\(controls) panel=\(String(describing: panel))") }
                try? await Task.sleep(for: .seconds(6)); showControls(); try? await Task.sleep(for: .seconds(1)); log("controls")
                openPanel(.audio); try? await Task.sleep(for: .seconds(1)); log("panel open, subs=\(pc.subTracks.map(\.name)) cur=\(pc.player.currentVideoSubTitleIndex)")
                if let t = pc.subTracks.first { pc.setSub(t.id) }; try? await Task.sleep(for: .seconds(2)); log("picked first track cur=\(pc.player.currentVideoSubTitleIndex)")
                if UserDefaults.standard.string(forKey: "lumenStep") == "panel" { return }
                closePanel(); try? await Task.sleep(for: .seconds(1)); log("panel closed")
                hideControls(); try? await Task.sleep(for: .seconds(1)); log("controls hidden")
                skipVisible = true; setFocus(.skip); try? await Task.sleep(for: .seconds(1)); log("skip shown")
                skipVisible = false; showControls(); try? await Task.sleep(for: .seconds(1)); log("after skip")
                hideControls(); try? await Task.sleep(for: .seconds(1)); log("after skip, hidden")
            } }
            #endif
            return
        }
        guard let src = model.source else { return }
        // The resume lookup at the top of playMedia(): a film at its saved place, an episode when it is the one
        // the series' entry is on. A request that says where to start (the menu's start over) is taken at its word.
        if let m = request.movie { open(src.movieURL(m), at: request.from ?? Watch.resume(model.progress(m))) }
        else if let e = request.episode {
            episode = e; epSeason = e.season
            open(src.episodeURL(e), at: request.from ?? Watch.resume(model.progress(e.seriesKey), episodeId: e.epId))
        }
        scheduleHide()
    }
    func open(_ url: URL, at: Double) {
        pc.load(url, from: at)
        if at > 0 { model.toast("Resuming at \(Titles.clock(seconds: at))") }
    }

    // MARK: watch history (saveProgress in media.js; the rules are Watch's)

    /// What is playing, as the watch history files it. The test stream keeps none.
    var watching: Watch.Playing? {
        guard request.testURL == nil else { return nil }
        if let e = episode { return .episode(e, next: next) }
        return request.movie.map { .movie(key: $0.key) }
    }
    /// Every five seconds while it plays, and at once (`force`) on pause, after a seek, at the end, on a change of
    /// episode and when the player closes. Nothing is saved before the length is known, while a resume is still
    /// on its way to its place, or after the stream has been stopped. Only the save on closing is said aloud:
    /// the pages under the player show the new place when they're back, and aren't redrawn for the others.
    func save(force: Bool = false, aloud: Bool = false) {
        guard let w = watching, pc.duration > 0, !pc.resuming, !pc.stopped else { return }
        if !force, Date().timeIntervalSince(saved) < Watch.every { return }
        saved = Date()
        model.saveProgress(w, t: pc.time, d: pc.duration, quiet: !aloud)
    }
    /// The player is going (Menu, or another request took its place): the place is saved before the stream stops.
    func leave() {
        guard !pc.stopped else { return }
        save(force: true, aloud: true)
        pc.stop()
    }
    /// Menu, out of the player.
    func close() { leave(); dismiss() }
    func play(_ e: Episode) {
        guard let src = model.source else { return }
        // The one that was playing keeps its place (or, finished, hands the series on to this one).
        save(force: true)
        panel = nil
        episode = e
        epSeason = e.season
        model.intro.reset()
        skipVisible = false
        // A new title: the last one's subtitles go, with what was found and what failed for it.
        cues = []; subOn = false; subOffset = 0; subLang = ""; subFileId = 0
        subBad = []; subFound = [:]; subErr = ""; subBusy = 0; subPage = .main
        pc.load(src.episodeURL(e), from: Watch.resume(model.progress(e.seriesKey), episodeId: e.epId))
        if inControls { showControls() } else { flash(); setFocus(restFocus) }
    }
    func tick(_ t: Double) {
        guard let e = episode else { return }
        model.intro.tick(episodeKey: e.key, seriesKey: e.seriesKey, t: t)
        let show = model.intro.shouldShow(episodeKey: e.key, seriesKey: e.seriesKey, t: t, playing: pc.playing)
        if show != skipVisible {
            skipVisible = show
            // Like Netflix: the button takes focus, so one click on the remote skips.
            if show && panel == nil { setFocus(.skip) } else if !show && (focus == .skip || focus == nil) { setFocus(inControls ? .play : .surface) }
        }
    }
    func skipIntro() {
        guard let e = episode else { return }
        let to = model.intro.skip(episodeKey: e.key, seriesKey: e.seriesKey, t: pc.time, duration: pc.duration)
        pc.seek(to: to)
        save(force: true)
        skipVisible = false
        if inControls { showControls() } else { flash(); setFocus(.surface) }
    }
    func autoAudio(_ list: [AudioTrackInfo]) {
        if let t = AudioLabel.autoPick(list, preferred: model.audioLang) { pc.setAudio(t) }
    }

    // MARK: controls

    /// tvOS drops a focus request for a view that's being added or enabled in the same update, which left the
    /// remote with nothing focused (after Skip intro, or opening a panel). Ask again once the views are there.
    func setFocus(_ f: Focus) {
        focus = f
        DispatchQueue.main.async { if focus != f { focus = f } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { if focus == nil { focus = f } }
    }
    var restFocus: Focus {
        if panel == .audio { return .sub(subPage == .main ? subMainCurrent : "back") }
        return panel != nil ? .panel : pc.error != nil ? .error : skipVisible ? .skip : inControls ? .play : .surface
    }
    func openPanel(_ p: Panel) {
        panel = p; hideTask?.cancel()
        // Audio and subtitles opens on its main page, on the row that's in use (paintSubsPanel('current')).
        if p == .audio { subPage = .main; subErr = ""; setFocus(.sub(subMainCurrent)) } else { setFocus(.panel) }
    }
    func closePanel() {
        let was = panel
        panel = nil
        showControls(focusOn: was == .episodes && episode != nil ? .episodes : .audio)
    }

    /// Into the controls (tvControls(true)): the buttons take the remote and stay up while it's in them.
    func showControls(focusOn f: Focus = .play) {
        controls = true; inControls = true
        hideTask?.cancel()
        setFocus(skipVisible ? .skip : f)
    }
    /// Out of the controls (tvControls(false)): back on the picture. The bar goes too, unless paused.
    func hideControls() {
        guard panel == nil else { return }
        inControls = false
        if pc.playing { controls = false } else { scheduleHide() }
        setFocus(skipVisible ? .skip : .surface)
    }
    /// The bar alone (pokeChrome): the remote stays on the picture, so the next press still seeks.
    func flash() { controls = true; scheduleHide() }
    func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_200_000_000)
            if !Task.isCancelled && pc.playing && panel == nil && !inControls { controls = false }
        }
    }

    /// The scrubber: ten seconds a press, thirty while the key is held (the scrubber rule in tv.js).
    func scrub(_ dir: Double) {
        let held = lastScrub.dir == dir && Date().timeIntervalSince(lastScrub.at) < Lamp.heldKey
        lastScrub = (dir, Date())
        pc.jump(dir * (held ? 30 : 10))
        save(force: true)
    }

    var controlsView: some View {
        VStack(alignment: .leading, spacing: 22) {
            Spacer()
            Text(title).font(.system(size: Theme.Size.page, weight: .bold))
            if let e = episode { Text("S\(e.season):E\(e.num)  \(e.title)").foregroundStyle(Theme.text2) }
            // The buttons come with the controls (with only the bar up they'd take the next arrow press), and sit
            // over the scrubber: Down from them lands on it, Up goes back.
            if inControls { transport.padding(.bottom, 62).transition(.opacity) }
            // A stop for the remote while the controls are up: Select pauses or plays, Left and Right move through the film.
            Button { pc.toggle(); scheduleHide() } label: {
                Scrubber(value: pc.duration > 0 ? pc.time / pc.duration : 0, time: pc.time, lit: focus == .scrub)
            }
            .buttonStyle(NoChrome())
            .focused($focus, equals: .scrub)
            .disabled(!inControls)
            .accessibilityLabel("Position in the film")
            .accessibilityValue(pc.duration > 0 ? "\(Titles.clock(seconds: pc.time)) of \(Titles.clock(seconds: pc.duration))" : Titles.clock(seconds: pc.time))
            HStack {
                Text(Titles.clock(seconds: pc.time))
                Spacer()
                Text(pc.duration > 0 ? "−" + Titles.clock(seconds: pc.duration - pc.time) : "")
            }
            .font(.system(size: Theme.Size.caption).monospacedDigit()).foregroundStyle(Theme.muted)
        }
        // The safe area is the margin: 80 at the sides, 60 below (the gutter on top of it doubled both).
        .background(Scrim.player.ignoresSafeArea())
    }

    /// The buttons. Those that are only a symbol say what they are while they have focus.
    var transport: some View {
            HStack(spacing: 30) {
                Button { pc.jump(-10); scheduleHide(); save(force: true) } label: { Image(systemName: "gobackward.10") }
                    .buttonStyle(.lamp(round: true)).accessibilityLabel("Back 10 seconds").says("Back 10 seconds", edge: .leading)
                    // Every button the remote can be on has its own name here: on one without, the focus read as
                    // nowhere and was handed back to Play.
                    .focused($focus, equals: .rewind)
                Button { pc.toggle(); scheduleHide() } label: { Image(systemName: pc.playing ? "pause.fill" : "play.fill") }
                    .buttonStyle(.lamp(.primary, round: true)).accessibilityLabel("Play or pause").says("Play or pause")
                    .focused($focus, equals: .play)
                Button { pc.jump(10); scheduleHide(); save(force: true) } label: { Image(systemName: "goforward.10") }
                    .buttonStyle(.lamp(round: true)).accessibilityLabel("Forward 10 seconds").says("Forward 10 seconds")
                    .focused($focus, equals: .forward)
                Spacer()
                if episode != nil {
                    Button { if let e = episode { epSeason = e.season }; openPanel(.episodes) } label: { Label("Episodes", systemImage: "list.bullet.rectangle") }
                        .buttonStyle(.lamp())
                        .focused($focus, equals: .episodes)
                }
                Button { openPanel(.audio) } label: { Label("Audio and subtitles", systemImage: subOn || pc.subTrack >= 0 ? "captions.bubble.fill" : "captions.bubble") }
                    .buttonStyle(.lamp())
                    .focused($focus, equals: .audio)
                if let n = next {
                    Button { play(n) } label: { Label("Next episode", systemImage: "forward.end.fill") }
                        .buttonStyle(.lamp())
                        .focused($focus, equals: .next)
                }
            }
    }

    func episodesPanel(_ s: SeriesInfo, current: Episode) -> some View {
        // What an episode without a still shows: the series' backdrop, else its cover (as on the detail page).
        let show = model.item(current.seriesKey)
        let stills = show.map { [model.backdropURL($0), model.posterURL($0, .w500)] } ?? []
        return HStack {
            Spacer()
            VStack(alignment: .leading, spacing: 20) {
                Text(current.seriesName).font(.system(size: Theme.Size.row, weight: .bold)).lineLimit(2)
                if s.seasons.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 16) {
                            ForEach(s.seasons, id: \.self) { n in
                                // The season showing is the chip that's lit amber.
                                Button("Season \(n)") { epSeason = n }
                                    .buttonStyle(.lamp(.chip(on: n == epSeason), compact: true))
                            }
                        }
                        .padding(.vertical, 16).padding(.horizontal, 6)
                    }
                    .scrollClipDisabled()
                }
                ScrollViewReader { proxy in
                    ScrollView(.vertical) {
                        LazyVStack(spacing: 14) {
                            ForEach(s.bySeason[epSeason] ?? []) { e in
                                Button { if e.epId == current.epId { closePanel() } else { play(e) } } label: {
                                    EpisodeRow(ep: e, current: e.epId == current.epId, fallback: stills)
                                }
                                .buttonStyle(LitRow(rest: Theme.surface2, padH: 16, padV: 16, glow: true))
                                .focused($focus, equals: e.epId == current.epId ? .panel : .row(e.key))
                                .id(e.key)
                            }
                        }
                        .padding(.vertical, 20)
                    }
                    .onAppear { proxy.scrollTo(current.key, anchor: .center) }
                }
            }
            .padding(.leading, 50).padding(.trailing, Theme.gutter).padding(.vertical, Theme.safeY)
            .frame(width: 980)
            .frame(maxHeight: .infinity)
            .background(Theme.surface)
        }
        .ignoresSafeArea()
        .transition(.lampSlide(.trailing, still: still))
    }

    // MARK: Audio and subtitles (the panel in subs.js)

    /// The panel beside the picture, so the subtitles stay in view while you choose (paintSubsPanel). It stays open
    /// after every pick. Three pages: the main one; the files for one language (try another when the first is wrong
    /// or out of step, and set the timing); and the other languages. Menu steps out one page, then closes.
    var audioPanel: some View {
        let prefs = model.subPrefs, lang = prefs.lang ?? "en"
        let title: String = {
            switch subPage { case .main: return "Audio and subtitles"; case .files(let l): return "\(Subs.langName(l)) subtitles"; case .langs: return "More languages" }
        }()
        return HStack {
            Spacer()
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 18) {
                    // The web's Back arrow. On a list page it's also where the remote rests while a search is on its way.
                    if subPage != .main {
                        Button { subsBack() } label: { Image(systemName: "arrow.left") }
                            .buttonStyle(.lamp(round: true, compact: true)).accessibilityLabel("Back")
                            .focused($focus, equals: .sub("back"))
                    }
                    Text(title).font(.system(size: Theme.Size.row, weight: .bold)).lineLimit(2)
                }
                .padding(.leading, 26).padding(.bottom, 14)
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 6) {
                        switch subPage {
                        case .main: subsMain(prefs, lang)
                        case .files(let l): subsFiles(l)
                        case .langs: subsLangs(lang)
                        }
                    }
                    // Room for a lit row to lift without the scroll view cutting its edges.
                    .padding(.horizontal, 8).padding(.vertical, 12)
                }
                .id(title)
            }
            .padding(.leading, 24).padding(.trailing, Theme.gutter - 26).padding(.vertical, Theme.safeY)
            .frame(width: 720)
            .frame(maxHeight: .infinity)
            .background(Theme.surface)
        }
        .ignoresSafeArea()
        .transition(.lampSlide(.trailing, still: still))
    }

    /// The main page: Audio (when there's a choice), Subtitles, Timing (while Lumen's own are on), Size, and the switch.
    @ViewBuilder func subsMain(_ prefs: SubPrefs, _ lang: String) -> some View {
        if pc.audio.count > 1 {
            subSec("Audio")
            ForEach(pc.audio, id: \.id) { t in
                subRow("audio:\(t.id)", t.label, check: t.on) {
                    pc.setAudio(t)
                    let l = AudioLabel.lang(t.lang)
                    if !l.isEmpty { model.audioLang = l }
                }
            }
        }
        subSec("Subtitles")
        subRow("off", "Off", check: !subOn && pc.subTrack < 0) { subOn = false; pc.setSub(-1) }
        ForEach(Array(pc.subTracks.enumerated()), id: \.element.id) { i, t in
            subRow("stream:\(t.id)", t.name.isEmpty ? "Track \(i + 1)" : t.name, small: "In this video", check: pc.subTrack == t.id) { subOn = false; pc.setSub(t.id) }
        }
        // One row for the profile's language: its files are a page away, and so are the other languages.
        let mine = subOn && subLang == lang
        let list = subFound["\(itemKey)|\(lang)"]
        let idx: Int? = mine ? list?.firstIndex(where: { $0.id == subFileId }) : nil
        subRow("lang", Subs.langName(lang), small: mine ? (idx.map { "On · file \($0 + 1) of \(list?.count ?? 0)" } ?? "On") : "Choose a file", check: mine, end: { subChevron }) { openSubFiles(lang) }
        subRow("langs", "More languages", end: { subChevron }) {
            subPage = .langs
            setFocus(.sub(Subs.langs.first { $0.0 != lang }.map { "pick:\($0.0)" } ?? "back"))
        }
        if subOn { subTiming }
        subSec("Size")
        HStack(spacing: 12) {
            ForEach([("s", "Small"), ("m", "Medium"), ("l", "Large")], id: \.0) { k, n in
                // The size in use is the one filled ivory.
                Button { model.setSubPrefs { $0.size = k } } label: { Text(n).frame(maxWidth: .infinity) }
                    .buttonStyle(.lamp((prefs.size ?? "m") == k ? .primary : .secondary, compact: true))
                    .focused($focus, equals: .sub("size:\(k)"))
                    .accessibilityAddTraits((prefs.size ?? "m") == k ? .isSelected : [])
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 10)
        let auto = prefs.auto ?? false
        subRow("auto", "Turn on for everything", small: auto ? "\(Subs.langName(lang)) subtitles start by themselves" : "Only when you ask", end: { SwitchPill(on: auto) }) {
            model.setSubPrefs { $0.auto = !auto }
        }
        .accessibilityValue(auto ? "On" : "Off")
    }

    /// The files for one language: the search on its way, what it found (the one in use ticked), or why it failed.
    @ViewBuilder func subsFiles(_ lang: String) -> some View {
        let name = Subs.langName(lang), k = "\(itemKey)|\(lang)"
        if !subErr.isEmpty {
            subNote(subErr)
            subRow("retry", "Try again") { subFound[k] = nil; openSubFiles(lang) }
        } else if let list = subFound[k] {
            subSec(list.count == 1 ? "1 file" : "\(list.count) files")
            ForEach(Array(list.enumerated()), id: \.element.id) { i, x in
                let label = Subs.fileName(x.name)
                subRow("file:\(x.id)", label.isEmpty ? "\(name) \(i + 1)" : label,
                       small: subBusy == x.id ? "Loading…" : subBad.contains(x.id) ? "Couldn’t load this one" : Subs.fileNote(x),
                       check: subOn && subLang == lang && subFileId == x.id) { useSubFile(x, lang) }
            }
            subNote("Wrong words or out of step? Try the next file.")
            if subOn && subLang == lang { subTiming }
        } else {
            subNote("Getting \(name) subtitles…")
            ForEach(0..<3, id: \.self) { _ in Skeleton().frame(height: 78) }
        }
    }

    /// Every language but the profile's; picking one opens its files.
    @ViewBuilder func subsLangs(_ lang: String) -> some View {
        ForEach(Subs.langs.filter { $0.0 != lang }, id: \.0) { k, n in
            subRow("pick:\(k)", n, end: { subChevron }) { openSubFiles(k) }
        }
    }

    /// One row of the panel (.ws-row): a check when it's the one in use, the label with a small line under it,
    /// and what sits at its end (a chevron, the switch).
    func subRow<End: View>(_ id: String, _ label: String, small: String = "", check: Bool = false, @ViewBuilder end: () -> End = { EmptyView() }, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(spacing: 14) {
                Image(systemName: "checkmark").font(.system(size: Theme.Size.caption, weight: .bold)).opacity(check ? 1 : 0).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(label).font(.system(size: Theme.Size.body, weight: .medium)).lineLimit(2).multilineTextAlignment(.leading)
                    if !small.isEmpty { Text(small).font(.system(size: Theme.Size.caption)).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading) }
                }
                Spacer(minLength: 8)
                end()
            }
        }
        .buttonStyle(LitRow(on: check))
        .focused($focus, equals: .sub(id))
        .accessibilityAddTraits(check ? .isSelected : [])
    }
    var subChevron: some View { Image(systemName: "chevron.right").font(.system(size: Theme.Size.caption, weight: .medium)).accessibilityHidden(true) }
    func subSec(_ t: String) -> some View {
        Text(t).font(.system(size: Theme.Size.caption, weight: .medium)).foregroundStyle(Theme.muted).padding(.leading, 18).padding(.top, 16).padding(.bottom, 4)
    }
    func subNote(_ t: String) -> some View {
        Text(t).font(.system(size: Theme.Size.caption)).foregroundStyle(Theme.muted).padding(.horizontal, 18).padding(.vertical, 10)
    }
    /// Earlier, where the subtitles stand, Later (.ws-step): half a second a press, on subtitles Lumen loaded.
    @ViewBuilder var subTiming: some View {
        subSec("Timing")
        HStack(spacing: 14) {
            Button { nudge(-0.5) } label: { HStack(spacing: 8) { Image(systemName: "chevron.left"); Text("Earlier") } }
                .buttonStyle(.lamp(compact: true)).accessibilityLabel("Show subtitles earlier")
                .focused($focus, equals: .sub("earlier"))
            Text(offsetText).font(.system(size: Theme.Size.body, weight: .medium)).frame(maxWidth: .infinity)
            Button { nudge(0.5) } label: { HStack(spacing: 8) { Text("Later"); Image(systemName: "chevron.right") } }
                .buttonStyle(.lamp(compact: true)).accessibilityLabel("Show subtitles later")
                .focused($focus, equals: .sub("later"))
        }
        .padding(.horizontal, 18).padding(.vertical, 10)
    }
    /// offsetText(): "In sync", "0.5s later", "1s earlier".
    var offsetText: String { subOffset == 0 ? "In sync" : subOffset > 0 ? "\(fmtOffset(subOffset))s later" : "\(fmtOffset(-subOffset))s earlier" }
    func fmtOffset(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v) }

    /// The main page's row to land on when the panel opens: the first one that's in use, as the web's 'current'.
    var subMainCurrent: String {
        if pc.audio.count > 1, let t = pc.audio.first(where: \.on) { return "audio:\(t.id)" }
        if !subOn && pc.subTrack < 0 { return "off" }
        if let t = pc.subTracks.first(where: { $0.id == pc.subTrack }) { return "stream:\(t.id)" }
        if subOn && subLang == (model.subPrefs.lang ?? "en") { return "lang" }
        return pc.audio.count > 1 ? "audio:\(pc.audio[0].id)" : "off"
    }
    /// The files page's row to land on: the file in use, else the first file, else Try again, else Back while it searches.
    func subFilesCurrent(_ lang: String) -> String {
        if !subErr.isEmpty { return "retry" }
        guard let list = subFound["\(itemKey)|\(lang)"], let first = list.first else { return "back" }
        if subOn && subLang == lang, list.contains(where: { $0.id == subFileId }) { return "file:\(subFileId)" }
        return "file:\(first.id)"
    }
    /// subsPanelBack(): a list steps back to the main page, onto the row it came from; the main page closes the panel.
    func subsBack() {
        switch subPage {
        case .main: closePanel()
        case .files(let l):
            let from = (model.subPrefs.lang ?? "en") == l ? "lang" : "langs"
            subPage = .main; subErr = ""; setFocus(.sub(from))
        case .langs: subPage = .main; subErr = ""; setFocus(.sub("langs"))
        }
    }

    func subtitle(_ t: String) -> some View {
        // The viewer's own choice of subtitle size (S, M, L): the body, row and page sizes.
        let size: CGFloat = ["s": Theme.Size.body, "l": Theme.Size.page][model.subPrefs.size ?? "m"] ?? Theme.Size.row
        return VStack {
            Spacer()
            Text(Self.styled(t)).font(.system(size: size, weight: .medium)).foregroundStyle(Theme.text).multilineTextAlignment(.center).lineSpacing(size * 0.1)
                .padding(.horizontal, 12).padding(.vertical, 4)
                .background(Theme.bg.opacity(0.62), in: RoundedRectangle(cornerRadius: Lamp.badge))
                .frame(maxWidth: 1536)
                .padding(.bottom, 1080 * 0.09)
        }
        .allowsHitTesting(false)
    }
    /// <i>, <b>, <u> from the file; anything else was dropped when parsing.
    static func styled(_ t: String) -> AttributedString {
        var out = AttributedString()
        var i = false, b = false, u = false
        var rest = Substring(t)
        while !rest.isEmpty {
            if let r = rest.range(of: #"^</?[ibu]>"#, options: .regularExpression) {
                let tag = rest[r]; let on = !tag.hasPrefix("</")
                switch tag.dropFirst(on ? 1 : 2).first { case "i": i = on; case "b": b = on; default: u = on }
                rest = rest[r.upperBound...]; continue
            }
            let next = rest.dropFirst().range(of: #"</?[ibu]>"#, options: .regularExpression)?.lowerBound ?? rest.endIndex
            var piece = AttributedString(String(rest[rest.startIndex..<next]))
            if i { piece.inlinePresentationIntent = (piece.inlinePresentationIntent ?? []).union(.emphasized) }
            if b { piece.inlinePresentationIntent = (piece.inlinePresentationIntent ?? []).union(.stronglyEmphasized) }
            if u { piece.underlineStyle = .single }
            out += piece
            rest = rest[next...]
        }
        return out
    }

    /// nudge(): the panel shows where the timing stands, so it only toasts with the panel shut.
    func nudge(_ d: Double) {
        subOffset = ((subOffset + d) * 10).rounded() / 10
        if panel != .audio { model.toast("Subtitles \(subOffset == 0 ? "in sync" : offsetText)") }
    }

    /// searchSubs(): every file OpenSubtitles has for this title in one language, best first. Kept per title and
    /// language, so going back to the list costs nothing.
    func searchSubs(_ lang: String) async throws -> [Subs.Result] {
        let key = itemKey, k = "\(key)|\(lang)"
        if let l = subFound[k] { return l }
        guard let client = model.subsClient else { throw Subs.Failure.message("Subtitle search isn’t included in this version") }
        guard let (q, _) = await model.subQuery(movie: request.movie, episode: episode) else { throw Subs.Failure.message("Search works for films and episodes") }
        let list = try await client.search(q, lang: lang)
        if key == itemKey { subFound[k] = list }
        return list
    }
    /// loadSubId(): one file fetched and put on screen, its timing back at zero.
    func loadSubId(_ x: Subs.Result, _ lang: String) async throws {
        guard let client = model.subsClient else { throw Subs.Failure.message("Subtitle search isn’t included in this version") }
        let key = itemKey
        let c = try await client.file(x.id)
        guard key == itemKey else { return }
        cues = c; subLang = lang; subFileId = x.id; subOffset = 0; subOn = true
        pc.setSub(-1)
        // With the panel open the list itself shows what is on.
        if panel != .audio { model.toast("Subtitles on: \(Subs.langName(lang))", .ok) }
    }
    /// fetchSubs(): the best match for this title in one language, turned on: the first of the top three that loads.
    /// The other files stay one press away in the panel, for when the first is wrong or out of step.
    @discardableResult
    func fetchSubs(_ lang: String) async -> Bool {
        model.setSubPrefs { $0.lang = lang }
        let name = Subs.langName(lang), key = itemKey
        func fail(_ msg: String) -> Bool { subErr = msg; if panel != .audio { model.toast(msg, .error) }; return false }
        guard model.subsClient != nil else { return fail("Subtitle search isn’t included in this version") }
        if panel != .audio { model.toast("Getting \(name) subtitles…") }
        let list: [Subs.Result]
        do { list = try await searchSubs(lang) } catch {
            guard key == itemKey else { return false }
            return fail((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
        guard key == itemKey else { return false }
        if list.isEmpty { return fail("No \(name) subtitles for this one yet") }
        for x in list.prefix(3) where !subBad.contains(x.id) {
            do { try await loadSubId(x, lang); return true } catch { subBad.insert(x.id) }
            if key != itemKey { return false }
        }
        return fail("Couldn't load \(name) subtitles")
    }
    /// openSubFiles(): the files page for one language. It becomes the profile's language; its files are found, and
    /// if nothing in that language is on yet, the best one is turned on.
    func openSubFiles(_ lang: String) {
        model.setSubPrefs { $0.lang = lang }
        subPage = .files(lang); subErr = ""
        let key = itemKey, found = subFound["\(key)|\(lang)"] != nil
        setFocus(.sub(subFilesCurrent(lang)))
        if subOn && subLang == lang && found { return }
        Task {
            await fetchSubs(lang)
            // Still on this page: land on the file that's now in use (or on Try again).
            if key == itemKey, panel == .audio, subPage == .files(lang) { setFocus(.sub(subFilesCurrent(lang))) }
        }
    }
    /// useSubFile(): another file from the list, loaded in place. The remote stays on its row.
    func useSubFile(_ x: Subs.Result, _ lang: String) {
        guard subBusy == 0 else { return }
        subBusy = x.id; subBad.remove(x.id)
        Task {
            do { try await loadSubId(x, lang) } catch { subBad.insert(x.id) }
            subBusy = 0
        }
    }
    /// A new title: subtitles turn on by themselves if the profile asked for that (and say so, outside the panel).
    func autoSubs() {
        let p = model.subPrefs, key = itemKey
        guard p.auto ?? false, model.subsClient != nil, autoFor != key else { return }
        autoFor = key
        let lang = p.lang ?? "en"
        Task {
            guard let list = try? await searchSubs(lang), let first = list.first, key == itemKey else { return }
            try? await loadSubId(first, lang)
        }
    }

    func errorView(_ msg: String) -> some View {
        VStack(spacing: 24) {
            Text(msg).font(.system(size: Theme.Size.body)).multilineTextAlignment(.center).frame(maxWidth: 1000)
            Button("Back") { dismiss() }.buttonStyle(.lamp(.primary)).focused($focus, equals: .error)
        }
        .padding(60)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.sheet))
    }
}

struct ProgressBar: View {
    var value: Double
    var body: some View {
        let _ = Perf.hit("ProgressBar") // PERF
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.text.opacity(0.25))
                Capsule().fill(Theme.accent).frame(width: g.size.width * min(1, max(0, value)))
            }
        }
        .frame(height: 8)
    }
}

/// A focusable area with no visible focus effect (the remote's catch-all while the controls rest).
struct NoChrome: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}
