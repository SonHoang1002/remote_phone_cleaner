import CleanerCore
import Foundation

// Dùng: cleaner-cli devices | scan <id> | clean-safe <id> --yes
let args = Array(CommandLine.arguments.dropFirst())

func show(_ r: ScanReport) {
    print("Đã dùng \(formatBytes(r.used)) / \(formatBytes(r.total)), \(r.fileCount) file")
    r.breakdown.forEach { print("  \($0.name): \(formatBytes($0.bytes))") }
    for c in JunkCategory.allCases {
        let items = r.items.filter { $0.category == c }
        print("\(c.isSafe ? "[an toàn]" : "[xem kỹ]") \(c.title): \(items.count) mục, \(formatBytes(items.reduce(0) { $0 + $1.bytes }))")
    }
    r.notes.forEach { print("Lưu ý: \($0)") }
}

do {
    switch args.first {
    case "devices":
        for d in await DeviceFinder.all() { print("\(d.id)\t\(d.platform.rawValue)\t\(d.name)\t\(d.state)") }
    case "scan" where args.count == 2, "clean-safe" where args.count == 3 && args[2] == "--yes":
        guard let device = await DeviceFinder.all().first(where: { $0.id == args[1] }) else { throw CleanerError("Không thấy thiết bị \(args[1])") }
        if device.platform == .ios {
            guard args[0] == "scan" else { throw CleanerError("iPhone chỉ hỗ trợ thống kê.") }
            show(try await IOSClient(udid: device.id).scan())
        } else {
            guard let adb = Shell.find("adb") else { throw CleanerError("Không tìm thấy adb") }
            let client = AndroidClient(adb: adb, serial: device.id)
            let report = try await client.scan { print("… \($0)") }
            show(report)
            if args[0] == "clean-safe" {
                let r = try await client.clean(report.items.filter { $0.category.isSafe }) { print("… \($0)") }
                print("Xoá \(r.deletedFiles) file, dọn cache riêng: \(r.trimmedCaches ? "có" : "không"), bỏ qua \(r.skipped), lỗi \(r.failures.count), trống thêm \(formatBytes(r.freed))")
                r.failures.prefix(20).forEach { print("  \($0)") }
            }
        }
    default:
        print("Dùng: cleaner-cli devices | scan <id> | clean-safe <id> --yes")
    }
} catch {
    FileHandle.standardError.write(Data("Lỗi: \(error.localizedDescription)\n".utf8))
    exit(1)
}
