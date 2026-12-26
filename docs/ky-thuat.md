# Tài liệu kỹ thuật

## Cấu trúc

| Đường dẫn | Vai trò |
|---|---|
| `Sources/CleanerCore/Shell.swift` | Tìm và chạy công cụ dòng lệnh, có thời gian chờ |
| `Sources/CleanerCore/Models.swift` | Kiểu dữ liệu, tên và lời khuyên của từng nhóm |
| `Sources/CleanerCore/Classifier.swift` | Quy tắc phân loại. Không gọi thiết bị nên test được độc lập |
| `Sources/CleanerCore/AndroidClient.swift` | Quét và xoá qua adb |
| `Sources/CleanerCore/IOSClient.swift` | Thống kê iPhone; `DeviceFinder` dò mọi thiết bị |
| `Sources/PhoneCleaner/` | Giao diện SwiftUI, trạng thái nằm trong `AppModel` |
| `Sources/cleaner-cli/` | Bản dòng lệnh, dùng chung phần lõi |
| `Tests/CleanerCoreTests/` | Unit test |
| `scripts/build-app.sh` | Đóng gói và ký ad hoc `dist/PhoneCleaner.app` |

Dự án dùng Swift Package Manager, không có thư viện Swift bên thứ ba. App không bật sandbox vì phải chạy adb và libimobiledevice.

## Luồng quét Android

| Bước | Lệnh trên điện thoại |
|---|---|
| Dung lượng | `df -k /sdcard` |
| Ứng dụng đã cài | `pm list packages -u` |
| Dung lượng từng ứng dụng | `dumpsys diskstats` |
| Liệt kê file | `find /sdcard/ -type f -printf`, ngăn cách bằng ký tự NUL |
| Tìm file trùng | `md5sum` cho các file từ 5 MB có cùng kích thước |

Trong `diskstats`, dung lượng dữ liệu đã gồm cache. Cache lại gồm cả phần nằm trên `/sdcard`, nên code trừ phần này ra để không tính hai lần.

## Quy tắc phân loại

Mỗi file chỉ thuộc một nhóm. Quy tắc khớp trước được áp dụng:

1. Đường dẫn không hợp lệ hoặc file `.nomedia`: bỏ qua.
2. Trong `Android/data`, `obb`, `media`:
   - ứng dụng không còn cài: **dữ liệu app đã gỡ**
   - `Android/data/<app>/cache`: **cache**
   - phần còn lại của `data` và `obb`: bỏ qua. Riêng `media` xét tiếp các quy tắc dưới.
3. Thư mục `databases`, `backup`, `backups`: bỏ qua, vì có thể là bản sao lưu tin nhắn.
4. Thư mục thùng rác hoặc file `.trashed-*`: **thùng rác**.
5. Thư mục `.thumbnails`, `.mediathumbs`, `.thumbs`: **ảnh thu nhỏ**. File ẩn bên trong được giữ, vì đó là chỉ mục của Android.
6. File tải dở cũ hơn 7 ngày: **file tạm**.
7. `.tmp`, `.temp`, `.log` hoặc thư mục `debug_log`, cũ hơn 7 ngày: **file tạm** hoặc **log**. Không áp dụng trong Documents, Download, DCIM, Pictures.
8. `.apk`, `.apks`, `.xapk`, `.apkm`: **file cài đặt**.
9. Còn lại, theo thứ tự: **trùng lặp**, **file lớn** (từ 100 MB), **tải về cũ** (hơn 90 ngày).

Các ngưỡng nằm trong `Classifier.swift`. Khi thêm nhóm mới, sửa `JunkCategory` trong `Models.swift`: các nhóm khai báo từ đầu đến `logs` được coi là an toàn và **được chọn sẵn để xoá**.

## Cơ chế an toàn khi xoá

Giữ nguyên các điểm sau khi sửa code:

- Chỉ dùng `rm -f --` trên từng file đã liệt kê, không bao giờ dùng `rm -r`.
- `Classifier.isDeletable` chỉ nhận đường dẫn dưới `/sdcard/`, không có `..` hay ký tự điều khiển.
- Ngay trước khi xoá, kiểm tra lại kích thước. File đã đổi thì bỏ qua.
- Bản trùng chỉ bị xoá khi bản giữ lại vẫn còn. Bản giữ lại không xuất hiện ở nhóm nào khác.
- Nếu không đọc được danh sách ứng dụng, không kết luận ứng dụng nào đã gỡ.
- Sau khi xoá, kiểm tra lại từng file rồi mới báo thành công.

## Những điểm dễ vấp

- **Không dùng `pm clear --cache-only`.** adb thiếu quyền `INTERNAL_DELETE_CACHE_FILES` nên Android bỏ qua yêu cầu và lệnh treo vô hạn. Đã gặp trên máy ảo.
- **`pm trim-caches` nhận mức trống cần đạt**, không phải số byte cần xoá. Code truyền dung lượng trống hiện tại cộng cache ước tính, để Android không dọn sang thứ khác. Khi chưa rõ dung lượng cache, code truyền một mức rất lớn.
- **Gửi tên file qua stdin, không qua tham số.** `Process` trên macOS có thể đổi cách mã hoá dấu tiếng Việt (NFC sang NFD), làm sai tên file.
- **So sánh đường dẫn bằng `FileEntry.key`** (theo byte). `String` của Swift coi NFC và NFD là một, còn Android coi là hai file.
- **Mã thiết bị qua Wi-Fi có thể chứa dấu cách**, nên không tách kết quả `adb devices` theo khoảng trắng.

## iPhone

App chạy `idevice_id`, `ideviceinfo` (miền `com.apple.disk_usage`) và `ideviceinstaller list`. Tất cả đều chỉ đọc.

**Cần kiểm tra thêm:** iOS trả về hai số dung lượng trống. Trên máy đã thử, `TotalDataAvailable` là 226 GB còn `AmountDataAvailable` là 206 GB. App đang dùng số đầu, nên có thể hiện trống nhiều hơn so với Cài đặt trên iPhone. Hãy đối chiếu với màn hình Dung lượng iPhone trước khi quyết định đổi.

Nếu không jailbreak, máy tính không truy cập được cache của ứng dụng. Các hướng mở rộng khả thi, **chưa làm**:

- quét và xoá ảnh, video
- quản lý file của ứng dụng có bật chia sẻ file
- xoá log lỗi
- gỡ ứng dụng

## Phát triển và kiểm thử

```sh
swift build
swift test
swift run cleaner-cli devices
swift run cleaner-cli scan <id>               # chỉ đọc
swift run cleaner-cli clean-safe <id> --yes   # XOÁ NGAY toàn bộ nhóm an toàn, không hỏi lại
```

Đặt `<id>` trong dấu nháy nếu có dấu cách. Hãy thử việc xoá trên máy ảo ở chế độ `-read-only`, vì mọi thay đổi sẽ mất khi tắt:

```sh
~/Library/Android/sdk/emulator/emulator -avd <tên máy ảo> -read-only -no-snapshot -port 5580
swift run cleaner-cli clean-safe emulator-5580 --yes
```

### Đã kiểm thử đến đâu

| Phần | Trạng thái |
|---|---|
| Phân loại, đọc kết quả lệnh, xử lý tên file | Có unit test |
| Quét Android | Đã chạy trên POCO X4 GT (Android 13) và máy ảo |
| Xoá file Android | Đã chạy trên máy ảo, chưa chạy trên điện thoại thật |
| Dọn cache riêng | Đã chạy trên máy ảo với mức trống cố định, chưa chạy với mức tính theo ước tính |
| Nút xoá trong giao diện | Chưa thử; dùng chung mã với bản dòng lệnh |
| Thống kê iPhone | Đã chạy trên iPhone 11 Pro (iOS 27.2.1) bằng bản dòng lệnh, libimobiledevice 1.4.0 và ideviceinstaller 1.2.0 |
