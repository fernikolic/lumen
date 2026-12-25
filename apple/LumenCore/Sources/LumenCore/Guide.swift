import Foundation
#if canImport(Compression)
import Compression
#endif

// The provider's full guide file (XMLTV), parsed on the TV the way server.js parses it for the web:
// programmes from 4 hours ago to 36 hours ahead, titles and the first 300 characters of the description,
// kept for 3 hours. The web reads it through /api/epg; the Apple TV fetches xmltv.php itself.

public struct GuideProg: Hashable, Sendable {
    public var start: Double   // ms since 1970, like the web
    public var end: Double
    public var title: String
    public var desc: String
    public init(start: Double, end: Double, title: String, desc: String) { self.start = start; self.end = end; self.title = title; self.desc = desc }
    public var programme: Programme {
        Programme(title: title, desc: desc, start: Date(timeIntervalSince1970: start / 1000), end: Date(timeIntervalSince1970: end / 1000))
    }
}

public final class Guide: @unchecked Sendable {
    public let at: Double
    public let count: Int
    public let progs: [String: [GuideProg]]
    /// Lowercased guide id → id, and epgKey(display name) → id (app.js ensureXMLTV).
    public let ids: [String: String]
    public let names: [String: String]
    let nameOrder: [(String, [String])]
    let progOrder: [String]

    public static let ttl: Double = 3 * 3600e3

    public init(at: Double, count: Int, progs: [String: [GuideProg]], names nameList: [(String, [String])], progOrder: [String]) {
        self.at = at; self.count = count; self.progs = progs; self.nameOrder = nameList; self.progOrder = progOrder
        ids = Dictionary(progOrder.map { ($0.lowercased(), $0) }, uniquingKeysWith: { _, b in b })
        var n: [String: String] = [:]
        for (id, list) in Self.jsOrder(nameList) { for x in list { let k = Self.epgKey(x); if !k.isEmpty, n[k] == nil { n[k] = id } } }
        for id in Self.jsOrder(progOrder.map { ($0, ()) }).map(\.0) {
            let k = Self.epgKey(Self.tld.replace(id, "", g: false))
            if !k.isEmpty, n[k] == nil { n[k] = id }
        }
        names = n
    }

    static let tld = JSRe(#"\.[a-z]{2,3}$"#, i: true)
    static let epgWords = JSRe(#"\b(hd|fhd|uhd|sd|4k|tv|channel)\b"#)
    static let notAlnum = JSRe("[^a-z0-9]+")

    /// epgKey(): "PT: Sport TV 1 FHD" and "SPORT TV 1 HD" are one channel.
    public static func epgKey(_ n: String) -> String {
        notAlnum.replace(epgWords.replace(Catalog.norm(LiveRules.cleanName(n))))
    }

    /// JavaScript object key order: integer-like keys first, ascending, then the rest in insertion order.
    static func jsOrder<T>(_ list: [(String, T)]) -> [(String, T)] {
        func idx(_ k: String) -> UInt32? { guard let v = UInt32(k), v < UInt32.max, String(v) == k else { return nil }; return v }
        let ints = list.compactMap { e in idx(e.0).map { ($0, e) } }.sorted { $0.0 < $1.0 }.map(\.1)
        return ints + list.filter { idx($0.0) == nil }
    }

    /// xmltvIdFor(c): the channel's guide id, then its lowercased id, then its name.
    public func id(for c: Channel) -> String? {
        if !c.epgId.isEmpty, progs[c.epgId] != nil { return c.epgId }
        if let id = ids[c.epgId.lowercased()] { return id }
        return names[Self.epgKey(c.name)]
    }
    public func items(for c: Channel) -> [Programme]? {
        guard let id = id(for: c), let l = progs[id] else { return nil }
        return l.map(\.programme)
    }
    public func now(_ c: Channel, at t: Double = Date().timeIntervalSince1970 * 1000) -> GuideProg? {
        id(for: c).flatMap { progs[$0] }?.first { $0.start <= t && $0.end > t }
    }

    // MARK: cache (server.js shape, plus the key order)

    public func json() -> Data? {
        var p: [String: Any] = [:]
        for (k, l) in progs { p[k] = l.map { [$0.start, $0.end, $0.title, $0.desc] as [Any] } }
        let n = Dictionary(nameOrder.map { ($0.0, $0.1) }, uniquingKeysWith: { a, _ in a })
        return try? JSONSerialization.data(withJSONObject: ["at": at, "count": count, "progs": p, "names": n,
                                                            "nameOrder": nameOrder.map(\.0), "progOrder": progOrder])
    }

    /// Reads our cache or the laptop's `.cache/epg/<sha1>.json`.
    public static func from(json data: Data) -> Guide? {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let p = o["progs"] as? [String: [[Any]]] else { return nil }
        var progs: [String: [GuideProg]] = [:]
        for (k, l) in p {
            progs[k] = l.compactMap { a in
                guard a.count >= 3, let s = (a[0] as? NSNumber)?.doubleValue, let e = (a[1] as? NSNumber)?.doubleValue, let t = a[2] as? String else { return nil }
                return GuideProg(start: s, end: e, title: XMLTV.unent(t), desc: a.count > 3 ? XMLTV.unent(a[3] as? String ?? "") : "")
            }
        }
        let names = o["names"] as? [String: [String]] ?? [:]
        let nOrder = (o["nameOrder"] as? [String]) ?? names.keys.sorted()
        let pOrder = (o["progOrder"] as? [String]) ?? progs.keys.sorted()
        return Guide(at: (o["at"] as? NSNumber)?.doubleValue ?? 0, count: (o["count"] as? NSNumber)?.intValue ?? 0, progs: progs,
                     names: nOrder.map { ($0, names[$0] ?? []) }, progOrder: pOrder.filter { progs[$0] != nil })
    }
}

// MARK: parsing

public enum XMLTV {
    static let ent: [String: String] = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'"]
    static let cdata = JSRe(#"<!\[CDATA\[([\s\S]*?)\]\]>"#)
    static let entity = JSRe(#"&(#x[0-9a-f]+|#\d+|\w+);"#, i: true)

    static let entity2 = JSRe(#"&(#x[0-9a-f]+|#[0-9]+|amp|lt|gt|quot|apos|nbsp);"#, i: true)
    /// unent() in app.js: guide text arrives with HTML entities left in it (&#039;, &amp;), sometimes encoded twice.
    /// Numeric (decimal and hex), amp, lt, gt, quot, apos and nbsp, in two passes at most. Used where guide text
    /// comes in: the XMLTV file and the per-channel short guide.
    public static func unent(_ s: String) -> String {
        var s = s
        for _ in 0..<2 {
            if !s.contains("&") { break }
            let out = entity2.replace(s) { g in
                let c = g[1].lowercased()
                if !c.hasPrefix("#") { return c == "nbsp" ? " " : ent[c] ?? g[0] }
                let n = c.dropFirst().hasPrefix("x") ? UInt32(c.dropFirst(2), radix: 16) : UInt32(c.dropFirst())
                if let n, n > 0, n <= 0x10FFFF, let u = Unicode.Scalar(n) { return String(Character(u)) }
                return g[0]
            }
            if out == s { break }
            s = out
        }
        return s
    }

    /// xmlText(): CDATA unwrapped, entities decoded, trimmed.
    public static func text(_ s: String) -> String {
        var t = cdata.replace(s, "$1")
        if t.contains("&") {
            t = entity.replace(t) { g in
                let e = g[1]
                if e.hasPrefix("#") {
                    let hex = e.dropFirst().lowercased().hasPrefix("x")
                    let v = hex ? UInt32(e.dropFirst(2), radix: 16) : UInt32(e.dropFirst())
                    return v.flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? g[0]
                }
                return ent[e.lowercased()] ?? g[0]
            }
        }
        return t.jsTrim
    }

    /// "20261127193000 +0100" → ms. No offset means UTC.
    public static func time(_ v: String) -> Double {
        let u = Array(v.utf8)
        func num(_ a: Int, _ n: Int) -> Int? {
            guard a + n <= u.count else { return nil }
            var x = 0
            for b in u[a..<a + n] { guard b >= 48, b <= 57 else { return nil }; x = x * 10 + Int(b - 48) }
            return x
        }
        guard let y = num(0, 4), let mo = num(4, 2), let d = num(6, 2), let h = num(8, 2), let mi = num(10, 2) else { return 0 }
        var i = 12
        let sec = num(12, 2)
        if sec != nil { i = 14 }
        var c = DateComponents(); c.year = y; c.month = mo; c.day = d; c.hour = h; c.minute = mi; c.second = sec ?? 0
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        guard let date = cal.date(from: c) else { return 0 }
        var t = date.timeIntervalSince1970 * 1000
        while i < u.count, u[i] == 32 || u[i] == 9 || u[i] == 10 || u[i] == 13 { i += 1 }
        if i < u.count, u[i] == 43 || u[i] == 45, let oh = num(i + 1, 2), let om = num(i + 3, 2) {
            t -= (u[i] == 45 ? -1 : 1) * Double(oh * 60 + om) * 60e3
        }
        return t
    }

    /// Streams bytes in and keeps channels and programmes as whole blocks arrive.
    public final class Parser {
        var buf: [UInt8] = []
        let lo: Double, hi: Double
        public private(set) var count = 0
        var progs: [String: [GuideProg]] = [:]
        var progOrder: [String] = []
        var names: [(String, [String])] = []
        var nameIdx: [String: Int] = [:]

        public init(now: Double = Date().timeIntervalSince1970 * 1000) { lo = now - 4 * 3600e3; hi = now + 36 * 3600e3 }

        static let chOpen = Array("<channel".utf8), chClose = Array("</channel>".utf8)
        static let prOpen = Array("<programme".utf8), prClose = Array("</programme>".utf8)

        static func find(_ hay: [UInt8], _ needle: [UInt8], from: Int) -> Int? {
            guard from < hay.count else { return nil }
            return hay.withUnsafeBufferPointer { h -> Int? in
                needle.withUnsafeBufferPointer { n -> Int? in
                    guard let p = memmem(h.baseAddress! + from, h.count - from, n.baseAddress!, n.count) else { return nil }
                    return UnsafeRawPointer(p) - UnsafeRawPointer(h.baseAddress!)
                }
            }
        }
        /// The next opening tag of this name, with a word boundary after it.
        func open(_ tag: [UInt8], from: Int) -> Int? {
            var at = from
            while let i = Self.find(buf, tag, from: at) {
                let j = i + tag.count
                if j >= buf.count { return i }   // can't tell yet; treated as a start, waits for its end tag
                let b = buf[j]
                if !(b >= 48 && b <= 57 || b >= 65 && b <= 90 || b >= 97 && b <= 122 || b == 95) { return i }
                at = j
            }
            return nil
        }

        public func feed(_ bytes: some Sequence<UInt8>) {
            buf.append(contentsOf: bytes)
            var pos = 0, keep = 0
            while true {
                let c = open(Self.chOpen, from: pos), p = open(Self.prOpen, from: pos)
                guard let s = [c, p].compactMap({ $0 }).min() else { keep = max(pos, buf.count - 16); break }
                let isCh = s == c
                guard let e = Self.find(buf, isCh ? Self.chClose : Self.prClose, from: s) else { keep = s; break }
                let end = e + (isCh ? Self.chClose.count : Self.prClose.count)
                let block = String(decoding: buf[s..<end], as: UTF8.self)
                if isCh { channel(block) } else { programme(block) }
                pos = end
            }
            if keep > 0 { buf.removeFirst(keep) }
        }

        static func attr(_ head: Substring, _ name: String) -> String? {
            var from = head.startIndex
            while let r = head.range(of: name + "=\"", range: from..<head.endIndex) {
                let before = r.lowerBound > head.startIndex ? head[head.index(before: r.lowerBound)] : " "
                if !(before.isLetter || before.isNumber || before == "_") {
                    guard let q = head[r.upperBound...].firstIndex(of: "\"") else { return nil }
                    return String(head[r.upperBound..<q])
                }
                from = r.upperBound
            }
            return nil
        }
        /// Inner text of the first `<tag ...>…</tag>`.
        static func inner(_ s: String, _ tag: String, from: String.Index? = nil) -> (String, String.Index)? {
            var at = from ?? s.startIndex
            while let o = s.range(of: "<" + tag, range: at..<s.endIndex) {
                guard let next = s[o.upperBound...].first else { return nil }
                if next == ">" || next == " " || next == "\t" || next == "\n" || next == "\r" || next == "/" {
                    guard let gt = s[o.upperBound...].firstIndex(of: ">"), let c = s.range(of: "</" + tag + ">", range: gt..<s.endIndex) else { return nil }
                    return (String(s[s.index(after: gt)..<c.lowerBound]), c.upperBound)
                }
                at = o.upperBound
            }
            return nil
        }

        func channel(_ b: String) {
            guard let gt = b.firstIndex(of: ">"), let id = Self.attr(b[..<gt], "id") else { return }
            var list: [String] = []
            var at = b.index(after: gt)
            while let (t, next) = Self.inner(b, "display-name", from: at) { list.append(XMLTV.text(t)); at = next }
            let key = XMLTV.text(id)
            if let i = nameIdx[key] { names[i].1 = list } else { nameIdx[key] = names.count; names.append((key, list)) }
        }

        func programme(_ b: String) {
            guard let gt = b.firstIndex(of: ">") else { return }
            let head = b[..<gt]
            let start = XMLTV.time(Self.attr(head, "start") ?? ""), stop = XMLTV.time(Self.attr(head, "stop") ?? "")
            if start == 0 || stop == 0 || stop < lo || start > hi { return }
            let ch = XMLTV.text(Self.attr(head, "channel") ?? "")
            let title = XMLTV.text(Self.inner(b, "title")?.0 ?? "")
            if ch.isEmpty || title.isEmpty { return }
            let d = XMLTV.text(Self.inner(b, "desc")?.0 ?? "")
            let desc = d.utf16.count > 300 ? String(String.UnicodeScalarView(d.unicodeScalars.prefix(300))) : d
            if progs[ch] == nil { progOrder.append(ch); progs[ch] = [] }
            progs[ch]!.append(GuideProg(start: start, end: stop, title: XMLTV.unent(title), desc: XMLTV.unent(desc)))
            count += 1
        }

        public func finish(at: Double = Date().timeIntervalSince1970 * 1000) -> Guide {
            for k in progs.keys { progs[k]!.sort { $0.start < $1.start } }
            return Guide(at: at, count: count, progs: progs, names: names, progOrder: progOrder)
        }
    }

    public static func parse(_ data: Data, now: Double = Date().timeIntervalSince1970 * 1000) -> Guide {
        let p = Parser(now: now)
        let raw = isGzip(data) ? (Gunzip.all(data) ?? Data()) : data
        var i = 0
        while i < raw.count { let j = min(raw.count, i + 1 << 20); p.feed(raw[i..<j]); i = j }
        return p.finish()
    }
    public static func isGzip(_ d: Data) -> Bool { d.count > 2 && d[d.startIndex] == 0x1f && d[d.startIndex + 1] == 0x8b }
}

// MARK: gzip

/// Guide files are often served gzipped without a Content-Encoding header, so URLSession leaves them packed.
public final class Gunzip {
    #if canImport(Compression)
    var stream = compression_stream(dst_ptr: UnsafeMutablePointer<UInt8>(bitPattern: 1)!, dst_size: 0, src_ptr: UnsafePointer<UInt8>(bitPattern: 1)!, src_size: 0, state: nil)
    var header: [UInt8] = []
    var inBody = false, done = false, ok = true
    let out = UnsafeMutablePointer<UInt8>.allocate(capacity: 1 << 18)

    public init() { ok = compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK }
    deinit { compression_stream_destroy(&stream); out.deallocate() }

    /// Length of the gzip header at the start of `h`, or nil until enough bytes are in.
    static func headerLength(_ h: [UInt8]) -> Int? {
        guard h.count >= 10 else { return nil }
        let flg = h[3]
        var i = 10
        if flg & 4 != 0 { guard h.count >= i + 2 else { return nil }; i += 2 + Int(h[i]) + Int(h[i + 1]) << 8 }
        for bit in [UInt8(8), 16] where flg & bit != 0 {
            guard let z = h[min(i, h.count)...].firstIndex(of: 0) else { return nil }
            i = z + 1
        }
        if flg & 2 != 0 { i += 2 }
        return h.count >= i ? i : nil
    }

    public func feed(_ data: Data, _ sink: (UnsafeBufferPointer<UInt8>) -> Void) {
        guard ok, !done else { return }
        var body = data
        if !inBody {
            header.append(contentsOf: data)
            guard let n = Self.headerLength(header) else { return }
            body = Data(header[n...]); header = []; inBody = true
        }
        body.withUnsafeBytes { (src: UnsafeRawBufferPointer) in
            guard let base = src.bindMemory(to: UInt8.self).baseAddress, src.count > 0 else { return }
            stream.src_ptr = base; stream.src_size = src.count
            repeat {
                stream.dst_ptr = out; stream.dst_size = 1 << 18
                let st = compression_stream_process(&stream, 0)
                let n = (1 << 18) - stream.dst_size
                if n > 0 { sink(UnsafeBufferPointer(start: out, count: n)) }
                if st == COMPRESSION_STATUS_END { done = true; return }
                if st == COMPRESSION_STATUS_ERROR { ok = false; return }
            } while stream.src_size > 0 || stream.dst_size == 0
        }
    }

    /// Flushes what the decoder still holds once the file has ended.
    public func finish(_ sink: (UnsafeBufferPointer<UInt8>) -> Void) {
        guard ok, inBody, !done else { return }
        var dummy: UInt8 = 0
        withUnsafePointer(to: &dummy) { p in
            stream.src_ptr = p; stream.src_size = 0
            repeat {
                stream.dst_ptr = out; stream.dst_size = 1 << 18
                let st = compression_stream_process(&stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                let n = (1 << 18) - stream.dst_size
                if n > 0 { sink(UnsafeBufferPointer(start: out, count: n)) }
                if st != COMPRESSION_STATUS_OK { done = true; if st == COMPRESSION_STATUS_ERROR { ok = false }; return }
            } while true
        }
    }

    public static func all(_ d: Data) -> Data? {
        let g = Gunzip()
        var out = Data()
        var i = d.startIndex
        while i < d.endIndex { let j = min(d.endIndex, i + 1 << 20); g.feed(d.subdata(in: i..<j)) { out.append($0) }; i = j }
        g.finish { out.append($0) }
        return g.ok ? out : nil
    }
    #else
    public static func all(_ d: Data) -> Data? { nil }
    #endif
}

// MARK: fetching

public enum GuideLoader {
    /// Panels often whitelist player apps and answer anything else with odd codes (403, 458, 461…): server.js UAS.
    static let agents = ["VLC/3.0.20 LibVLC/3.0.20", "IPTVSmartersPro", "okhttp/4.12.0", "TiviMate/4.7.0 (Linux; Android 12)", "Lavf/60.16.100",
                         "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36"]
    static func rejected(_ s: Int) -> Bool { s >= 400 && s != 401 && s != 404 && s != 416 }

    /// The cached guide when it's under 3 hours old, else a fresh download (a minute or two for big files).
    public static func load(url: URL, cacheDir: URL, session: URLSession = .shared, now: Double = Date().timeIntervalSince1970 * 1000) async throws -> Guide {
        let file = cacheDir.appendingPathComponent("guide-" + String(UInt(bitPattern: url.absoluteString.hashValueStable), radix: 16) + ".json")
        if let d = try? Data(contentsOf: file), let g = Guide.from(json: d), now - g.at < Guide.ttl, g.count > 0 { return g }
        let g = try await download(url, session: session, now: now)
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        if let d = g.json() { try? d.write(to: file, options: .atomic) }
        return g
    }
    /// A cached guide of any age, for showing something while the fresh one downloads.
    public static func stale(url: URL, cacheDir: URL) -> Guide? {
        let file = cacheDir.appendingPathComponent("guide-" + String(UInt(bitPattern: url.absoluteString.hashValueStable), radix: 16) + ".json")
        return (try? Data(contentsOf: file)).flatMap(Guide.from(json:))
    }

    public enum Failure: Error, LocalizedError {
        case status(Int), empty
        public var errorDescription: String? {
            switch self { case .status(let s): return "Guide file responded \(s)"; case .empty: return "Guide file is empty" }
        }
    }

    static func download(_ url: URL, session: URLSession, now: Double) async throws -> Guide {
        var last = 0
        for ua in agents {
            var req = URLRequest(url: url, timeoutInterval: 180)
            req.setValue(ua, forHTTPHeaderField: "User-Agent")
            req.setValue("*/*", forHTTPHeaderField: "Accept")
            let (tmp, resp) = try await session.download(for: req)
            defer { try? FileManager.default.removeItem(at: tmp) }
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 200
            last = code
            if rejected(code) { continue }
            guard (200..<300).contains(code) else { throw Failure.status(code) }
            return try parseFile(tmp, now: now)
        }
        throw Failure.status(last)
    }

    public static func parseFile(_ file: URL, now: Double = Date().timeIntervalSince1970 * 1000) throws -> Guide {
        let h = try FileHandle(forReadingFrom: file)
        defer { try? h.close() }
        let p = XMLTV.Parser(now: now)
        var gz: Gunzip?
        var first = true
        while let chunk = try h.read(upToCount: 1 << 20), !chunk.isEmpty {
            if first { first = false; if XMLTV.isGzip(chunk) { gz = Gunzip() } }
            if let g = gz { g.feed(chunk) { p.feed($0) } } else { p.feed(chunk) }
        }
        if first { throw Failure.empty }
        gz?.finish { p.feed($0) }
        return p.finish()
    }
}

extension String {
    /// FNV-1a: the same file name across launches (Swift's hashValue changes every run).
    var hashValueStable: Int {
        var h: UInt64 = 0xcbf29ce484222325
        for b in utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return Int(bitPattern: UInt(truncatingIfNeeded: h))
    }
}
