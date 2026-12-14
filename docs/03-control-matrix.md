# 03 · Ma trận kiểm soát và quyết định

| Giai đoạn phòng thủ | Biện pháp | Quan sát và tiêu chí |
|---|---|---|
| Phòng ngừa truy cập và thực thi | Tài khoản riêng, đặc quyền tối thiểu, kiểm soát ứng dụng theo danh sách cho phép nếu triển khai | TC01/02/08. Kiểm tra quyền thực tế. Application control là đề xuất bổ sung, không tính điểm khi chưa cấu hình. |
| Giới hạn phạm vi ảnh hưởng | Phân đoạn, FSRM và hard quota | TC03/04/06. Cùng fixture, run độc lập, thu log và hash. |
| Phát hiện thay đổi dữ liệu | SACL + audit chi tiết share + checksum | TC05/11. Đối chiếu actor, đường dẫn, giờ và kết quả ghi. |
| Ứng phó | TV2 xác minh, TV1 chặn SMB đúng CL01 | TC07. Kiểm tra kết nối mới của CL01 và quyền đọc CL02. |
| Phục hồi | Pull chỉ đọc, snapshot đã định danh, kiểm tra repo, hash, ACL, quyền thực tế | TC09/12. Chỉ công bố vùng sạch đã xác minh. |
| Rút kinh nghiệm | Tổng hợp timeline, evidence, PIR | TC10. Ghi thiếu sót, owner và thời hạn. |

M0 giữ phân đoạn, ACL, backup, audit và screen passive. M1 chuyển sang active và thêm quota riêng. M2 thêm FIM và cô lập. M3 thêm restore có xác minh. Giữ dữ liệu, cách đo và thao tác tương đương khi so sánh. Nếu đủ thời gian, lặp ít nhất ba run độc lập. Không suy rộng từ một phép thử nhỏ sang mọi loại ransomware.

TV3 xem xét 3-2-1 gồm ba bản, hai loại phương tiện, một bản ngoài địa điểm. Có thể bổ sung bản offline ngắt kết nối hoặc kho bất biến có chính sách lưu giữ. Snapshot VMware chỉ phục vụ rollback cấu hình. Repo Restic local vẫn chịu rủi ro mất host và quyền quản trị BK01.

TV2 quản lý chuỗi bàn giao. Băm bản gốc khi thu, khóa quyền, ghi người thu, nguồn và UTC. Xác minh lại hash khi chuyển giao, ghi người nhận, thời điểm và mục đích trong timeline. Che thông tin nhạy cảm trên bản sao riêng.
