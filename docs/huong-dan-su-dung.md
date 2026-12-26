# Hướng dẫn sử dụng

## 1. Kết nối điện thoại

**Android**

1. Vào Cài đặt > Giới thiệu điện thoại, chạm 7 lần vào Số bản dựng để mở Tuỳ chọn nhà phát triển. Trên máy Xiaomi/POCO, chạm vào Phiên bản MIUI hoặc Phiên bản OS.
2. Trong Tuỳ chọn nhà phát triển, bật **Gỡ lỗi USB**.
3. Cắm cáp, mở khoá điện thoại và chọn **Cho phép**.

**iPhone/iPad**

1. Cài công cụ: `brew install libimobiledevice ideviceinstaller`, rồi mở lại app.
2. Cắm cáp, mở khoá và chọn **Tin cậy**.

Thiết bị tự hiện ở cột bên trái sau vài giây.

## 2. Quét

Chọn thiết bị rồi bấm **Quét**. Bước này chỉ đọc, không xoá gì. Nếu có nhiều file lớn cần so trùng, quét sẽ lâu hơn.

- **Gợi ý dọn**: các mục có thể xoá. Bấm mũi tên để xem từng mục trong nhóm.
- **Thống kê**: thư mục và ứng dụng chiếm nhiều nhất. Nút **Mở trên máy** mở trang cài đặt của ứng dụng đó trên điện thoại Android, nơi bạn có thể xoá cache riêng hoặc gỡ ứng dụng.

## 3. Chọn mục cần xoá

**An toàn để xoá** (được chọn sẵn)

| Nhóm | Nội dung |
|---|---|
| Cache ứng dụng | Dữ liệu tạm, ứng dụng tự tạo lại khi cần |
| Ảnh thu nhỏ | Bản xem trước của ảnh và video, không phải ảnh gốc |
| File tạm, tải dở | Không thay đổi hơn 7 ngày |
| File log | Cũ hơn 7 ngày |

**Cần xem kỹ** (không chọn sẵn)

| Nhóm | Lưu ý |
|---|---|
| Thùng rác | File bạn đã xoá nhưng máy còn giữ |
| Dữ liệu app đã gỡ | Có thể còn ảnh hoặc bản sao lưu cũ |
| File cài đặt APK | Thường không cần sau khi đã cài |
| File trùng lặp | Nội dung giống hệt nhau, luôn giữ lại một bản |
| File lớn | Từ 100 MB, có thể là video bạn cần |
| Tải về đã cũ | Nằm trong Download hơn 90 ngày |

## 4. Xoá

Bấm **Xoá mục đã chọn…** rồi xác nhận. **File đã xoá không khôi phục được**, nên hãy sao lưu trước những gì quan trọng.

Lần đầu dùng, hãy thử với riêng nhóm Ảnh thu nhỏ để xem kết quả.

Sau khi xoá, app báo dung lượng thật sự trống thêm. Con số này có thể khác ước tính, vì điện thoại vẫn đang ghi dữ liệu và thống kê cache của Android không phải tức thời.

## iPhone

iOS không cho máy tính xoá cache hay file của ứng dụng, nên app chỉ hiện thống kê. Dung lượng trống có thể chênh so với số trong Cài đặt của iPhone. Để dọn, vào **Cài đặt > Cài đặt chung > Dung lượng iPhone** trên máy.

## Xử lý sự cố

| Hiện tượng | Cách xử lý |
|---|---|
| Không thấy thiết bị | Dùng cáp có truyền dữ liệu, mở khoá máy, cắm lại. Xem góc dưới bên trái app có báo thiếu công cụ không |
| "Chưa cho phép" | Mở khoá điện thoại và chọn Cho phép hoặc Tin cậy |
| Quét lại vẫn thấy cache lớn như cũ | Android chỉ cập nhật thống kê khoảng mỗi ngày một lần. Xem dung lượng trống để biết kết quả thật |
| "chưa rõ dung lượng" ở mục cache | Android chưa tạo thống kê theo ứng dụng. Vẫn dọn được |
| Không liệt kê được file nào | Mở khoá máy rồi quét lại. Cần Android 10 trở lên |
| "Bỏ qua N file" | File đã thay đổi sau khi quét nên app không xoá. Quét lại nếu cần |
