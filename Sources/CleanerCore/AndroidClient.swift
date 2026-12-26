import Foundation

public struct AndroidClient {
    let adb: URL
    let serial: String
    public init(adb: URL, serial: String) { self.adb = adb; self.serial = serial }

    // MARK: Lệnh

    func shell(_ command: String, timeout: TimeInterval = 60) async throws -> CommandResult {
        try await Shell.run(adb, ["-s", serial, "shell", command], timeout: timeout)
    }

    /// Gửi script qua stdin: Process trên macOS có thể đổi dấu tiếng Việt trong tham số (NFC sang NFD),
    /// làm sai tên file, còn stdin giữ nguyên từng byte.
    func script(_ lines: [String], timeout: TimeInterval = 600) async throws -> CommandResult {
        try await Shell.run(adb, ["-s", serial, "shell", "sh"],
                            stdin: Data((lines.joined(separator: "\n") + "\n").utf8), timeout: timeout)
    }

    static func quote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    static func batches(_ prefix: String, _ paths: [String]) -> [String] {
        stride(from: 0, to: paths.count, by: 50).map { i in
            prefix + " " + paths[i..<min(i + 50, paths.count)].map(quote).joined(separator: " ")
        }
    }

    // MARK: Phân tích kết quả

    public static func parseDevices(_ text: String) -> [Device] {
        text.split(separator: "\n").compactMap { line in
            // Tên thiết bị Wi-Fi có thể chứa dấu cách, nên tìm từ trạng thái thay vì tách theo cột.
            guard let r = line.range(of: "\\s+(device|unauthorized|offline|authorizing|no permissions)(\\s|$)", options: .regularExpression)
            else { return nil }
            let id = String(line[..<r.lowerBound])
            let word = line[r].trimmingCharacters(in: .whitespaces)
            let rest = line[r.upperBound...]
            let model = rest.split(separator: " ").first { $0.hasPrefix("model:") }.map { $0.dropFirst(6).replacingOccurrences(of: "_", with: " ") }
            let state: Device.State = word == "device" ? .ready : word == "offline" ? .offline : .unauthorized
            return Device(id: id, name: model ?? id, platform: .android, state: state)
        }
    }

    static func parseFiles(_ data: Data) -> [FileEntry] {
        data.split(separator: 0).compactMap { record in
            let f = record.split(separator: 9, maxSplits: 2)
            guard f.count == 3, let size = Int64(String(decoding: f[0], as: UTF8.self)),
                  let time = Double(String(decoding: f[1], as: UTF8.self)) else { return nil }
            return FileEntry(path: String(decoding: f[2], as: UTF8.self), size: size, modified: Date(timeIntervalSince1970: time))
        }
    }

    static func parseDF(_ text: String) -> (total: Int64, free: Int64)? {
        for line in text.split(separator: "\n").dropFirst() {
            let c = line.split(whereSeparator: \.isWhitespace)
            if c.count >= 6, let total = Int64(c[1]), let free = Int64(c[3]) { return (total * 1024, free * 1024) }
        }
        return nil
    }

    static func parseDiskStats(_ text: String) -> [AppUsage] {
        func array<T: Decodable>(_ key: String, _ type: T.Type) -> [T] {
            guard let line = text.split(separator: "\n").first(where: { $0.hasPrefix(key + ": ") }) else { return [] }
            return (try? JSONDecoder().decode([T].self, from: Data(line.dropFirst(key.count + 2).utf8))) ?? []
        }
        let names = array("Package Names", String.self), app = array("App Sizes", Int64.self)
        let data = array("App Data Sizes", Int64.self), cache = array("Cache Sizes", Int64.self)
        guard !names.isEmpty, names.count == app.count, app.count == data.count, data.count == cache.count else { return [] }
        return names.indices.map {
            AppUsage(id: names[$0], name: names[$0], appBytes: app[$0], dataBytes: data[$0], cacheBytes: cache[$0])
        }.sorted { $0.total > $1.total }
    }

    /// Dòng dạng "<giá trị> <đường dẫn>" của stat và md5sum.
    static func parsePairs(_ data: Data, separator: String) -> [Data: String] {
        var result: [Data: String] = [:]
        let sep = Data(separator.utf8)
        for line in data.split(separator: 10) {
            guard let r = line.range(of: sep) else { continue }
            result[Data(line[r.upperBound...])] = String(decoding: line[..<r.lowerBound], as: UTF8.self)
        }
        return result
    }

    // MARK: Quét

    func storage() async throws -> (total: Int64, free: Int64) {
        let r = try await shell("df -k /sdcard")
        guard let s = Self.parseDF(r.text) else { throw CleanerError("Không đọc được dung lượng thiết bị. \(r.errorText)") }
        return s
    }

    public func scan(progress: @escaping @Sendable (String) -> Void = { _ in }) async throws -> ScanReport {
        var report = ScanReport()
        progress("Đọc dung lượng và danh sách ứng dụng…")
        (report.total, report.free) = try await storage()
        let packages = try await shell("pm list packages -u")
        let installed = packages.status == 0
            ? Set(packages.text.split(separator: "\n").filter { $0.hasPrefix("package:") }
                .map { $0.dropFirst(8).trimmingCharacters(in: .whitespaces) }) : []
        report.apps = Self.parseDiskStats(try await shell("dumpsys diskstats").text)

        progress("Quét toàn bộ file trên bộ nhớ…")
        let found = try await shell("find /sdcard/ -type f -printf '%s\\t%T@\\t%p\\0' 2>/dev/null", timeout: 900)
        let files = Self.parseFiles(found.stdout)
        report.fileCount = files.count
        if files.isEmpty {
            report.notes.append("Không liệt kê được file nào. Máy có thể đang khoá, trống, hoặc dùng Android quá cũ (cần Android 10 trở lên).")
        }

        progress("Phân loại \(files.count) file…")
        let classifier = Classifier(installed: installed)
        var out = classifier.classify(files)
        let candidates = classifier.duplicateCandidates(out)
        var hashes: [Data: String] = [:]
        if !candidates.isEmpty {
            progress("So sánh \(candidates.count) file có thể trùng…")
            let r = try await script(Self.batches("md5sum", candidates.map(\.path)), timeout: 1800)
            hashes = Self.parsePairs(r.stdout, separator: "  ")
        }
        classifier.finish(&out, hashes: hashes)

        // Cache mà Android báo đã gồm phần trên bộ nhớ dùng chung; trừ ra để không tính hai lần.
        // Không dùng "pm clear --cache-only" cho từng app: adb thiếu quyền INTERNAL_DELETE_CACHE_FILES nên lệnh treo vô hạn.
        let privateCache = report.apps.reduce(0) { $0 + max(0, $1.cacheBytes - (out.externalCache[$1.id] ?? 0)) }
        if report.apps.isEmpty || privateCache > 0 {
            out.add(.appCache, "Cache riêng của tất cả ứng dụng",
                    "Android tự dọn, không chọn lẻ từng ứng dụng được · " + (report.apps.isEmpty ? "chưa rõ dung lượng" : "ước tính theo thống kê hằng ngày"),
                    privateCache, .trimAllCaches)
        }
        if report.apps.isEmpty {
            report.notes.append("Thiết bị không cung cấp thống kê theo ứng dụng, nên chưa biết cache riêng của từng ứng dụng lớn bao nhiêu.")
        } else {
            report.notes.append("Kích thước ứng dụng và cache riêng do Android thống kê khoảng mỗi ngày một lần, nên chưa đổi ngay sau khi dọn.")
        }
        report.items = out.items.sorted { $0.bytes > $1.bytes }
        summarize(files, into: &report)
        return report
    }

    private func summarize(_ files: [FileEntry], into report: inout ScanReport) {
        var folders: [String: Int64] = [:]
        var photo: Int64 = 0, video: Int64 = 0
        let photoExt: Set = ["jpg", "jpeg", "png", "heic", "webp", "gif", "dng"]
        let videoExt: Set = ["mp4", "mkv", "mov", "webm", "3gp", "avi"]
        for f in files {
            let parts = f.path.dropFirst(Classifier.root.count).split(separator: "/")
            guard let top = parts.first else { continue }
            let isAndroid = top == "Android" && parts.count > 2
            folders[isAndroid ? "Android/\(parts[1])" : parts.count == 1 ? "(thư mục gốc)" : String(top), default: 0] += f.size
            if isAndroid, parts[1] != "media" { continue } // đã tính trong dữ liệu ứng dụng
            let ext = (f.path as NSString).pathExtension.lowercased()
            if photoExt.contains(ext) { photo += f.size } else if videoExt.contains(ext) { video += f.size }
        }
        report.folders = folders.map { NamedSize($0.key, $0.value) }.sorted { $0.bytes > $1.bytes }
        let cache = report.apps.reduce(0) { $0 + $1.cacheBytes }
        let apps = report.apps.reduce(0) { $0 + $1.total } - cache
        report.breakdown = [NamedSize("Ứng dụng và dữ liệu", apps), NamedSize("Cache", cache),
                            NamedSize("Ảnh", photo), NamedSize("Video", video),
                            NamedSize("Hệ thống và khác", max(0, report.used - apps - cache - photo - video))]
    }

    // MARK: Dọn

    func sizes(of files: [FileEntry]) async throws -> [Data: Int64] {
        let r = try await script(Self.batches("stat -c '%s %n'", files.map(\.path)).map { $0 + " 2>/dev/null" } + ["echo END"])
        // Mất kết nối giữa chừng không được hiểu nhầm thành "file đã bị xoá".
        guard r.text.hasSuffix("END\n") else { throw CleanerError("Mất kết nối với thiết bị khi đang kiểm tra file.") }
        return Self.parsePairs(r.stdout, separator: " ").compactMapValues(Int64.init)
    }

    public func clean(_ items: [CleanItem], progress: @escaping @Sendable (String) -> Void = { _ in }) async throws -> CleanResult {
        var result = CleanResult()
        let before = try await storage().free

        var planned: [(file: FileEntry, keep: FileEntry?)] = []
        for item in items {
            if case .deleteFiles(let files, let keep) = item.action {
                planned += files.filter { Classifier.isDeletable($0.path) }.map { ($0, keep) }
            }
        }
        if !planned.isEmpty {
            progress("Kiểm tra lại \(planned.count) file trước khi xoá…")
            let current = try await sizes(of: planned.map(\.file) + planned.compactMap(\.keep))
            let targets = planned.filter { p in
                current[p.file.key] == p.file.size && (p.keep.map { current[$0.key] == $0.size } ?? true)
            }.map(\.file)
            result.skipped = planned.count - targets.count
            if !targets.isEmpty {
                progress("Xoá \(targets.count) file…")
                _ = try await script(Self.batches("rm -f --", targets.map(\.path)))
                let remaining = try await sizes(of: targets)
                let failed = targets.filter { remaining[$0.key] != nil }
                result.deletedFiles = targets.count - failed.count
                result.failures += failed.map { "Không xoá được \($0.path)" }
            }
        }
        for item in items {
            switch item.action {
            case .deleteFiles: break
            case .trimAllCaches:
                progress("Android đang dọn cache…")
                // Tham số là mức dung lượng trống cần đạt. Đặt vừa đủ phần cache để Android không dọn sang thứ khác.
                let target = item.bytes > 0 ? try await storage().free + item.bytes : 999_999_999_999
                let r = try await shell("pm trim-caches \(target)", timeout: 300)
                // Android có thể báo lỗi khi không đạt đủ mức yêu cầu dù đã dọn được một phần.
                if r.status == 0 { result.trimmedCaches = true }
                else { result.failures.append("Android chưa dọn hết cache ứng dụng: \(r.errorText.prefix(120))") }
            }
        }
        result.freed = max(0, try await storage().free - before)
        return result
    }

    public func openAppSettings(_ package: String) async throws {
        guard Classifier.isPackage(package) else { return }
        let r = try await shell("am start -a android.settings.APPLICATION_DETAILS_SETTINGS -d package:\(package)")
        if r.status != 0 { throw CleanerError("Không mở được cài đặt ứng dụng. \(r.errorText)") }
    }
}
