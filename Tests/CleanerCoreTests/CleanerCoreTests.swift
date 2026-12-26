import XCTest
@testable import CleanerCore

final class CleanerCoreTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    lazy var classifier = Classifier(installed: ["com.app.live"], now: now)

    func file(_ path: String, _ size: Int64 = 10, days: Double = 30) -> FileEntry {
        FileEntry(path: "/sdcard/" + path, size: size, modified: now.addingTimeInterval(-days * 86_400))
    }

    func testVerdicts() {
        let cases: [(FileEntry, Classifier.Verdict)] = [
            (file("Android/data/com.app.live/cache/a/b"), .group(.appCache, key: "com.app.live")),
            (file("Android/data/com.app.live/files/save.dat", 900_000_000), .keep),
            (file("Android/obb/com.app.live/main.obb", 900_000_000), .keep),
            (file("Android/data/com.app.gone/files/x"), .group(.leftovers, key: "/sdcard/Android/data/com.app.gone")),
            (file("Android/data/.nomedia"), .keep),
            (file("Android/media/com.app.live/WhatsApp/Databases/msg.crypt15", 900_000_000), .keep),
            (file("DCIM/.thumbnails/1.jpg"), .group(.thumbnails, key: "/sdcard/DCIM/.thumbnails")),
            (file("Pictures/.thumbnails/.database_uuid"), .keep),
            (file("DCIM/.trashed-123-a.jpg"), .single(.trash)),
            (file("Download/a.crdownload"), .group(.temporary, key: "/sdcard/Download")),
            (file("Download/a.crdownload", days: 1), .user),
            (file("Documents/work.log"), .user),
            (file("MIUI/x.log"), .group(.logs, key: "/sdcard/MIUI")),
            (file("Download/a.APK"), .single(.installers)),
            (file("DCIM/Camera/a.jpg"), .user),
        ]
        for (f, want) in cases { XCTAssertEqual(classifier.verdict(f), want, f.path) }
    }

    func testUnknownPackageListNeverMeansUninstalled() {
        let v = Classifier(installed: [], now: now).verdict(file("Android/data/com.app.gone/files/x"))
        XCTAssertEqual(v, .keep)
    }

    func testUnsafePathsRejected() {
        for p in ["/sdcard/", "/sdcard/a/../../data/x", "/data/x", "/sdcard//a", "/sdcard/a\nb", "/sdcard/a/", "/sdcard/./a"] {
            XCTAssertFalse(Classifier.isDeletable(p), p)
        }
        XCTAssertTrue(Classifier.isDeletable("/sdcard/Ảnh của tôi/it's $(x).jpg"))
    }

    func testDuplicatesAlwaysKeepOneCopy() {
        let size: Int64 = 200_000_000
        let files = [file("Download/new.mp4", size, days: 100), file("Movies/old.mp4", size, days: 200), file("Movies/other.mp4", size)]
        var out = classifier.classify(files)
        XCTAssertEqual(classifier.duplicateCandidates(out).count, 3)
        classifier.finish(&out, hashes: [files[0].key: "a", files[1].key: "a", files[2].key: "b"])
        XCTAssertEqual(out.items.filter { $0.category == .duplicates }.map(\.title), ["new.mp4"])
        XCTAssertEqual(out.items.filter { $0.category == .largeFiles }.map(\.title), ["other.mp4"])
        XCTAssertEqual(out.items.count, 2, "bản giữ lại không được xuất hiện ở nhóm nào")
    }

    func testParsers() {
        let d = AndroidClient.parseDevices("List of devices attached\nadb-0x (2)._adb-tls-connect._tcp device product:x model:POCO_X4 transport_id:3\nABC\tunauthorized usb:1\n")
        XCTAssertEqual(d.map(\.id), ["adb-0x (2)._adb-tls-connect._tcp", "ABC"])
        XCTAssertEqual(d.map(\.state), [.ready, .unauthorized])
        XCTAssertEqual(d[0].name, "POCO X4")

        let files = AndroidClient.parseFiles(Data("5\t1.5\t/sdcard/a\nb\0" .utf8) + Data("7\t2.5\t/sdcard/c d\0bad\0".utf8))
        XCTAssertEqual(files.map(\.path), ["/sdcard/a\nb", "/sdcard/c d"])

        let apps = AndroidClient.parseDiskStats("Package Names: [\"a.b\",\"c.d\"]\nApp Sizes: [1,2]\nApp Data Sizes: [3,40]\nCache Sizes: [1,20]\n")
        XCTAssertEqual(apps.map(\.id), ["c.d", "a.b"])
        XCTAssertTrue(AndroidClient.parseDiskStats("Package Names: [\"a.b\"]\nApp Sizes: [1,2]\n").isEmpty)
    }

    func testQuotingRoundTripsThroughShell() async throws {
        let nasty = "/sdcard/Tiếng Việt/it's \"$(touch x)\" \u{60}id\u{60} e\u{301}.jpg"
        let sh = URL(fileURLWithPath: "/bin/sh")
        let r = try await Shell.run(sh, [], stdin: Data(("printf %s " + AndroidClient.quote(nasty) + "\n").utf8))
        XCTAssertEqual(r.stdout, Data(nasty.utf8))
    }

    func testUnicodeNormalizationKeepsFilesDistinct() {
        XCTAssertNotEqual(file("\u{e9}").key, file("e\u{301}").key)
    }

    func testIOSReport() {
        let r = IOSClient.parse(disk: ["TotalDiskCapacity": 1000, "TotalDataAvailable": 400],
                                apps: [["CFBundleIdentifier": "x.y", "StaticDiskUsage": 100, "DynamicDiskUsage": 50]])
        XCTAssertEqual(r.used, 600)
        XCTAssertEqual(r.apps.first?.total, 150)
        XCTAssertTrue(r.items.isEmpty)
    }
}
