import Foundation

public struct CleanerError: LocalizedError {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

public struct CommandResult {
    public let status: Int32
    public let stdout: Data
    public let stderr: Data
    public var text: String { String(decoding: stdout, as: UTF8.self) }
    public var errorText: String {
        let s = String(decoding: stderr, as: UTF8.self) + text
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public enum Shell {
    /// Tìm công cụ dòng lệnh; app mở từ Finder không có PATH của shell nên phải dò trực tiếp.
    public static func find(_ tool: String) -> URL? {
        let env = ProcessInfo.processInfo.environment
        var dirs = (env["PATH"] ?? "").split(separator: ":").map(String.init)
        for key in ["ANDROID_HOME", "ANDROID_SDK_ROOT"] {
            if let sdk = env[key] { dirs.append(sdk + "/platform-tools") }
        }
        dirs += [NSHomeDirectory() + "/Library/Android/sdk/platform-tools",
                 "/opt/homebrew/bin", "/usr/local/bin"]
        return dirs.map { URL(fileURLWithPath: $0).appendingPathComponent(tool) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    public static func run(_ tool: URL, _ args: [String], stdin: Data? = nil,
                           timeout: TimeInterval = 60) async throws -> CommandResult {
        try await withCheckedThrowingContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                cont.resume(with: Result { try runSync(tool, args, stdin: stdin, timeout: timeout) })
            }
        }
    }

    private static func runSync(_ tool: URL, _ args: [String], stdin: Data?,
                                timeout: TimeInterval) throws -> CommandResult {
        let p = Process()
        let out = Pipe(), err = Pipe(), input = Pipe()
        p.executableURL = tool
        p.arguments = args
        p.standardOutput = out
        p.standardError = err
        p.standardInput = stdin == nil ? FileHandle.nullDevice : input
        try p.run()

        let lock = NSLock()
        var timedOut = false
        let killer = DispatchWorkItem {
            lock.lock(); timedOut = true; lock.unlock()
            p.terminate()
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)

        // Đọc/ghi song song để không pipe nào đầy gây treo.
        var errData = Data()
        let group = DispatchGroup()
        DispatchQueue.global().async(group: group) {
            errData = err.fileHandleForReading.readDataToEndOfFile()
        }
        if let stdin {
            let handle = input.fileHandleForWriting
            _ = fcntl(handle.fileDescriptor, F_SETNOSIGPIPE, 1)
            DispatchQueue.global().async(group: group) {
                try? handle.write(contentsOf: stdin)
                try? handle.close()
            }
        }
        let outData = out.fileHandleForReading.readDataToEndOfFile()
        group.wait()
        p.waitUntilExit()
        killer.cancel()
        lock.lock(); defer { lock.unlock() }
        if timedOut { throw CleanerError("Lệnh quá thời gian chờ (\(Int(timeout)) giây). Kiểm tra lại kết nối thiết bị.") }
        return CommandResult(status: p.terminationStatus, stdout: outData, stderr: errData)
    }
}
