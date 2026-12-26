import Foundation

public enum Platform: String { case android = "Android", ios = "iOS" }

public struct Device: Identifiable, Hashable {
    public enum State: Hashable { case ready, unauthorized, offline }
    public let id: String
    public let name: String
    public let platform: Platform
    public let state: State
    public init(id: String, name: String, platform: Platform, state: State) {
        self.id = id; self.name = name; self.platform = platform; self.state = state
    }
}

public struct FileEntry: Hashable {
    public let path: String
    public let size: Int64
    public let modified: Date
    public init(path: String, size: Int64, modified: Date) {
        self.path = path; self.size = size; self.modified = modified
    }
    public var name: String { (path as NSString).lastPathComponent }
    /// So sánh theo byte: String của Swift coi tên tiếng Việt dạng NFC và NFD là một,
    /// trong khi trên Android đó là hai file khác nhau.
    public var key: Data { Data(path.utf8) }
}

public struct AppUsage: Identifiable {
    public let id: String
    public let name: String
    public let appBytes: Int64
    /// Dữ liệu, đã gồm cả cache.
    public let dataBytes: Int64
    public let cacheBytes: Int64
    public var total: Int64 { appBytes + dataBytes }
    public init(id: String, name: String, appBytes: Int64, dataBytes: Int64, cacheBytes: Int64) {
        self.id = id; self.name = name; self.appBytes = appBytes
        self.dataBytes = dataBytes; self.cacheBytes = cacheBytes
    }
}

public enum JunkCategory: Int, CaseIterable, Identifiable {
    case appCache, thumbnails, temporary, logs
    case trash, leftovers, installers, duplicates, largeFiles, oldDownloads

    public var id: Int { rawValue }
    /// Nhóm an toàn: hệ thống/ứng dụng tự tạo lại được, nên được chọn sẵn.
    public var isSafe: Bool { rawValue <= JunkCategory.logs.rawValue }

    public var title: String {
        switch self {
        case .appCache: "Cache ứng dụng"
        case .thumbnails: "Ảnh thu nhỏ"
        case .temporary: "File tạm, tải dở"
        case .logs: "File log"
        case .trash: "Thùng rác"
        case .leftovers: "Dữ liệu app đã gỡ"
        case .installers: "File cài đặt APK"
        case .duplicates: "File trùng lặp"
        case .largeFiles: "File lớn (từ 100 MB)"
        case .oldDownloads: "Tải về đã cũ (hơn 90 ngày)"
        }
    }
    public var advice: String {
        switch self {
        case .appCache: "Ứng dụng sẽ tự tạo lại khi cần. Không mất tài khoản hay dữ liệu."
        case .thumbnails: "Bản xem trước của ảnh/video, máy tự tạo lại."
        case .temporary: "File tạm hoặc tải dở không thay đổi hơn 7 ngày."
        case .logs: "Nhật ký ghi lỗi cũ hơn 7 ngày."
        case .trash: "File đã bỏ vào thùng rác. Xoá xong không khôi phục được."
        case .leftovers: "Thư mục của ứng dụng không còn cài trên máy. Có thể chứa ảnh hoặc bản sao lưu cũ."
        case .installers: "Thường không cần nữa sau khi đã cài ứng dụng."
        case .duplicates: "Nội dung giống hệt nhau (so bằng MD5). Luôn giữ lại một bản."
        case .largeFiles: "Hãy xem kỹ: có thể là video hoặc tài liệu bạn cần."
        case .oldDownloads: "Hãy xem kỹ trước khi xoá."
        }
    }
}

public struct CleanItem: Identifiable {
    public enum Action {
        case deleteFiles([FileEntry], keeping: FileEntry?)
        case trimAllCaches
    }
    public let id: Int
    public let category: JunkCategory
    public let title: String
    public let detail: String
    public let bytes: Int64
    public let action: Action
}

public struct NamedSize: Identifiable {
    public let name: String
    public let bytes: Int64
    public var id: String { name }
    public init(_ name: String, _ bytes: Int64) { self.name = name; self.bytes = bytes }
}

public struct ScanReport {
    public var total: Int64 = 0
    public var free: Int64 = 0
    public var used: Int64 { max(0, total - free) }
    public var breakdown: [NamedSize] = []
    public var fileCount = 0
    public var folders: [NamedSize] = []
    public var apps: [AppUsage] = []
    public var items: [CleanItem] = []
    public var notes: [String] = []
    public init() {}
}

public struct CleanResult {
    public var deletedFiles = 0
    public var trimmedCaches = false
    /// File đã đổi hoặc biến mất kể từ lúc quét nên không đụng tới.
    public var skipped = 0
    public var failures: [String] = []
    /// Chênh lệch dung lượng trống thật trước và sau khi dọn.
    public var freed: Int64 = 0
}

public func formatBytes(_ n: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
}
