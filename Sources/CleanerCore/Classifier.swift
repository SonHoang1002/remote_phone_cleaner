import Foundation

/// Phân loại file trên bộ nhớ dùng chung (/sdcard). Không gọi thiết bị nên test được độc lập.
public struct Classifier {
    static let root = "/sdcard/"
    static let largeSize: Int64 = 100_000_000
    static let duplicateSize: Int64 = 5_000_000
    static let day: TimeInterval = 86_400

    /// nil khi không đọc được danh sách ứng dụng: khi đó không kết luận gì về app đã gỡ.
    let installed: Set<String>?
    let now: Date

    public init(installed: Set<String>, now: Date = Date()) {
        self.installed = installed.isEmpty ? nil : installed
        self.now = now
    }

    public struct Output {
        public var items: [CleanItem] = []
        /// Cache của từng app nằm trên bộ nhớ dùng chung.
        public var externalCache: [String: Int64] = [:]
        /// File người dùng, còn phải lọc trùng trước khi xếp vào nhóm "lớn"/"tải về cũ".
        var userFiles: [FileEntry] = []
        var nextID = 0

        mutating func add(_ c: JunkCategory, _ title: String, _ detail: String, _ bytes: Int64, _ action: CleanItem.Action) {
            items.append(CleanItem(id: nextID, category: c, title: title, detail: detail, bytes: bytes, action: action))
            nextID += 1
        }
    }

    enum Verdict: Equatable {
        case keep
        case user
        case group(JunkCategory, key: String)
        case single(JunkCategory)
    }

    static func isPackage(_ s: String) -> Bool {
        s.range(of: "^[A-Za-z][A-Za-z0-9_]*(\\.[A-Za-z0-9_]+)+$", options: .regularExpression) != nil
    }

    /// Chỉ chấp nhận đường dẫn tuyệt đối dưới /sdcard, không có ".." hay ký tự điều khiển.
    public static func isDeletable(_ path: String) -> Bool {
        guard path.hasPrefix(root), !path.hasSuffix("/"),
              !path.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 || $0.value == 0xFFFD })
        else { return false }
        let parts = path.dropFirst(root.count).split(separator: "/", omittingEmptySubsequences: false)
        return !parts.contains { $0.isEmpty || $0 == "." || $0 == ".." }
    }

    func verdict(_ f: FileEntry) -> Verdict {
        guard Self.isDeletable(f.path) else { return .keep }
        let parts = f.path.dropFirst(Self.root.count).split(separator: "/").map(String.init)
        let lower = parts.map { $0.lowercased() }
        guard let name = lower.last, name != ".nomedia" else { return .keep }
        let parent = (f.path as NSString).deletingLastPathComponent
        let stale = now.timeIntervalSince(f.modified) > 7 * Self.day

        if lower[0] == "android" {
            guard parts.count >= 4, ["data", "obb", "media"].contains(lower[1]) else { return .keep }
            let pkg = parts[2]
            if let installed, Self.isPackage(pkg), !installed.contains(pkg) {
                return .group(.leftovers, key: "/sdcard/Android/\(parts[1])/\(pkg)")
            }
            if lower[1] == "data", parts.count >= 5, lower[3] == "cache" {
                return .group(.appCache, key: pkg)
            }
            // Dữ liệu của app đang cài (game, bản đồ...) không bao giờ được gợi ý xoá.
            if lower[1] != "media" { return .keep }
        }

        let dirs = lower.dropLast()
        // Bản sao lưu tin nhắn (WhatsApp...) trông như file lớn nhưng mất là không lấy lại được.
        if dirs.contains(where: { $0 == "databases" || $0 == "backups" || $0 == "backup" }) { return .keep }
        let trashDirs = ["trash", ".trash", ".trashbin", ".trash-storage", ".globaltrash", "_.globaltrash", ".recycle", "$recycle.bin"]
        if dirs.contains(where: { trashDirs.contains($0) || $0.hasPrefix("recycle bin") || $0.hasPrefix(".trash-") })
            || name.hasPrefix(".trashed-") {
            return .single(.trash)
        }
        if dirs.contains(where: { [".thumbnails", ".mediathumbs", ".thumbs"].contains($0) }) {
            // File ẩn ở đây là chỉ mục của Android (.database_uuid), không phải ảnh.
            return name.hasPrefix(".") ? .keep : .group(.thumbnails, key: parent)
        }
        let ext = (name as NSString).pathExtension
        if stale, ["crdownload", "part", "partial"].contains(ext) || name.hasPrefix(".pending-") {
            return .group(.temporary, key: parent)
        }
        // .tmp/.log trong thư mục cá nhân có thể do người dùng tự lưu.
        let personal = ["documents", "download", "dcim", "pictures"].contains(lower[0])
        if stale, !personal {
            if ["tmp", "temp"].contains(ext) { return .group(.temporary, key: parent) }
            if ext == "log" || dirs.contains("debug_log") { return .group(.logs, key: parent) }
        }
        if ["apk", "apks", "xapk", "apkm"].contains(ext) { return .single(.installers) }
        return .user
    }

    public func classify(_ files: [FileEntry]) -> Output {
        var out = Output()
        var groups: [JunkCategory: [String: [FileEntry]]] = [:]
        for f in files {
            switch verdict(f) {
            case .keep: break
            case .user: out.userFiles.append(f)
            case .group(let c, let key): groups[c, default: [:]][key, default: []].append(f)
            case .single(let c): out.add(c, f.name, Self.describe(f), f.size, .deleteFiles([f], keeping: nil))
            }
        }
        for (category, byKey) in groups {
            for (key, list) in byKey {
                let bytes = list.reduce(0) { $0 + $1.size }
                if category == .appCache { out.externalCache[key] = bytes }
                guard bytes > 0 else { continue }
                let title = category == .leftovers ? (key as NSString).lastPathComponent : key
                let place = category == .appCache ? "/sdcard/Android/data/\(key)/cache"
                    : category == .leftovers ? key : ""
                let detail = (place.isEmpty ? "" : place + " · ") + "\(list.count) file"
                out.add(category, title, detail, bytes, .deleteFiles(list, keeping: nil))
            }
        }
        return out
    }

    /// Những file cùng kích thước, cần tính MD5 để biết có trùng thật không.
    public func duplicateCandidates(_ out: Output) -> [FileEntry] {
        Dictionary(grouping: out.userFiles.filter { $0.size >= Self.duplicateSize }, by: \.size)
            .values.filter { $0.count > 1 }.flatMap { $0 }
    }

    /// Xếp loại phần file người dùng còn lại sau khi đã có MD5.
    public func finish(_ out: inout Output, hashes: [Data: String]) {
        var handled = Set<Data>()
        let hashed = out.userFiles.filter { hashes[$0.key] != nil }
        for group in Dictionary(grouping: hashed, by: { "\($0.size)-\(hashes[$0.key]!)" }).values where group.count > 1 {
            let sorted = group.sorted {
                ($0.modified, $0.path.count, $0.path) < ($1.modified, $1.path.count, $1.path)
            }
            // Bản giữ lại cũng được loại khỏi mọi nhóm khác để không thể xoá hết các bản.
            sorted.forEach { handled.insert($0.key) }
            for copy in sorted.dropFirst() {
                out.add(.duplicates, copy.name, "\(copy.path) · giữ lại: \(sorted[0].path)", copy.size,
                        .deleteFiles([copy], keeping: sorted[0]))
            }
        }
        for f in out.userFiles where !handled.contains(f.key) {
            if f.size >= Self.largeSize {
                out.add(.largeFiles, f.name, Self.describe(f), f.size, .deleteFiles([f], keeping: nil))
            } else if f.path.lowercased().hasPrefix("/sdcard/download/"), f.size > 0,
                      now.timeIntervalSince(f.modified) > 90 * Self.day {
                out.add(.oldDownloads, f.name, Self.describe(f), f.size, .deleteFiles([f], keeping: nil))
            }
        }
    }

    static func describe(_ f: FileEntry) -> String {
        "\(f.path) · \(f.modified.formatted(.dateTime.day().month().year()))"
    }
}
