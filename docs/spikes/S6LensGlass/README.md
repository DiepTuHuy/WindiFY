# S6: Liquid Glass tự dựng (Swift + Metal + ScreenCaptureKit)

Bản mẫu cho thấy có thể tự làm kính "bẻ cong ánh sáng" trên BẤT KỲ hình nào nằm phía sau cửa sổ, không phụ thuộc kính của hệ thống.

Build + chạy (cần quyền Ghi màn hình cho app chạy lệnh, ví dụ Terminal/VS Code):

    swiftc -O -o lens main.swift -framework Metal -framework MetalKit -framework ScreenCaptureKit -framework AppKit -framework QuartzCore
    LENS_SECS=15 ./lens 46 80 2.2      # tham số: độ lệch (px), bề rộng dải khúc xạ (px), bán kính mờ (px)

Cách làm: SCStream chụp vùng phía sau cửa sổ (loại trừ chính cửa sổ) -> texture Metal -> fragment shader tính khoảng cách có dấu (SDF) tới mép hình,
lấy mẫu lệch theo pháp tuyến (khúc xạ), tán sắc nhẹ R/B, mờ đĩa 12 điểm, viền sáng từ trên-trái, gradient đen ở trên.
Đo: ~53 fps, ~70 MB RSS cho vùng 560x200 pt. Lưu ý giữ tham chiếu SCStream (biến toàn cục), nếu không stream dừng và không có khung nào.
