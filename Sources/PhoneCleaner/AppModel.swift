import CleanerCore
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    @Published var devices: [Device] = []
    @Published var deviceID: Device.ID? {
        didSet { if oldValue != deviceID { report = nil; result = nil; error = nil; selected = [] } }
    }
    @Published var report: ScanReport?
    @Published var selected: Set<Int> = []
    @Published var progress: String?
    @Published var result: CleanResult?
    @Published var error: String?

    let hasADB = Shell.find("adb") != nil
    let hasIOSTools = Shell.find("idevice_id") != nil

    var device: Device? { devices.first { $0.id == deviceID } }
    var selectedItems: [CleanItem] { report?.items.filter { selected.contains($0.id) } ?? [] }
    var selectedBytes: Int64 { selectedItems.reduce(0) { $0 + $1.bytes } }
    var isBusy: Bool { progress != nil }

    func watchDevices() async {
        while !Task.isCancelled {
            if !isBusy {
                let found = await DeviceFinder.all()
                // Không đổi lựa chọn khi đang quét/dọn, kể cả khi việc đó bắt đầu trong lúc dò.
                if !isBusy {
                    if found != devices { devices = found }
                    if deviceID == nil || device == nil { deviceID = found.first?.id }
                }
            }
            try? await Task.sleep(for: .seconds(4))
        }
    }

    private func android(_ d: Device) throws -> AndroidClient {
        guard let adb = Shell.find("adb") else { throw CleanerError("Không tìm thấy adb. Cài bằng lệnh: brew install android-platform-tools") }
        return AndroidClient(adb: adb, serial: d.id)
    }

    private func perform(_ label: String, _ work: (@escaping @Sendable (String) -> Void) async throws -> Void) async {
        guard !isBusy else { return }
        progress = label
        error = nil
        do {
            try await work { text in
                Task { @MainActor in if self.progress != nil { self.progress = text } }
            }
        } catch { self.error = error.localizedDescription }
        progress = nil
    }

    func scan() async {
        guard let d = device else { return }
        await perform("Bắt đầu quét…") { update in
            let r = d.platform == .android
                ? try await android(d).scan(progress: update)
                : try await IOSClient(udid: d.id).scan(progress: update)
            report = r
            result = nil
            selected = Set(r.items.filter { $0.category.isSafe }.map(\.id))
        }
    }

    func clean() async {
        guard let d = device, d.platform == .android else { return }
        let items = selectedItems
        await perform("Chuẩn bị dọn…") { update in
            let r = try await android(d).clean(items, progress: update)
            result = r
            // Kích thước cache cũ không còn đúng, nên bỏ các mục đã xử lý thay vì hiện lại.
            let done = Set(items.map(\.id))
            report?.items.removeAll { done.contains($0.id) }
            report?.free += r.freed
            selected = []
        }
    }

    func openSettings(_ package: String) async {
        guard let d = device else { return }
        do { try await android(d).openAppSettings(package) } catch { self.error = error.localizedDescription }
    }
}
