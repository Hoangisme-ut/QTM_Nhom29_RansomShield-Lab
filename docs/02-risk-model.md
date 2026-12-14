# 02 · Mô hình rủi ro

Thang điểm đề xuất trước diễn tập. L là khả năng xảy ra và I là tác động, từ 1 thấp đến 5 cao. Điểm bằng L × I. Các mức còn lại giả định biện pháp hoạt động đúng. Chủ sở hữu cần cập nhật khi có evidence. Phạm vi là lab một host, tài khoản cục bộ, tệp nhỏ, không có bản sao ngoài địa điểm.

| Tình huống | L×I | Kiểm soát và phần còn lại | L×I còn lại | Owner | Xác minh |
|---|---|---|---|---|---|
| Ghi trái phép | 3×4=12 | Share và NTFS, ACL có thể bị đổi sai | 1×4=4 | TV1 | TC01/02 · E02/04 |
| Đổi tên đuôi cấm | 3×3=9 | FSRM active, chỉ xét tên | 1×3=3 | TV1 | TC03/04 · E03 |
| Đổi nội dung cùng tên | 4×4=16 | Audit và FIM, có thể dưới ngưỡng | 3×3=9 | TV2 | TC05 · E04/05 |
| Vượt dung lượng | 3×3=9 | Hard quota chỉ ở QuotaTest | 1×3=3 | TV1 | TC06 · E03 |
| Tiếp tục ghi qua SMB | 3×4=12 | Chặn CL01, có độ trễ khi xử lý | 2×3=6 | TV1 | TC07 · E08 |
| Truy cập repo | 3×5=15 | Pull tách mạng và tài khoản, root BK01 còn quyền | 1×5=5 | TV3 | TC08 · E01/06 |
| Restore thiếu phiên bản hoặc ACL | 3×5=15 | Kiểm kê, áp lại quyền, có thể mất bản sau B0 | 2×4=8 | TV3 | TC09/12 · E07/09/11 |
| Mất host dùng chung | 2×5=10 | Cần bản độc lập đã thử khôi phục | 2×5=10 | TV3 | TC10 · ghi giới hạn |
