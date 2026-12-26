import CleanerCore
import SwiftUI

@main
struct PhoneCleanerApp: App {
    @StateObject private var model = AppModel()

    init() { NSApplication.shared.setActivationPolicy(.regular) }

    var body: some Scene {
        Window("Phone Cleaner", id: "main") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 860, minHeight: 560)
                .task { await model.watchDevices() }
        }
        .defaultSize(width: 1040, height: 720)
    }
}

struct ContentView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        NavigationSplitView {
            List(selection: $model.deviceID) {
                Section("Thiết bị") {
                    ForEach(model.devices) { d in
                        Label {
                            VStack(alignment: .leading) {
                                Text(d.name)
                                Text(d.state == .ready ? d.platform.rawValue : d.state == .offline ? "Mất kết nối" : "Chưa cho phép")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        } icon: { Image(systemName: d.platform == .ios ? "iphone" : "candybarphone") }
                        .tag(d.id)
                    }
                }
            }
            .disabled(model.isBusy)
            .navigationSplitViewColumnWidth(min: 200, ideal: 230)
            .safeAreaInset(edge: .bottom) { ToolHints().padding() }
        } detail: {
            if let d = model.device {
                DeviceView(device: d)
            } else {
                ContentUnavailableView("Chưa có thiết bị", systemImage: "cable.connector",
                    description: Text("Cắm điện thoại bằng cáp USB.\nAndroid: bật Gỡ lỗi USB trong Tuỳ chọn nhà phát triển.\niPhone: mở khoá và chọn Tin cậy."))
            }
        }
    }
}

struct ToolHints: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !model.hasADB { hint("Để dùng với Android:", "brew install android-platform-tools") }
            if !model.hasIOSTools { hint("Để đọc iPhone:", IOSClient.installHint) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private func hint(_ title: String, _ command: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(command).font(.caption.monospaced()).textSelection(.enabled)
        }
    }
}

struct DeviceView: View {
    enum Tab { case clean, stats }
    @EnvironmentObject var model: AppModel
    let device: Device
    @State private var tab = Tab.clean
    @State private var confirming = false

    var body: some View {
        VStack(spacing: 0) {
            if let error = model.error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10).background(.red.opacity(0.12))
            }
            if let progress = model.progress {
                HStack { ProgressView().controlSize(.small); Text(progress); Spacer() }.padding(10).background(.bar)
            }
            content
        }
        .navigationTitle(device.name)
        .toolbar {
            Button { Task { await model.scan() } } label: { Label("Quét", systemImage: "magnifyingglass").labelStyle(.titleAndIcon) }
                .disabled(model.isBusy || device.state != .ready)
        }
        .confirmationDialog("Xoá \(model.selected.count) mục (khoảng \(formatBytes(model.selectedBytes))) khỏi \(device.name)?",
                            isPresented: $confirming) {
            Button("Xoá", role: .destructive) { Task { await model.clean() } }
            Button("Huỷ", role: .cancel) {}
        } message: {
            let risky = model.selectedItems.filter { !$0.category.isSafe }.count
            Text(risky > 0 ? "Có \(risky) mục thuộc nhóm cần xem kỹ. File đã xoá không khôi phục được."
                           : "Chỉ gồm cache và file tạm. File đã xoá không khôi phục được.")
        }
    }

    @ViewBuilder private var content: some View {
        if let report = model.report {
            StorageHeader(report: report).padding()
            if let result = model.result { ResultBanner(result: result).padding([.horizontal, .bottom]) }
            if device.platform == .android {
                Picker("", selection: $tab) {
                    Text("Gợi ý dọn").tag(Tab.clean)
                    Text("Thống kê").tag(Tab.stats)
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 260).padding(.bottom, 10)
            }
            Divider()
            if device.platform == .android && tab == .clean {
                SuggestionList(report: report)
                Divider()
                HStack {
                    Text("Đã chọn \(model.selected.count) mục, khoảng \(formatBytes(model.selectedBytes))").monospacedDigit()
                    Spacer()
                    Button("Xoá mục đã chọn…") { confirming = true }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.selected.isEmpty || model.isBusy)
                }.padding()
            } else {
                StatsView(report: report, platform: device.platform)
            }
        } else if device.state != .ready {
            ContentUnavailableView("Chưa truy cập được thiết bị", systemImage: "lock.iphone",
                description: Text(device.platform == .android ? "Mở khoá điện thoại và chọn Cho phép gỡ lỗi USB. Nếu vẫn không được, hãy cắm lại cáp."
                                                              : "Mở khoá iPhone và chọn Tin cậy máy tính này."))
        } else {
            ContentUnavailableView {
                Label("Sẵn sàng quét", systemImage: "internaldrive")
            } description: {
                Text(device.platform == .android ? "Việc quét chỉ đọc, không xoá gì." : "iPhone chỉ cho xem thống kê. Việc xoá cần làm trên máy.")
            } actions: {
                Button("Quét thiết bị") { Task { await model.scan() } }.buttonStyle(.borderedProminent).disabled(model.isBusy)
            }
        }
    }
}

struct StorageHeader: View {
    let report: ScanReport
    @Environment(\.colorScheme) private var scheme

    private func color(_ i: Int) -> Color {
        let light: [UInt32] = [0x257de0, 0xf47230, 0x00b894, 0xf2a600], dark: [UInt32] = [0x338ced, 0xe76624, 0x00a888, 0xd28e05]
        guard i < 4, report.breakdown[i].name != "Hệ thống và khác" else { return .gray }
        let v = (scheme == .dark ? dark : light)[i]
        return Color(red: Double(v >> 16) / 255, green: Double((v >> 8) & 255) / 255, blue: Double(v & 255) / 255)
    }

    var body: some View {
        // Số liệu ứng dụng có thể cũ hơn dung lượng thật; co theo tổng để thanh không tràn.
        let sum = report.breakdown.reduce(0) { $0 + $1.bytes }
        let scale = Double(max(report.total, sum + report.free, 1))
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(formatBytes(report.free)) trống").font(.title2.weight(.semibold))
                Text("trên tổng \(formatBytes(report.total))").foregroundStyle(.secondary)
                Spacer()
                if report.fileCount > 0 { Text("Đã quét \(report.fileCount) file").foregroundStyle(.secondary) }
            }
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(Array(report.breakdown.enumerated()), id: \.offset) { i, part in
                        if part.bytes > 0 {
                            Rectangle().fill(color(i))
                                .frame(width: max(2, (geo.size.width - 12) * Double(part.bytes) / scale))
                                .help("\(part.name): \(formatBytes(part.bytes))")
                        }
                    }
                    Rectangle().fill(.quaternary).help("Trống: \(formatBytes(report.free))")
                }
            }
            .frame(height: 16).clipShape(RoundedRectangle(cornerRadius: 4))
            HStack(spacing: 16) {
                ForEach(Array(report.breakdown.enumerated()), id: \.offset) { i, part in
                    HStack(spacing: 5) {
                        Circle().fill(color(i)).frame(width: 8, height: 8)
                        Text(part.name).foregroundStyle(.secondary)
                        Text(formatBytes(part.bytes))
                    }.font(.caption)
                }
            }
        }
    }
}

struct ResultBanner: View {
    let result: CleanResult
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Trống thêm \(formatBytes(result.freed)): đã xoá \(result.deletedFiles) file\(result.trimmedCaches ? ", đã dọn cache riêng của ứng dụng" : "").",
                  systemImage: result.failures.isEmpty ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
            if result.skipped > 0 {
                Text("Bỏ qua \(result.skipped) file đã thay đổi kể từ lúc quét.").font(.caption).foregroundStyle(.secondary)
            }
            if !result.failures.isEmpty {
                DisclosureGroup("\(result.failures.count) mục không xoá được") {
                    ScrollView { Text(result.failures.joined(separator: "\n")).font(.caption).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                        .frame(maxHeight: 100)
                }.font(.caption)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }
}

struct SuggestionList: View {
    @EnvironmentObject var model: AppModel
    let report: ScanReport
    @State private var expanded: Set<JunkCategory> = []

    var body: some View {
        let groups = Dictionary(grouping: report.items, by: \.category)
        if groups.isEmpty {
            ContentUnavailableView("Không còn gì để dọn", systemImage: "sparkles")
        } else {
            List {
                section("An toàn để xoá", JunkCategory.allCases.filter(\.isSafe), groups)
                section("Cần xem kỹ", JunkCategory.allCases.filter { !$0.isSafe }, groups)
            }
            .disabled(model.isBusy)
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ categories: [JunkCategory], _ groups: [JunkCategory: [CleanItem]]) -> some View {
        let present = categories.filter { groups[$0] != nil }
        if !present.isEmpty {
            Section(title) {
                ForEach(present) { c in
                    let items = groups[c] ?? []
                    DisclosureGroup(isExpanded: Binding(get: { expanded.contains(c) },
                                                        set: { if $0 { expanded.insert(c) } else { expanded.remove(c) } })) {
                        ForEach(items) { item in
                            Toggle(isOn: binding([item])) { row(item.title, item.detail, item.bytes) }
                        }
                    } label: {
                        Toggle(isOn: binding(items)) {
                            row("\(c.title) (\(items.count))", c.advice, items.reduce(0) { $0 + $1.bytes }).fontWeight(.medium)
                        }
                    }
                }
            }
        }
    }

    private func binding(_ items: [CleanItem]) -> Binding<Bool> {
        let ids = items.map(\.id)
        return Binding(get: { ids.allSatisfy(model.selected.contains) },
                       set: { if $0 { model.selected.formUnion(ids) } else { model.selected.subtract(ids) } })
    }

    private func row(_ title: String, _ detail: String, _ bytes: Int64) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).lineLimit(1).truncationMode(.middle)
                Text(detail).font(.caption).fontWeight(.regular).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).help(detail)
            }
            Spacer()
            Text(formatBytes(bytes)).monospacedDigit()
        }.padding(.vertical, 2)
    }
}

struct StatsView: View {
    @EnvironmentObject var model: AppModel
    let report: ScanReport
    let platform: Platform

    var body: some View {
        List {
            if !report.notes.isEmpty {
                Section("Lưu ý") { ForEach(report.notes, id: \.self) { Text($0).textSelection(.enabled) } }
            }
            if !report.folders.isEmpty {
                Section("Thư mục lớn nhất") {
                    ForEach(report.folders.prefix(15)) { bar($0.name, nil, $0.bytes, report.folders[0].bytes) }
                }
            }
            if !report.apps.isEmpty {
                Section("Ứng dụng chiếm nhiều nhất") {
                    ForEach(report.apps.prefix(40)) { app in
                        HStack {
                            bar(app.name, "Ứng dụng \(formatBytes(app.appBytes)) · dữ liệu \(formatBytes(app.dataBytes))"
                                + (app.cacheBytes > 0 ? " (gồm cache \(formatBytes(app.cacheBytes)))" : ""), app.total, report.apps[0].total)
                            if platform == .android {
                                Button("Mở trên máy") { Task { await model.openSettings(app.id) } }
                                    .help("Mở trang cài đặt của ứng dụng trên điện thoại để gỡ hoặc xoá dữ liệu")
                                    .disabled(model.isBusy)
                            }
                        }
                    }
                }
            }
        }
    }

    private func bar(_ name: String, _ detail: String?, _ bytes: Int64, _ largest: Int64) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack { Text(name).lineLimit(1); Spacer(); Text(formatBytes(bytes)).monospacedDigit() }
            GeometryReader { geo in
                RoundedRectangle(cornerRadius: 3).fill(Color.accentColor)
                    .frame(width: max(2, geo.size.width * Double(bytes) / Double(max(largest, 1))))
            }.frame(height: 6)
            if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
        }.padding(.vertical, 2)
    }
}
