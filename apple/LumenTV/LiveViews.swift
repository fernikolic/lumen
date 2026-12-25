import SwiftUI
import TVVLCKit
import LumenCore

/// Live TV: rail of countries and categories on the left, channels or the guide on the right.
struct LiveView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var router: Router
    @ObservedObject var live: LiveModel
    @State private var guide = false
    @State private var filter = ""
    /// The guide's own filter and its Now button (renderGuide in app.js).
    @State private var guideFilter = ""
    @State private var guideNow = 0
    /// The channel the preview describes. An object of its own, which this view doesn't watch: moving the remote
    /// redraws the preview, and the list is left alone.
    @State private var pick = LivePick()

    var sel: String? { router.liveGroup }

    var list: [Channel] {
        switch sel {
        case "@fav": return live.favorites
        case "@sports": return live.sports.liveChannels
        case let g? where g.hasPrefix("@reg:"): return LiveRules.collapseVariants(live.regionList(String(g.dropFirst(5))))
        case let g?: return LiveRules.collapseVariants(live.groupList(g))
        case nil: return LiveRules.collapseVariants(live.visibleChannels)
        }
    }
    var filtered: [Channel] {
        let t = Catalog.tokens(filter)
        return t.isEmpty ? list : list.filter { c in t.allSatisfy { c.lc.contains($0) } }
    }

    var body: some View {
        let _ = Perf.hit("LiveView") // PERF
        let list = list, filtered = filtered
        Group {
            switch live.state {
            case .idle, .loading: ProgressView("Loading channels…").font(.system(size: Theme.Size.body)).frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed(let m): EmptyState(icon: "exclamationmark.triangle", title: "Couldn't load channels", message: m, action: ("Try again", { live.reset(); live.load() }))
            case .ready:
                HStack(alignment: .top, spacing: 0) {
                    // The rail's ground runs to the screen's edge; its rows start at the gutter.
                    LiveRail(live: live, sel: $router.liveGroup, guide: guide).frame(width: Theme.gutter + 450).focusSection()
                    VStack(alignment: .leading, spacing: 24) {
                        let noGuide = live.isPlaylist && live.guideURL == nil
                        HStack(spacing: 24) {
                            Text("Live TV").font(.lumenSerif(Theme.Size.page))
                            LampTabs(selection: $guide, options: [("Channels", false), ("Guide", true)])
                            if !guide { LampField("Filter", text: $filter).frame(maxWidth: 420) }
                            else if !noGuide {
                                Button { guideNow += 1 } label: { Label("Now", systemImage: "clock") }.buttonStyle(.lamp())
                                // What's left of the line: the placeholder needs more than the 420 it had.
                                LampField("Find a match, show or team", text: $guideFilter).frame(maxWidth: 520)
                            }
                        }
                        if guide {
                            crumb.font(.system(size: Theme.Size.body, weight: .medium)).foregroundStyle(Theme.text2)
                            if noGuide {
                                EmptyState(icon: "calendar", title: "No schedule for this source", message: "This playlist doesn’t link to a guide file. Xtream Codes logins and playlists with an x-tvg-url include one.")
                            } else { GuideView(live: live, rows: Array(list.prefix(400)), query: guideFilter, nowTick: guideNow) }
                        } else if filtered.isEmpty {
                            crumb.font(.system(size: Theme.Size.body, weight: .medium)).foregroundStyle(Theme.text2)
                            empty
                        } else {
                            // Channels: a list, one channel a line, and beside it the channel that has focus, described
                            // (layoutGrid's list mode and channelPreview in app.js).
                            HStack(alignment: .top, spacing: 40) {
                                VStack(alignment: .leading, spacing: 18) {
                                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                                        crumb.font(.system(size: Theme.Size.body, weight: .medium)).foregroundStyle(Theme.text2)
                                        Text(Catalog.number(filtered.count)).font(.system(size: Theme.Size.caption).monospacedDigit()).foregroundStyle(Theme.faint)
                                    }
                                    // A new list (another category, a filter) starts at its top.
                                    ChannelList(live: live, channels: filtered, pick: pick).id((sel ?? "@all") + "|" + filter)
                                }
                                ChannelPreview(live: live, pick: pick, first: filtered.first).frame(width: Lamp.livePreview, alignment: .topLeading)
                            }
                        }
                    }
                    .padding(.leading, 40).padding(.trailing, Theme.gutter).padding(.top, 20)
                }
                // The gutter is the page's margin on both sides (the safe area on top of it made the right one 160).
                .ignoresSafeArea(edges: .horizontal)
            }
        }
        .onAppear { live.load(); settle() }
        .onChange(of: router.liveGroup) { _, _ in filter = "" }
        .onChange(of: router.liveDefault) { _, _ in settle() }
        .onChange(of: live.state) { _, _ in settle() }
    }

    /// Opened from the tab bar for the first time in this session: Favorites when this profile has any on this
    /// source, else All channels. After that Live TV stays on whatever was picked last.
    func settle() {
        guard router.liveDefault, live.state == .ready else { return }
        router.liveGroup = live.favorites.isEmpty ? nil : "@fav"
        router.liveDefault = false; router.liveSettled = true
    }

    /// What the grid is showing. The star, the live dot and the chevron are symbols; a country keeps its flag.
    @ViewBuilder var crumb: some View {
        switch sel {
        case nil: Text("All channels")
        case "@fav": Label("Favorites", systemImage: "star.fill")
        case "@sports": HStack(spacing: 12) { LiveDot(); Text("Live sports now") }
        case let g? where g.hasPrefix("@reg:"): let n = String(g.dropFirst(5)); Text([Regions.flag(n), n].filter { !$0.isEmpty }.joined(separator: " "))
        case let g?:
            let r = Regions.regionOf(g)
            HStack(spacing: 12) {
                Text([Regions.flag(r.region), r.region].filter { !$0.isEmpty }.joined(separator: " "))
                if !(r.label == "Channels" || r.label == r.region || r.label.isEmpty) {
                    Image(systemName: "chevron.right").font(.system(size: Theme.Size.caption, weight: .medium)).foregroundStyle(Theme.faint)
                    Text(r.label)
                }
            }
        }
    }
    @ViewBuilder var empty: some View {
        if !filter.isEmpty { EmptyState(icon: "magnifyingglass", title: "No matches", message: "Nothing matches “\(filter)”.") }
        else if sel == "@fav" { EmptyState(icon: "star", title: "No favorites yet", message: "Long-press a channel or use the star while watching to add one.") }
        else if sel == "@sports" { EmptyState(icon: "clock", title: "No live sports right now", message: live.guideState == .ready ? "Nothing on in the categories you show. Matches appear here as they start." : "Reading your provider’s guide. This can take a minute the first time.") }
        else { EmptyState(icon: "tv", title: "No channels", message: "This source has no channels.") }
    }
}

/// The channel Live TV's preview describes: the line that has focus.
@MainActor
final class LivePick: ObservableObject {
    @Published var channel: Channel?
}

/// Live TV's channels as a list (.vgrid.as-list in tv.css): one channel a line, ten or so to a screen. Only the
/// lines around the one with focus exist, as plain views with room kept for the rest, so presses made faster than
/// the screen redraws each find a real line (a lazy stack hands those to stand-ins and drops presses).
struct ChannelList: View {
    @ObservedObject var live: LiveModel
    let channels: [Channel]
    let pick: LivePick
    /// The line with focus (the first, before the remote has been here).
    @State private var at = 0
    /// How many lines either side of it are kept.
    static let reach = 14
    var body: some View {
        let _ = Perf.hit("ChannelList") // PERF
        let pitch = Lamp.line + Lamp.lineGap
        let lo = max(0, at - Self.reach), hi = min(channels.count - 1, at + Self.reach)
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: Lamp.lineGap) {
                if lo > 0 { Color.clear.frame(height: CGFloat(lo) * pitch - Lamp.lineGap) }
                ForEach(Array(channels[lo...hi].enumerated()), id: \.element.key) { i, c in
                    ChannelLine(live: live, channel: c, zap: channels) { at = lo + i; pick.channel = c }
                }
                if hi < channels.count - 1 { Color.clear.frame(height: CGFloat(channels.count - 1 - hi) * pitch - Lamp.lineGap) }
            }
            // Room for the lit line to lift at the edges without being cut by the scroll view.
            .padding(.horizontal, 20).padding(.top, 6).padding(.bottom, 40)
        }
        .padding(.horizontal, -20)
        .focusSection()
    }
}

/// One line of the list: the logo on its plate, the channel's name, and under it what's on now with the time
/// left at the line's end. With focus it's a lit row: ivory, dark type all through, the plate as it was. A
/// favorite keeps its star in the long-press menu only.
struct ChannelLine: View {
    @EnvironmentObject var router: Router
    @ObservedObject var live: LiveModel
    let channel: Channel
    var zap: [Channel]
    let landed: () -> Void
    var body: some View {
        EPGReader(box: live.box(channel)) {
            let nn = live.nowNext(channel)
            Button { router.watch(channel, zap: zap) } label: {
                HStack(spacing: 24) {
                    ChannelCard(channel: channel).frame(width: Lamp.linePlate.width, height: Lamp.linePlate.height).clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(LiveRules.cleanName(channel.name)).font(.system(size: Theme.Size.body, weight: .bold)).lineLimit(1)
                        if let c = nn.cur {
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Text(c.title).lineLimit(1)
                                Spacer(minLength: 0)
                                Text(LiveRules.leftText(c.end.timeIntervalSinceNow)).monospacedDigit().lineLimit(1).fixedSize().layoutPriority(1)
                            }
                            .font(.system(size: Theme.Size.caption)).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.trailing, 15)
                .frame(height: Lamp.linePlate.height)
            }
            .buttonStyle(LitRow(padH: 6, padV: (Lamp.line - Lamp.linePlate.height) / 2))
            .onFocus(landed)
            .returnsFocus() // the player hands focus back here when it closes
            .accessibilityLabel(LiveRules.cleanName(channel.name)).accessibilityValue(nn.cur.map { "\($0.title), \(LiveRules.leftText($0.end.timeIntervalSinceNow))" } ?? "")
            .contextMenu { ChannelMenu(live: live, channel: channel, zap: zap) }
        }
    }
}

/// The preview beside the list (channelPreview in app.js): the channel's logo on its plate, large; then Live, when
/// the programme runs and how long is left; its title; the amber bar; what it is about; what is next. With no
/// listings: where the channel is filed, and its name. It starts on the list's first channel, then follows focus,
/// and fills in when listings arrive for that channel.
struct ChannelPreview: View {
    @ObservedObject var live: LiveModel
    @ObservedObject var pick: LivePick
    let first: Channel?
    var body: some View {
        let _ = Perf.hit("ChannelPreview") // PERF
        if let c = pick.channel ?? first {
            EPGReader(box: live.box(c)) {
                TimelineView(.periodic(from: .now, by: 30)) { t in content(c, t.date) }
            }
            .id(c.key)
        }
    }
    func content(_ c: Channel, _ now: Date) -> some View {
        let nn = live.nowNext(c)
        let cur = nn.cur
        let w = Lamp.livePreview
        return VStack(alignment: .leading, spacing: 0) {
            ChannelCard(channel: c).frame(width: w, height: (w * 9 / 16).rounded()).clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile))
            HStack(spacing: 12) {
                if let cur {
                    // Red is live's alone: the pill, as in the player.
                    Text("Live").fontWeight(.bold).foregroundStyle(Theme.text).padding(.horizontal, 12).padding(.vertical, 3).background(Theme.live, in: RoundedRectangle(cornerRadius: Lamp.badge))
                    Text("\(Sports.clock(cur.start)) – \(Sports.clock(cur.end))")
                    Text("·").foregroundStyle(Theme.faint)
                    Text(LiveRules.leftText(cur.end.timeIntervalSince(now)))
                } else {
                    Text(c.group.isEmpty ? "" : Regions.groupLabel(c.group)).lineLimit(1)
                }
            }
            .font(.system(size: Theme.Size.caption, weight: .medium).monospacedDigit()).foregroundStyle(Theme.text2).padding(.top, 27)
            Text(cur?.title ?? LiveRules.cleanName(c.name)).font(.system(size: Theme.Size.row, weight: .bold)).lineLimit(2).multilineTextAlignment(.leading).padding(.top, 15)
            if let cur {
                ProgressBar(value: now.timeIntervalSince(cur.start) / max(1, cur.end.timeIntervalSince(cur.start))).frame(height: 5).padding(.top, 21)
                if !cur.desc.isEmpty {
                    Text(cur.desc).font(.system(size: Theme.Size.caption)).foregroundStyle(Theme.text2).lineSpacing(6).lineLimit(5).multilineTextAlignment(.leading).padding(.top, 21)
                }
            }
            if let next = nn.next, next != cur {
                Text("Next: \(next.title) at \(Sports.clock(next.start))").font(.system(size: Theme.Size.caption)).foregroundStyle(Theme.muted).lineLimit(2).multilineTextAlignment(.leading).padding(.top, 21)
            }
        }
        .frame(width: w, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct LiveRail: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var live: LiveModel
    @Binding var sel: String?
    /// In the guide a country heading only opens and closes; on Channels it's a place to go.
    var guide = false
    @State private var open: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "lumen:railOpen") ?? [])

    var body: some View {
        let _ = Perf.hit("LiveRail") // PERF
        let hidden = live.hiddenSet
        let regions = Regions.catalog(live.counts(live.groups)).compactMap { r -> Regions.Region? in
            var x = r; x.groups = r.groups.filter { !hidden.contains($0.name) }; return x.groups.isEmpty ? nil : x
        }
        ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: 6) {
                item("All channels", count: live.visibleChannels.count, icon: "square.grid.2x2", on: sel == nil) { sel = nil }
                if !live.favorites.isEmpty { item("Favorites", count: live.favorites.count, icon: "star.fill", on: sel == "@fav") { sel = "@fav" } }
                let sportN = live.sports.liveChannels.count
                if sportN > 0 { item("Live sports", count: sportN, dot: true, on: sel == "@sports") { sel = "@sports" } }
                Text("Countries and categories").font(.system(size: Theme.Size.caption, weight: .medium)).foregroundStyle(Theme.faint).padding(.top, 20).padding(.leading, 18)
                ForEach(regions) { r in
                    if r.groups.count == 1, let g = r.groups.first {
                        item(g.label == "Channels" || g.label == r.name ? r.name : "\(r.name) · \(g.label)", count: g.count, flag: r.flag, on: sel == g.name) { sel = g.name }
                    } else {
                        let isOpen = open.contains(r.name) || r.groups.contains { $0.name == sel }
                        let place = "@reg:" + r.name
                        item(r.name, count: r.groups.reduce(0) { $0 + $1.count }, flag: r.flag, chevron: isOpen ? "chevron.up" : "chevron.down", on: sel == place) {
                            // A country is a place to go: the first press opens it and shows every channel it has;
                            // pressing it again folds its categories away and keeps the selection ([data-rgt] in categories.js).
                            if !guide && sel != place { open.insert(r.name); sel = place }
                            else if open.contains(r.name) { open.remove(r.name) } else { open.insert(r.name) }
                            UserDefaults.standard.set(Array(open), forKey: "lumen:railOpen")
                        }
                        if isOpen { ForEach(r.groups, id: \.name) { g in item(g.label, count: g.count, indent: true, on: sel == g.name) { sel = g.name } } }
                    }
                }
            }
            .padding(.vertical, 30).padding(.leading, Theme.gutter).padding(.trailing, 20)
        }
        .background(Theme.surface.ignoresSafeArea(edges: .bottom))
    }

    func item(_ label: String, count: Int, icon: String? = nil, dot: Bool = false, flag: String = "", chevron: String? = nil, indent: Bool = false, on: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(spacing: 14) {
                if dot { LiveDot().frame(width: 38) }
                else if let icon { Image(systemName: icon).frame(width: 38) }
                // A country shows its flag; a group that has none shows the TV symbol.
                else if !indent { if flag.isEmpty { Image(systemName: "tv").frame(width: 38) } else { Text(flag).frame(width: 38) } }
                // Two lines when the name needs them: at this size a long category would be cut short.
                Text(label).lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Text(Catalog.number(count)).font(.system(size: Theme.Size.caption)).foregroundStyle(.secondary)
                if let chevron { Image(systemName: chevron).font(.system(size: Theme.Size.caption)).accessibilityHidden(true) }
            }
            .font(.system(size: Theme.Size.body, weight: on ? .bold : .regular))
            .padding(.leading, indent ? 52 : 0)
        }
        .buttonStyle(LitRow(on: on))
    }
}

/// The guide: 6 points a minute, 8 hours from the last half hour.
struct GuideView: View {
    @EnvironmentObject var router: Router
    @ObservedObject var live: LiveModel
    let rows: [Channel]
    /// "Find a match, show or team", and how often Now was pressed (renderGuide in app.js).
    var query = ""
    var nowTick = 0
    let t0: Date = {
        let now = Date().addingTimeInterval(-1800)
        var c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: now)
        c.minute = (c.minute ?? 0) < 30 ? 0 : 30
        return Calendar.current.date(from: c) ?? now
    }()
    let px: CGFloat = 6
    func x(_ t: Date) -> CGFloat { CGFloat(t.timeIntervalSince(t0) / 60) * px }
    var end: Date { t0.addingTimeInterval(8 * 3600) }
    /// The channel whose row last came on screen. The timeline's stack sits in a sideways scroll view, which has
    /// no top or bottom to be lazy against, so it built every row (and asked for every channel's guide) at once.
    /// The channel column is lazy; its rows say where the screen is, and only the timeline rows around there are built.
    @State private var anchor: String?
    /// The channels the filter keeps; nil when there's no filter.
    @State private var hits: Set<String>?
    /// What the preview strip shows. An object of its own, which this view doesn't watch: moving the remote redraws
    /// the strip, and the grid is left alone.
    @State private var pick = GuidePick()
    /// The channel column: a row's 300 and the lit row's padding either side.
    let side: CGFloat = 336

    func window(_ shown: [Channel]) -> ClosedRange<Int> {
        let a = anchor.flatMap { k in shown.firstIndex { $0.key == k } } ?? 3
        return max(0, a - 12)...(a + 12)
    }

    var body: some View {
        let _ = Perf.hit("GuideView") // PERF
        let q = Catalog.norm(query.trimmingCharacters(in: .whitespaces))
        let shown = hits.map { h in rows.filter { h.contains($0.key) } } ?? rows
        let win = window(shown)
        Group {
            if shown.isEmpty && !q.isEmpty {
                EmptyState(icon: "magnifyingglass", title: "No matches", message: "Nothing matches “\(query)”.")
            } else {
              VStack(alignment: .leading, spacing: 20) {
                GuidePreview(live: live, pick: pick)
                ScrollView(.vertical) {
                    HStack(alignment: .top, spacing: 16) {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            Text("Today").font(.system(size: Theme.Size.caption, weight: .medium)).foregroundStyle(Theme.faint).frame(height: 40)
                            ForEach(Array(shown.enumerated()), id: \.element.id) { i, c in
                                Button { router.watch(c, zap: shown) } label: {
                                    HStack(spacing: 12) { ChannelCard(channel: c).frame(width: 110, height: 62).clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile)); Text(LiveRules.cleanName(c.name)).font(.system(size: Theme.Size.caption, weight: .medium)).lineLimit(2) }
                                        .frame(width: 300, height: 80, alignment: .leading)
                                }
                                .buttonStyle(LitRow())
                                .returnsFocus()
                                // On a channel the preview shows what it has on now (guidePreviewFrom in app.js).
                                .onFocus { if let n = LiveRules.nowNext(live.epg[c.key] ?? []).cur { pick.set(c, n.start) } }
                                .onAppear { if max(0, i - 3) < win.lowerBound || i + 3 > win.upperBound { anchor = c.key } }
                            }
                        }
                        // As wide as its rows. A lazy stack takes all the width it's offered, and it shared the screen
                        // with the timeline half and half: the timeline started a third of the screen away.
                        .frame(width: side, alignment: .leading)
                        ScrollViewReader { proxy in
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyVStack(alignment: .leading, spacing: 10) {
                                    ZStack(alignment: .topLeading) {
                                        HStack(spacing: 0) {
                                            ForEach(0..<16, id: \.self) { i in
                                                Text(t0.addingTimeInterval(Double(i) * 1800).formatted(date: .omitted, time: .shortened)).font(.system(size: Theme.Size.caption)).foregroundStyle(Theme.muted).frame(width: 30 * px, alignment: .leading)
                                                    .id("slot\(i)")
                                            }
                                        }
                                        // Where the timeline opens: half an hour before now.
                                        Color.clear.frame(width: 1, height: 1).id("open").padding(.leading, max(0, x(Date().addingTimeInterval(-1800))))
                                    }
                                    .frame(height: 40)
                                    ForEach(Array(shown.enumerated()), id: \.element.id) { i, c in
                                        if win.contains(i) { line(c, shown, q) } else { Color.clear.frame(width: 10, height: 104) }
                                    }
                                }
                                .overlay(alignment: .topLeading) { Rectangle().fill(Theme.live).frame(width: 3).offset(x: x(Date())) }
                            }
                            // Now (guideNow): the half hour that's on goes back to the left edge.
                            .onChange(of: nowTick) { _, _ in
                                let slot = min(15, max(0, Int(Date().timeIntervalSince(t0) / 1800)))
                                withAnimation(Theme.Motion.ease(Theme.Motion.panel)) { proxy.scrollTo("slot\(slot)", anchor: .leading) }
                            }
                            // On open the left edge is half an hour before now (the timeline itself starts at the
                            // half hour before that, so up to 30 minutes more sat on screen as past).
                            .onAppear {
                                proxy.scrollTo("open", anchor: .leading)
                                DispatchQueue.main.async { proxy.scrollTo("open", anchor: .leading) }
                            }
                        }
                    }
                }
              }
            }
        }
        .task(id: "\(q)|\(rows.count)|\(rows.first?.key ?? "")") { await filter(q) }
        .onAppear { seed() }
        // Another list (a country, a category): the preview starts over, as renderGuide() clears guide.pv.
        .onChange(of: "\(rows.count)|\(rows.first?.key ?? "")") { _, _ in pick.clear(); seed() }
    }

    /// The preview starts on the first channel with something on now; rows call this again as their listings arrive.
    func seed() {
        guard pick.at == nil else { return }
        for c in rows.prefix(60) {
            if let n = LiveRules.nowNext(live.epg[c.key] ?? []).cur { pick.set(c, n.start); return }
        }
    }

    /// One channel's programmes along the timeline.
    func line(_ c: Channel, _ shown: [Channel], _ q: String) -> some View {
        EPGReader(box: live.box(c)) {
            let items = (live.epg[c.key] ?? []).filter { $0.end > t0 && $0.start < end }
            ZStack(alignment: .leading) {
                Color.clear.frame(width: x(end), height: 104)
                if items.isEmpty { Text("No listings").font(.system(size: Theme.Size.caption)).foregroundStyle(Theme.faint).padding(.leading, 20) }
                ForEach(items, id: \.self) { e in
                    let l = max(0, x(e.start)), r = min(x(end), x(e.end))
                    Button { router.watch(c, zap: shown) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(e.title).font(.system(size: Theme.Size.caption, weight: .medium)).lineLimit(1)
                            Text("\(e.start.formatted(date: .omitted, time: .shortened)) – \(e.end.formatted(date: .omitted, time: .shortened))").font(.system(size: Theme.Size.caption)).foregroundStyle(.secondary).lineLimit(1)
                        }
                        .frame(width: max(24, r - l - 6) - 24, height: 74, alignment: .leading)
                    }
                    .buttonStyle(GuideCell(live: e.start <= Date() && e.end > Date(), past: e.end <= Date(), hit: !q.isEmpty && Catalog.norm(e.title).contains(q)))
                    .returnsFocus()
                    .onFocus { pick.set(c, e.start) }
                    .offset(x: l)
                }
            }
            .onAppear { live.queue(c); seed() }
            .onChange(of: items.isEmpty) { _, _ in seed() }
        }
    }

    /// applyGuideFilter(): the rows whose channel, or a programme in the window, has the text. Searching needs
    /// every row's listings, so they're all asked for, and the rows are looked at again as they arrive.
    func filter(_ q: String) async {
        guard !q.isEmpty else { if hits != nil { hits = nil; anchor = nil }; return }
        try? await Task.sleep(nanoseconds: 180_000_000)
        if Task.isCancelled { return }
        for c in rows { live.queue(c) }
        let lo = t0, hi = end
        for _ in 0..<12 {
            let data = rows.map { c in (c.key, c.name, (live.epg[c.key] ?? []).filter { $0.end > lo && $0.start < hi }.map(\.title)) }
            let keep = await Task.detached(priority: .userInitiated) {
                Set(data.filter { r in Catalog.norm(r.1).contains(q) || r.2.contains { Catalog.norm($0).contains(q) } }.map(\.0))
            }.value
            if Task.isCancelled { return }
            if keep != hits {
                hits = keep
                if let a = anchor, !keep.contains(a) { anchor = nil }
            }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if Task.isCancelled { return }
        }
    }
}

/// What the guide's preview is on: a channel and the start of one of its programmes (guide.pv in app.js).
final class GuidePick: ObservableObject {
    struct At { let channel: Channel; let start: Date }
    @Published private(set) var at: At?
    func set(_ c: Channel, _ start: Date) { if at?.channel.key != c.key || at?.start != start { at = At(channel: c, start: start) } }
    func clear() { if at != nil { at = nil } }
}

/// guidePreview(): the strip above the guide for the programme the remote is on. The Live pill while it's on, the
/// channel, when it runs and how long is left, then the title and two lines of what it's about. It keeps its
/// height when there's nothing to say, so the grid under it never jumps.
struct GuidePreview: View {
    let live: LiveModel
    @ObservedObject var pick: GuidePick
    var body: some View {
        let _ = Perf.hit("GuidePreview") // PERF
        Group {
            if let at = pick.at {
                // The channel's listings can arrive or change under it, and the time left moves on by the minute.
                EPGReader(box: live.box(at.channel)) {
                    TimelineView(.periodic(from: .now, by: 60)) { t in strip(at, now: t.date) }
                }
            } else { Color.clear }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: Lamp.preview, alignment: .topLeading)
    }

    @ViewBuilder func strip(_ at: GuidePick.At, now: Date) -> some View {
        let c = at.channel
        if let e = (live.epg[c.key] ?? []).first(where: { $0.start == at.start }) {
            let on = e.start <= now && e.end > now
            let when = on ? LiveRules.leftText(e.end.timeIntervalSince(now)) : e.end <= now ? "Ended" : "Starts in " + LiveRules.leftText(e.start.timeIntervalSince(now)).replacingOccurrences(of: " left", with: "")
            let day = Calendar.current.isDate(e.start, inSameDayAs: now) ? "" : e.start.formatted(.dateTime.weekday(.wide)) + " "
            HStack(alignment: .top, spacing: 26) {
                ChannelCard(channel: c).frame(width: 224, height: 126).clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile)).id(c.key)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 12) {
                        // Red is live's alone: the pill, as in the player.
                        if on { Text("Live").fontWeight(.bold).foregroundStyle(Theme.text).padding(.horizontal, 10).padding(.vertical, 3).background(Theme.live, in: RoundedRectangle(cornerRadius: Lamp.badge)) }
                        Text(LiveRules.cleanName(c.name)).fontWeight(.bold).foregroundStyle(Theme.text)
                        Circle().fill(Theme.line3).frame(width: 6, height: 6)
                        Text("\(day)\(e.start.formatted(date: .omitted, time: .shortened)) – \(e.end.formatted(date: .omitted, time: .shortened))")
                        Circle().fill(Theme.line3).frame(width: 6, height: 6)
                        Text(when)
                    }
                    .font(.system(size: Theme.Size.caption, weight: .medium).monospacedDigit()).foregroundStyle(Theme.text2).lineLimit(1)
                    Text(e.title).font(.system(size: Theme.Size.row, weight: .bold)).lineLimit(1)
                    if !e.desc.isEmpty { Text(e.desc).font(.system(size: Theme.Size.caption)).foregroundStyle(Theme.text2).lineLimit(2).frame(maxWidth: 1000, alignment: .leading) }
                }
            }
            .accessibilityElement(children: .combine)
        }
    }
}

struct GuideCell: ButtonStyle {
    var live: Bool
    var past: Bool
    /// The guide's filter found this programme (.g-prog.hit).
    var hit = false
    func makeBody(configuration: Configuration) -> some View { CellBody(configuration: configuration, live: live, past: past, hit: hit) }
    struct CellBody: View {
        let configuration: Configuration
        var live: Bool
        var past: Bool
        var hit = false
        @Environment(\.isFocused) var focused
        var body: some View {
        let _ = Perf.hit("CellBody") // PERF
            // A lit row with the guide's own states: on now sits on surface2 (the now line marks it in red),
            // a filter hit takes an ivory edge, what's over is faint. Focus is the ivory fill with ink text.
            // The times under a title ask for `.secondary`: on the ivory fill that is the ink at Lamp.quietInk, as in a lit row.
            let ink = focused ? Theme.accentInk : past && !hit ? Theme.faint : Theme.text
            configuration.label.padding(.horizontal, 12).padding(.vertical, 8)
                .foregroundStyle(AnyShapeStyle(ink), focused ? AnyShapeStyle(Theme.accentInk.opacity(Lamp.quietInk)) : AnyShapeStyle(ink.secondary))
                .background(RoundedRectangle(cornerRadius: Theme.Radius.tile).fill(focused ? Theme.text : live || hit ? Theme.surface2 : Theme.surface))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.tile).stroke(!focused && hit ? Theme.text : .clear, lineWidth: 2))
                .animation(Theme.Motion.ease(Theme.Motion.focus), value: focused)
        }
    }
}

// MARK: live player

/// Watching a channel: ↑/↓ change channel, ←/→ move along the strip, click tunes the strip's pick or goes into
/// the controls (the favorite star), Menu steps back and stops. Tries the preferred format, then the other, then
/// the channel's other versions (15 s each), like play() in app.js. A stream that drops while playing is opened
/// again, three times at most (the recoveries in startEngine), before the message with Retry.
struct LivePlayerView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var router: Router
    /// Leave the player: the router drops it and hands focus back to what started it.
    private func dismiss() { router.playing = nil }
    @ObservedObject var live: LiveModel
    @State var channel: Channel
    let zap: [Channel]
    @StateObject private var pc = PlayerController()
    @State private var chrome = true
    /// The remote is on the banner's star (TV.controls in tv.js): the banner stays up until Menu.
    @State private var inControls = false
    @State private var strip = 0
    @State private var error: String?
    @State private var token = UUID()
    @State private var hideTask: Task<Void, Never>?
    @State private var tuneTask: Task<Void, Never>?
    /// The address on screen once it has started, and how often it was opened again after dropping.
    @State private var nowPlaying: URL?
    @State private var recoveries = 0
    @FocusState private var focus: Spot?
    @State private var rescued = Date.distantPast
    @Environment(\.accessibilityReduceMotion) private var still
    /// The picture catches the remote. The star and Retry sit inside its focus area, where the arrows can't
    /// reach them, so focus is handed to them: Select on the picture for the star, a failed channel for Retry.
    enum Spot: Hashable { case surface, star, retry }

    var list: [Channel] { zap.isEmpty ? live.groupList(channel.group) : zap }

    var body: some View {
        let _ = Perf.hit("LivePlayerView") // PERF
        ZStack(alignment: .bottomLeading) {
            VLCSurface(player: pc.player).ignoresSafeArea()
            Button { select() } label: { Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity) }.buttonStyle(NoChrome())
                .focused($focus, equals: .surface)
                .disabled(inControls)
            // The web's scrim runs the full height of the picture, so it's a layer of its own: under the banner,
            // and under the spinner and the message too, which it would otherwise dim.
            if chrome { Scrim.player.ignoresSafeArea().allowsHitTesting(false).transition(.opacity) }
            if pc.buffering && error == nil { VStack(spacing: 20) { ProgressView().scaleEffect(1.6); Text(channel.name).foregroundStyle(Theme.text2) }.frame(maxWidth: .infinity, maxHeight: .infinity) }
            if let error {
                VStack(spacing: 20) {
                    Text("Couldn't play \(channel.name)").font(.system(size: Theme.Size.row, weight: .bold))
                    Text(error).foregroundStyle(Theme.text2).multilineTextAlignment(.center).frame(maxWidth: 1000)
                    Button("Retry") { tune(channel) }.buttonStyle(.lamp(.primary)).focused($focus, equals: .retry)
                }
                .padding(50).background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.sheet)).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if chrome { banner.transition(.opacity) }
        }
        .background(Color.black)
        .onMoveCommand { d in
            guard !inControls else { return }
            switch d {
            case .up: zapBy(-1)
            case .down: zapBy(1)
            case .left: strip = max(0, strip - 1); poke()
            case .right: strip = min(list.count - 1, strip + 1); poke()
            default: break
            }
        }
        .onPlayPauseCommand {
            // A team alert on screen: Play/Pause watches that match, as it does outside the player.
            if let m = live.teamAlert { live.teamAlert = nil; inControls = false; strip = list.firstIndex(of: m.ch) ?? strip; tune(m.ch) } else { pc.toggle(); poke() }
        }
        .onExitCommand {
            if inControls { inControls = false; poke(); aim() }
            else if chrome { chrome = false } else { pc.stop(); dismiss() }
        }
        .onAppear { strip = list.firstIndex(of: channel) ?? 0; tune(channel); aim() }
        .onDisappear { pc.stop(); hideTask?.cancel(); tuneTask?.cancel() }
        .onChange(of: pc.playing) { _, p in if p { error = nil } }
        .onChange(of: pc.ended) { _, e in if e { dropped("This stream could not be played") } }
        .onChange(of: pc.error) { _, e in if let e { dropped(e) } }
        .onChange(of: error) { _, e in if e != nil { inControls = false }; aim() }
        .onChange(of: strip) { _, _ in aim() }
        // Never leave the remote with nothing to act on (at most twice a second).
        .onChange(of: focus) { _, f in if f == nil, Date().timeIntervalSince(rescued) > 0.5 { rescued = Date(); aim() } }
        .animation(Theme.Motion.ease(Theme.Motion.panel), value: chrome)
    }

    /// Where the remote rests: on the star while in the controls, on Retry when this channel failed and the
    /// strip is still on it, else on the picture.
    var rest: Spot {
        if inControls { return .star }
        if error != nil, strip >= list.count || list[strip].key == channel.key { return .retry }
        return .surface
    }
    /// tvOS drops a focus request for a view added or enabled in the same update, so it's asked again.
    func aim() {
        let f = rest
        focus = f
        DispatchQueue.main.async { if focus != f, rest == f { focus = f } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { if focus == nil, rest == f { focus = f } }
    }

    var banner: some View { EPGReader(box: live.box(channel)) { bannerBody } }
    var bannerBody: some View {
        let nn = live.nowNext(channel)
        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Text("Live").font(.system(size: Theme.Size.caption, weight: .bold)).padding(.horizontal, 10).padding(.vertical, 3).background(Theme.live, in: RoundedRectangle(cornerRadius: Lamp.badge))
                if nn.cur != nil { Text(LiveRules.cleanName(channel.name)).foregroundStyle(Theme.text2) }
                Spacer()
                // 78 across, to read from the sofa; at the screen's right edge, so what it says stays inside the screen.
                Button { live.toggleFavorite(channel) } label: { Image(systemName: live.isFavorite(channel) ? "star.fill" : "star").frame(width: Lamp.playerTop, height: Lamp.playerTop) }
                    .buttonStyle(.lamp(round: true))
                    .accessibilityLabel("Favorite").accessibilityValue(live.isFavorite(channel) ? "On" : "Off")
                    .says("Favorite", edge: .trailing)
                    .focused($focus, equals: .star)
            }
            .font(.system(size: Theme.Size.caption))
            Text(nn.cur?.title ?? LiveRules.cleanName(channel.name)).font(.system(size: Theme.Size.page, weight: .bold)).lineLimit(1)
            if let n = nn.next { Text("Up next at \(n.start.formatted(date: .omitted, time: .shortened)) · \(n.title)").foregroundStyle(Theme.text2) }
            else if nn.cur == nil { Text(channel.group).foregroundStyle(Theme.text2) }
            if let c = nn.cur {
                ProgressBar(value: Date().timeIntervalSince(c.start) / c.end.timeIntervalSince(c.start))
                HStack { Text(c.start.formatted(date: .omitted, time: .shortened)); Spacer(); Text(LiveRules.leftText(c.end.timeIntervalSinceNow)); Spacer(); Text(c.end.formatted(date: .omitted, time: .shortened)) }
                    .font(.system(size: Theme.Size.caption).monospacedDigit()).foregroundStyle(Theme.muted)
            }
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 20) {
                        ForEach(Array(list.enumerated()), id: \.element.key) { i, c in
                            VStack(spacing: 6) {
                                // The strip's pick wears the ivory edge of focus; the channel you're on, amber (red is for live alone).
                                ChannelCard(channel: c).frame(width: 200, height: 112).clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile))
                                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.tile).stroke(i == strip ? Theme.text : c.key == channel.key ? Theme.accent : .clear, lineWidth: Theme.Focus.edge))
                                    .scaleEffect(i == strip && !still ? Theme.Focus.scale : 1)
                                Text(LiveRules.cleanName(c.name)).font(.system(size: Theme.Size.caption)).lineLimit(1).frame(width: 200)
                            }
                            .id(i)
                        }
                    }
                    .padding(.vertical, 16)
                }
                .onChange(of: strip) { _, s in withAnimation(Theme.Motion.ease(Theme.Motion.panel)) { proxy.scrollTo(s, anchor: .center) } }
                .onAppear { proxy.scrollTo(strip, anchor: .center) }
            }
        }
        // The safe area is the margin here (the gutter on top of it doubled it).
        .padding(.top, 200)
    }

    func poke() {
        chrome = true
        hideTask?.cancel()
        hideTask = Task { try? await Task.sleep(nanoseconds: 3_200_000_000); if !Task.isCancelled && error == nil && !inControls { chrome = false } }
    }
    /// Select on the picture: the strip's pick if it's another channel, else into the controls (tv.js).
    func select() {
        if strip < list.count, list[strip].key != channel.key { tune(list[strip], debounce: false) }
        else { inControls = true; chrome = true; hideTask?.cancel(); aim() }
    }
    func zapBy(_ d: Int) {
        let l = list
        guard !l.isEmpty else { return }
        let i = l.firstIndex(of: channel).map { ($0 + d + l.count) % l.count } ?? (d > 0 ? 0 : l.count - 1)
        strip = i
        tune(l[i], debounce: true)
    }

    func tune(_ c: Channel, debounce: Bool = false) {
        channel = c; error = nil; live.setLast(c); poke()
        let t = UUID(); token = t
        nowPlaying = nil; recoveries = 0
        tuneTask?.cancel()
        pc.stop()
        tuneTask = Task {
            if debounce { try? await Task.sleep(nanoseconds: 320_000_000) }
            guard !Task.isCancelled, token == t else { return }
            var last = "This stream could not be played"
            for ch in [c] + LiveRules.variants(of: c, in: live.channels).prefix(4) {
                for u in live.attempts(ch) {
                    guard token == t else { return }
                    guard let why = await open(u, t) else { return }
                    last = why
                }
            }
            if token == t { error = live.limitMessage(last) }
        }
    }

    /// Opens one address. nil once it plays (or when another channel took over), else why it didn't:
    /// 15 s to start, or the engine's own error ends the attempt.
    func open(_ u: URL, _ t: UUID) async -> String? {
        if Task.isCancelled { return nil }
        pc.load(u)
        for _ in 0..<60 {
            try? await Task.sleep(nanoseconds: 250_000_000)
            // Another channel took over, or the player closed: nothing more to open.
            if token != t || Task.isCancelled { return nil }
            if pc.playing || pc.time > 0 { nowPlaying = u; return nil }
            if pc.error != nil { break }
        }
        let why = pc.error ?? "Timed out waiting for the stream to start"
        pc.stop()
        return why
    }

    /// The stream stopped after it had been playing (providers drop connections all the time): open it again,
    /// three times at most for one channel, then say so with Retry. It used to freeze on the last frame.
    func dropped(_ why: String) {
        guard let u = nowPlaying, error == nil else { return }
        nowPlaying = nil
        let t = token
        tuneTask?.cancel()
        tuneTask = Task {
            var last = why
            while recoveries < 3 {
                recoveries += 1
                pc.stop()
                guard !Task.isCancelled, token == t else { return }
                guard let w = await open(u, t) else { return }
                last = w
            }
            if token == t { error = live.limitMessage(last) }
        }
    }
}
