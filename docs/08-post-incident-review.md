# 08 · Diễn tập và đánh giá sau sự cố

## Tabletop

1. TV2 thông báo nội bộ đây là diễn tập, nêu run, UTC, đường dẫn ảnh hưởng, ngưỡng và chứng cứ. Xác định điểm chưa rõ, đề nghị TV1 xác minh CL01.
2. TV1 đối chiếu IP, user và session. Ghi quyết định cô lập SMB, người duyệt, kết quả xác nhận từ cả hai client và các thao tác đã xảy ra trước cô lập.
3. TV3 đề xuất snapshot sạch và tuổi điểm phục hồi, nêu khả năng thiếu phiên bản hợp lệ. Xin duyệt restore sang vùng mới. Báo cáo kiểm kê, hash và giới hạn ACL.
4. TV1 kiểm tra quyền và CL02. TV2 công bố phạm vi dịch vụ đã xác minh, cập nhật timeline và ghi người phê duyệt kết thúc hoặc giữ cô lập.

## Biên bản sau run

- Run, mode, người tham dự, UTC, phạm vi, giả định và mục tiêu đã chốt · …
- Diễn biến, nguyên nhân đã xác minh, tác động, thao tác bị chặn, điều chưa biết · …
- Kiểm soát đạt, không đạt, BLOCKED và liên kết evidence trước/sau · …
- Detection, containment, RPO/RTO, tỷ lệ ảnh hưởng, checksum và phiên bản thiếu · …
- Bàn giao bằng chứng, hash gốc, bản che thông tin và lịch sử truy cập · …
- Giới hạn cần đánh giá gồm một host, fixture nhỏ, FSRM theo tên, FIM theo lượt, ACL áp lại, repo local và độ lệch đồng hồ.

| Hành động cải tiến | Owner | Hạn UTC | Cách kiểm tra lại | Trạng thái |
|---|---|---|---|---|
| | | | | |
