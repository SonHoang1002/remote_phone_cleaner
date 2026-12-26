import Foundation

/// iOS không cho máy tính đọc hay xoá cache của ứng dụng, nên phần này chỉ thống kê.
public struct IOSClient {
    let udid: String
    public init(udid: String) { self.udid = udid }

    public static let installHint = "brew install libimobiledevice ideviceinstaller"

    private static func plist(_ tool: String, _ args: [String], timeout: TimeInterval = 60) async throws -> Any {
        guard let url = Shell.find(tool) else { throw CleanerError("Thiếu công cụ \(tool). Cài bằng lệnh: \(installHint)") }
        let r = try await Shell.run(url, args, timeout: timeout)
        guard r.status == 0, let obj = try? PropertyListSerialization.propertyList(from: r.stdout, format: nil) else {
            throw CleanerError("Không đọc được iPhone. Hãy mở khoá máy và chọn Tin cậy. \(r.errorText.prefix(200))")
        }
        return obj
    }

    static func devices() async -> [Device] {
        guard let tool = Shell.find("idevice_id"),
              let r = try? await Shell.run(tool, ["-l"], timeout: 10) else { return [] }
        var result: [Device] = []
        for id in Set(r.text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }).sorted() where !id.isEmpty {
            let info = try? await plist("ideviceinfo", ["-u", id, "-x"], timeout: 10) as? [String: Any]
            result.append(Device(id: id, name: info?["DeviceName"] as? String ?? "iPhone/iPad", platform: .ios,
                                 state: info == nil ? .unauthorized : .ready))
        }
        return result
    }

    static func number(_ v: Any?) -> Int64 { (v as? NSNumber)?.int64Value ?? 0 }

    static func parse(disk: [String: Any], apps: [[String: Any]]) -> ScanReport {
        var report = ScanReport()
        report.total = number(disk["TotalDiskCapacity"])
        report.free = number(disk["TotalDataAvailable"])
        report.apps = apps.compactMap { a in
            guard let id = a["CFBundleIdentifier"] as? String else { return nil }
            return AppUsage(id: id, name: a["CFBundleDisplayName"] as? String ?? id,
                            appBytes: number(a["StaticDiskUsage"]), dataBytes: number(a["DynamicDiskUsage"]), cacheBytes: 0)
        }.sorted { $0.total > $1.total }
        let used = report.apps.reduce(0) { $0 + $1.total }
        report.breakdown = [NamedSize("Ứng dụng và dữ liệu", used), NamedSize("Hệ thống và khác", max(0, report.used - used))]
        report.notes = ["iOS không cho phép máy tính xoá cache hay file của ứng dụng. Hãy dọn trên iPhone: Cài đặt > Cài đặt chung > Dung lượng iPhone."]
        return report
    }

    public func scan(progress: @escaping @Sendable (String) -> Void = { _ in }) async throws -> ScanReport {
        progress("Đọc dung lượng iPhone…")
        let disk = try await Self.plist("ideviceinfo", ["-u", udid, "-q", "com.apple.disk_usage", "-x"]) as? [String: Any] ?? [:]
        guard Self.number(disk["TotalDiskCapacity"]) > 0 else { throw CleanerError("iPhone không trả về thông tin dung lượng.") }
        progress("Đọc dung lượng từng ứng dụng…")
        var failure: String?
        var apps: [[String: Any]] = []
        do {
            let keys = ["CFBundleIdentifier", "CFBundleDisplayName", "StaticDiskUsage", "DynamicDiskUsage"]
            apps = try await Self.plist("ideviceinstaller", ["-u", udid, "list", "--user", "--xml"] + keys.flatMap { ["-a", $0] },
                                        timeout: 300) as? [[String: Any]] ?? []
        } catch { failure = error.localizedDescription }
        var report = Self.parse(disk: disk, apps: apps)
        if let failure { report.notes.append("Chưa có thống kê ứng dụng: \(failure)") }
        return report
    }
}

public enum DeviceFinder {
    public static func all() async -> [Device] {
        async let ios = IOSClient.devices()
        var android: [Device] = []
        if let adb = Shell.find("adb"), let r = try? await Shell.run(adb, ["devices", "-l"], timeout: 15) {
            for d in AndroidClient.parseDevices(r.text) {
                // Tên thương mại (vd. "POCO X4 GT") dễ nhận ra hơn mã model.
                let name = d.state == .ready
                    ? (try? await Shell.run(adb, ["-s", d.id, "shell", "getprop ro.product.marketname"], timeout: 5))?
                        .text.trimmingCharacters(in: .whitespacesAndNewlines) : nil
                android.append(Device(id: d.id, name: name.flatMap { $0.isEmpty ? nil : $0 } ?? d.name, platform: .android, state: d.state))
            }
        }
        return android + (await ios)
    }
}
