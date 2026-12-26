# Phone Cleaner

App macOS quét bộ nhớ điện thoại cắm vào máy Mac, thống kê dung lượng và gợi ý file rác để xoá.

| | Android 10 trở lên | iPhone/iPad |
|---|---|---|
| Dung lượng, ứng dụng chiếm nhiều nhất | Có | Có |
| Quét file, thư mục | Toàn bộ `/sdcard` | Không |
| Xoá cache, file rác | Có | Không |

## Bắt đầu nhanh

Cần macOS 14 trở lên và Xcode.

```sh
./scripts/build-app.sh
open dist/PhoneCleaner.app
```

Công cụ đi kèm, tuỳ loại điện thoại:

```sh
brew install android-platform-tools              # Android; bỏ qua nếu đã có Android SDK
brew install libimobiledevice ideviceinstaller   # iPhone/iPad
```

## Tài liệu

- [Hướng dẫn sử dụng](docs/huong-dan-su-dung.md): kết nối điện thoại, quét, xoá, xử lý sự cố
- [Tài liệu kỹ thuật](docs/ky-thuat.md): kiến trúc, quy tắc phân loại, cơ chế an toàn, cách phát triển tiếp
