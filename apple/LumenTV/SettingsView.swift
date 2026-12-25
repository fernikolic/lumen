import SwiftUI
import LumenCore

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var live: LiveModel
    @State private var tmdbKey = ""
    @State private var tmdbNote = ""
    @State private var editingKey = false
    @State private var addSource = false
    @State private var customize = false
    @State private var customizeTab = 0
    @State private var editProfile = false
    @State private var confirmReset = false
    /// The source Remove was pressed on: it asks first (confirm() in app.js), since removing one means typing the login again.
    @State private var removing: SourceRec?

    var body: some View {
        let _ = Perf.hit("SettingsView") // PERF
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 44) {
                HStack(spacing: 30) {
                    if let p = model.profile { Avatar(name: p.name, hue: p.hue, size: 110) }
                    VStack(alignment: .leading, spacing: 10) {
                        Text(model.profile?.name ?? "").font(.lumenSerif(Theme.Size.page))
                        HStack(spacing: 20) {
                            Button("Edit profile") { editProfile = true }
                            Button(model.db.profiles.count > 1 ? "All profiles" : "Add a profile") { model.showPicker = true }
                        }
                        .buttonStyle(.lamp())
                    }
                }
                section("Source") {
                    ForEach(model.db.house.sources, id: \.id) { s in
                        row(s.name, (s.type ?? "xtream") == "xtream" ? "Xtream Codes" : Demo.isDemo(s) ? Demo.note : "M3U playlist") {
                            if s.id == (model.db.house.active ?? model.db.house.sources.first?.id) {
                                Text(live.account.map { $0.status.isEmpty ? "In use" : $0.status.prefix(1).uppercased() + $0.status.dropFirst() } ?? "In use").foregroundStyle(Theme.ok)
                            } else {
                                Button("Use") { model.use(s.id) }.buttonStyle(.lamp(compact: true))
                                Button { removing = s } label: { Image(systemName: "trash") }.buttonStyle(.lamp(round: true, compact: true, danger: true)).accessibilityLabel("Remove \(s.name)")
                            }
                        }
                    }
                    if model.db.house.sources.isEmpty { Text("No sources yet").foregroundStyle(Theme.muted) }
                    if let a = live.account {
                        row("Subscription", a.expires.map { d in
                            let days = Int(ceil(d.timeIntervalSinceNow / 86400)); let f = DateFormatter(); f.dateFormat = "d MMMM yyyy"
                            return "Until \(f.string(from: d)) · \(days) day\(days == 1 ? "" : "s") left"
                        } ?? "No end date") { EmptyView() }
                        row("Screens", "\(a.active.map(String.init) ?? "?") of \(a.maxConnections.map(String.init) ?? "?") in use") { EmptyView() }
                    }
                    HStack(spacing: 24) {
                        if model.hasSource { Button(model.source != nil ? "Refresh channels and films" : "Refresh channels") { model.refresh() }.buttonStyle(.lamp()) }
                        Button("Add another source") { addSource = true }.buttonStyle(.lamp())
                        if let s = model.rec { Button("Remove \(s.name)", role: .destructive) { removing = s }.buttonStyle(.lamp(danger: true)) }
                    }
                    .confirmationDialog("Remove “\(removing?.name ?? "")”?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
                        Button("Remove", role: .destructive) { if let s = removing { model.removeSource(s.id) }; removing = nil }
                    }
                }
                section("Playback") {
                    row("Stream format", "Lumen tries this first and switches if it fails.") {
                        LampTabs(selection: Binding(get: { model.data.prefs?.format ?? "hls" }, set: { v in model.mutateProfile { var p = $0.prefs ?? Prefs(); p.format = v; $0.prefs = p } }),
                                 options: [("HLS", "hls"), ("MPEG-TS", "ts")], compact: true)
                    }
                    row("Audio language", model.audioLang.isEmpty ? "The stream's default" : AudioLabel.languageName(model.audioLang)) { EmptyView() }
                    row("Skip intro", "Knows \(model.intro.marks.count) show\(model.intro.marks.count == 1 ? "" : "s")") { EmptyView() }
                }
                section("Films and series") {
                    row("TMDB", "Posters, title art, ratings and plots") {
                        Text(model.hasTmdb ? "Connected" : "Not connected").foregroundStyle(model.hasTmdb ? Theme.ok : Theme.muted)
                        Button(model.hasTmdb ? "Change" : "Add key") { editingKey = true }.buttonStyle(.lamp(compact: true))
                    }
                    if editingKey {
                        HStack(spacing: 20) {
                            SecureField("TMDB API key or read access token", text: $tmdbKey).fieldInk().frame(width: 800)
                            Button("Save") { tmdbNote = "Checking…"; Task { tmdbNote = await model.setTmdbKey(tmdbKey); if tmdbNote.hasPrefix("Connected") { editingKey = false } } }.buttonStyle(.lamp(.primary))
                        }
                    }
                    if !tmdbNote.isEmpty { Text(tmdbNote).foregroundStyle(Theme.muted) }
                    // Same words as the web's row: ready when this install carries an OpenSubtitles key, off when it doesn't.
                    let subsOk = model.subsClient != nil
                    row("Subtitles", subsOk ? "Pick a language from the CC button while watching" : "Subtitle search isn’t included in this version") {
                        Text(subsOk ? "Ready" : "Off").foregroundStyle(subsOk ? Theme.ok : Theme.muted)
                    }
                }
                if !live.groups.isEmpty {
                    section("Make it yours") {
                        let hidden = live.hiddenSet, total = live.groups.count, shown = total - live.groups.filter { hidden.contains($0) }.count
                        row("Categories", shown == total ? "All \(Catalog.number(total)) shown" : "\(Catalog.number(shown)) of \(Catalog.number(total)) shown") { Button("Customize") { customizeTab = 0; customize = true }.buttonStyle(.lamp(compact: true)) }
                        row("My teams", (model.data.teams ?? []).isEmpty ? "Follow teams and get a heads-up when they play" : (model.data.teams ?? []).joined(separator: ", ")) { Button("Edit") { customizeTab = 2; customize = true }.buttonStyle(.lamp(compact: true)) }
                    }
                }
                // Same words as the web's Credits. TMDB's terms ask for this notice and its logo, so don't reword the first row,
                // recolour the logo or make it bigger than Lumen's own mark.
                section("Credits") {
                    row("TMDB", "This application uses TMDB and the TMDB APIs but is not endorsed, certified, or otherwise approved by TMDB.") {
                        Image("TMDB").resizable().scaledToFit().frame(width: 170, height: 22).accessibilityLabel("TMDB logo")
                    }
                    row("Logos, crests and lists", "Channel logos from iptv-org, team crests from TheSportsDB, award winners from Wikidata, subtitles from OpenSubtitles.") { EmptyView() }
                }
                section("Reset") {
                    row("Reset Lumen", "Removes sources, profiles, playlists and history from this device.") {
                        Button("Reset", role: .destructive) { confirmReset = true }.buttonStyle(.lamp(compact: true, danger: true))
                    }
                }
            }
            .padding(.horizontal, Theme.gutter).padding(.vertical, 50)
        }
        // The page's margin is the gutter alone (it sat on top of the safe area: 160).
        .ignoresSafeArea(edges: .horizontal)
        .sheet(isPresented: $addSource) { SignInView().lampSheet() }
        .sheet(isPresented: $customize) { CustomizeView(live: live, tab: customizeTab).lampSheet() }
        .sheet(isPresented: $editProfile) { ProfileEditor(profile: model.profile).lampSheet() }
        .confirmationDialog("Reset Lumen? This removes every source, profile, playlist and all history.", isPresented: $confirmReset) {
            Button("Reset Lumen", role: .destructive) { model.reset() }
        }
        .onAppear { live.load() }
    }

    func section<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(title).font(.system(size: Theme.Size.row, weight: .bold))
            c()
        }
        .focusSection()
    }
    func row<C: View>(_ title: String, _ sub: String, @ViewBuilder _ trailing: () -> C) -> some View {
        HStack(spacing: 24) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: Theme.Size.body, weight: .medium))
                Text(sub).font(.system(size: Theme.Size.caption)).foregroundStyle(Theme.muted)
            }
            Spacer()
            trailing()
        }
        .padding(.vertical, 14).padding(.horizontal, 24)
        // A row of the list: it sits on the first surface, and the control at its end is what takes the light.
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.tile))
        // No wider than a line reads well: across the whole screen the label and its control sat a room apart.
        .frame(maxWidth: 1100, alignment: .leading)
    }
}

/// Customize: your countries, single categories, and what Home shows.
struct CustomizeView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var live: LiveModel
    @State var tab = 0
    @State private var teamQuery = ""

    var body: some View {
        let _ = Perf.hit("CustomizeView") // PERF
        VStack(alignment: .leading, spacing: 24) {
            Text("Customize").font(.lumenSerif(Theme.Size.page))
            Text("Only for \(model.profile?.name ?? "this profile"). Other profiles keep their own.").foregroundStyle(Theme.muted)
            LampTabs(selection: $tab, options: [("Categories", 0), ("Home", 1), ("My teams", 2)])
            ScrollView(.vertical) {
                if tab == 0 { categories } else if tab == 1 { home } else { teams }
            }
        }
        .padding(70)
    }

    var categories: some View {
        let picked = model.data.countries ?? []
        let counts = Dictionary(live.counts(live.groups), uniquingKeysWith: { a, _ in a })
        var byRegion: [String: Int] = [:]
        for g in live.groups { let r = Regions.regionOf(g).region; if Regions.countryNames.contains(r) { byRegion[r, default: 0] += counts[g] ?? 0 } }
        let countries = byRegion.sorted { $0.value > $1.value }
        let cHidden = Regions.countryHidden(live.groups, countries: picked)
        let manual = Set(model.data.hidden?[model.rec?.id ?? ""] ?? [])
        let regions = Regions.catalog(live.counts(live.groups)).filter { r in !r.groups.allSatisfy { cHidden.contains($0.name) } }
        return VStack(alignment: .leading, spacing: 24) {
            Text("Your countries").font(.system(size: Theme.Size.label, weight: .bold))
            Text(picked.isEmpty ? "Pick the countries you watch and Lumen hides channels from all the others." : "\(picked.count) picked. Channels from every other country are hidden. Sports, streaming and the rest stay.").foregroundStyle(Theme.muted)
            if !picked.isEmpty { Button("Show every country") { model.mutateProfile { $0.countries = [] } }.buttonStyle(.lamp()) }
            // Three across (it was four at 330): a country's name and its count need the width at these sizes.
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(500), spacing: 24), count: 3), alignment: .leading, spacing: 16) {
                ForEach(countries, id: \.key) { r, n in
                    Button {
                        model.mutateProfile { d in var c = d.countries ?? []; if c.contains(r) { c.removeAll { $0 == r } } else { c.append(r) }; d.countries = c }
                    } label: {
                        HStack(spacing: 14) {
                            // A country shows its flag; a region that has none shows the globe.
                            if Regions.flag(r).isEmpty { Image(systemName: "globe") } else { Text(Regions.flag(r)) }
                            VStack(alignment: .leading) { Text(r).font(.system(size: Theme.Size.body, weight: .medium)).lineLimit(1); Text("\(Catalog.number(n)) channels").font(.system(size: Theme.Size.caption)).foregroundStyle(.secondary) }
                            Spacer()
                            // Picked is amber (the edge and the tick); the ivory fill is focus alone.
                            if picked.contains(r) { Image(systemName: "checkmark.circle.fill").restTint(Theme.accent).accessibilityLabel("Picked") }
                        }
                        .frame(width: 452)
                    }
                    .buttonStyle(LitRow(picked: picked.contains(r), rest: Theme.surface, padH: 24, padV: 14))
                }
            }
            .focusSection()
            Text("Fine-tune categories").font(.system(size: Theme.Size.label, weight: .bold)).padding(.top, 20)
            Text("Switch off single categories you never watch.").foregroundStyle(Theme.muted)
            ForEach(regions) { r in
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(r.flag) \(r.name)").font(.system(size: Theme.Size.body, weight: .bold)).padding(.top, 10)
                    ForEach(r.groups.filter { !cHidden.contains($0.name) }, id: \.name) { g in
                        Toggle(isOn: Binding(get: { !manual.contains(g.name) }, set: { live.setHidden(g.name, !$0) })) {
                            HStack { Text(g.label); Text(Catalog.number(g.count)).font(.system(size: Theme.Size.caption)).foregroundStyle(.secondary) }
                        }
                        .toggleStyle(LitToggle())
                    }
                }
            }
        }
    }

    var home: some View {
        let h = model.data.home ?? HomePrefs()
        func toggle(_ title: String, _ sub: String, _ kp: WritableKeyPath<HomePrefs, Bool?>) -> some View {
            Toggle(isOn: Binding(get: { h[keyPath: kp] ?? true }, set: { v in model.mutateProfile { d in var x = d.home ?? HomePrefs(); x[keyPath: kp] = v; d.home = x } })) {
                VStack(alignment: .leading) { Text(title); if !sub.isEmpty { Text(sub).font(.system(size: Theme.Size.caption)).foregroundStyle(.secondary) } }
            }
            .toggleStyle(LitToggle())
        }
        let auto = h.rows == nil
        return VStack(alignment: .leading, spacing: 20) {
            toggle("Live sports in the hero", "Matches on now, from your provider’s guide", \.heroSports)
            toggle("My teams", "Next and live matches for the teams you follow", \.teamsRow)
            toggle("Live sports row", "Every match on now, in the categories you show", \.sportsRow)
            toggle("Favorites", "", \.favs)
            toggle("Playlists", "", \.lists)
            Text("Category rows").font(.system(size: Theme.Size.label, weight: .bold)).padding(.top, 20)
            LampTabs(selection: Binding(get: { auto }, set: { a in model.mutateProfile { d in var x = d.home ?? HomePrefs(); x.rows = a ? nil : (x.rows ?? live.homeGroups); d.home = x } }),
                     options: [("Picked for you", true), ("Only the ones I pick", false)])
            if auto {
                Text("Home shows \(live.homeGroups.count) categories picked from your favorites and countries: \(live.homeGroups.map(Regions.groupLabel).joined(separator: ", ")). Every category is still in Live TV.").foregroundStyle(Theme.muted)
            } else {
                let rows = h.rows ?? []
                Text(rows.isEmpty ? "No category rows on Home yet. Tick the ones you want." : "\(rows.count) row\(rows.count == 1 ? "" : "s") on Home.").foregroundStyle(Theme.muted)
                ForEach(live.visibleGroups, id: \.self) { g in
                    Toggle(Regions.groupLabel(g), isOn: Binding(get: { rows.contains(g) }, set: { on in
                        model.mutateProfile { d in var x = d.home ?? HomePrefs(); var r = x.rows ?? []; if on { r.append(g) } else { r.removeAll { $0 == g } }; x.rows = r; d.home = x }
                    }))
                    .toggleStyle(LitToggle())
                }
            }
        }
    }

    /// paintTeams(): search, Following, Playing this week, the alerts switch, Coming up.
    var teams: some View {
        let mine = live.teams
        let now = Sports.nowMs()
        let full = live.sports.suggestions(now: now)
        let sug = full.filter { e in !mine.contains { Sports.sameTeam($0, e.t) } }.prefix(12)
        let up = live.sports.teamMatches(now: now).prefix(6)
        let next = { (e: Sports.Index.Suggestion) in (e.live ? "Playing now" : e.next < .infinity ? Sports.whenText(e.next, now: now) : "") + (e.comp.isEmpty ? "" : " · \(e.comp)") }
        let q = Sports.nameKey(teamQuery), qid = Sports.clubKey(q)
        let hits = q.isEmpty ? [] : Array(full.filter { e in e.names.keys.contains { Sports.nameKey($0).contains(q) || (qid.count >= 3 && Sports.teamId($0).hasPrefix(qid)) } }
            .enumerated().sorted { a, b in
                let x = Sports.nameKey(a.element.t).hasPrefix(q) ? 0 : 1, y = Sports.nameKey(b.element.t).hasPrefix(q) ? 0 : 1
                return x != y ? x < y : a.offset < b.offset
            }.map(\.element).prefix(7))
        let exact = hits.contains { Sports.nameKey($0.t) == q }
        return VStack(alignment: .leading, spacing: 24) {
            LampField("Search for a team, like Benfica or Arsenal", text: $teamQuery).frame(maxWidth: 900)
            if !q.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(hits, id: \.t) { e in
                        Button { live.follow(e.t); teamQuery = "" } label: {
                            HStack(spacing: 18) {
                                Crest(team: e.t, size: 48)
                                VStack(alignment: .leading) { Text(e.t).font(.system(size: Theme.Size.body, weight: .medium)); Text(next(e)).font(.system(size: Theme.Size.caption)).foregroundStyle(.secondary) }
                                Spacer()
                                if mine.contains(where: { Sports.sameTeam($0, e.t) }) { Text("Following").font(.system(size: Theme.Size.caption, weight: .bold)).restTint(Theme.accent) } else { Image(systemName: "plus").accessibilityLabel("Follow") }
                            }
                            .frame(width: 860)
                        }
                        .buttonStyle(LitRow(rest: Theme.surface, padH: 20, padV: 12))
                    }
                    if !exact {
                        let typed = teamQuery.trimmingCharacters(in: .whitespaces)
                        Button { live.follow(typed); teamQuery = "" } label: {
                            HStack(spacing: 18) {
                                Image(systemName: "plus.circle").font(.system(size: Theme.Size.row))
                                VStack(alignment: .leading) {
                                    Text("Follow “\(typed)”").font(.system(size: Theme.Size.body, weight: .medium))
                                    Text(hits.isEmpty ? "No matches in the guide this week. Lumen will watch for it." : "Not in the list above").font(.system(size: Theme.Size.caption)).foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .frame(width: 860)
                        }
                        .buttonStyle(LitRow(rest: Theme.surface, padH: 20, padV: 12))
                    }
                }
                .focusSection()
            }
            if !mine.isEmpty {
                Text("Following").font(.system(size: Theme.Size.label, weight: .bold)).padding(.top, 10)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 20) {
                        ForEach(mine, id: \.self) { t in
                            Button { live.unfollow(t) } label: { HStack(spacing: 12) { Crest(team: t, size: 40); Text(t); Image(systemName: "xmark") } }
                                .buttonStyle(.lamp(compact: true))
                                .accessibilityLabel("Stop following \(t)")
                        }
                    }
                    .padding(.vertical, 16)
                }
                .focusSection()
            } else {
                Text("Follow teams to see their matches first on Home and get a heads-up before kick-off. Lumen finds them in your provider’s guide, in any language it lists them.").foregroundStyle(Theme.muted).frame(maxWidth: 1300, alignment: .leading)
            }
            if !sug.isEmpty {
                Text("Playing this week").font(.system(size: Theme.Size.label, weight: .bold)).padding(.top, 10)
                // Three across (it was four at 330): a team's name and when it plays need the width at these sizes.
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(500), spacing: 24), count: 3), alignment: .leading, spacing: 16) {
                    ForEach(Array(sug), id: \.t) { e in
                        Button { live.follow(e.t) } label: {
                            HStack(spacing: 14) {
                                Crest(team: e.t, size: 54)
                                VStack(alignment: .leading, spacing: 2) { Text(e.t).font(.system(size: Theme.Size.body, weight: .medium)).lineLimit(1); Text(next(e)).font(.system(size: Theme.Size.caption)).foregroundStyle(.secondary).lineLimit(2) }
                                Spacer(minLength: 0)
                                Image(systemName: "plus").accessibilityLabel("Follow")
                            }
                            .frame(width: 452)
                        }
                        .buttonStyle(LitRow(rest: Theme.surface, padH: 24, padV: 14))
                    }
                }
                .focusSection()
            } else if live.guideState != .ready {
                Text(live.guideState == .failed ? "Your provider’s guide couldn’t be read, so there are no matches to show." : "Reading your provider’s guide for matches…").foregroundStyle(Theme.muted)
            }
            Toggle(isOn: Binding(get: { live.alertsOn }, set: { live.setAlerts($0) })) {
                VStack(alignment: .leading) {
                    Text("Tell me when my teams play")
                    Text("A heads-up 10 minutes before kick-off, and when a match is live.").font(.system(size: Theme.Size.caption)).foregroundStyle(.secondary)
                }
            }
            .toggleStyle(LitToggle())
            .padding(.top, 10)
            if !up.isEmpty {
                Text("Coming up").font(.system(size: Theme.Size.label, weight: .bold)).padding(.top, 10)
                ForEach(Array(up)) { m in
                    HStack(spacing: 24) {
                        Text(m.start <= now ? "Live" : Sports.whenText(m.start, now: now)).font(.system(size: Theme.Size.caption).monospacedDigit()).foregroundStyle(m.start <= now ? Theme.liveText : Theme.text2).frame(width: 280, alignment: .leading)
                        Text(m.name).font(.system(size: Theme.Size.body, weight: .medium))
                        Text(LiveRules.cleanName(m.ch.name)).foregroundStyle(Theme.muted)
                    }
                }
            }
        }
        .onAppear { live.refreshSports() }
    }
}
