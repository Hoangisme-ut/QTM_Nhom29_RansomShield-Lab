# RansomShield-Lab · Đề tài 29

Thực hành phòng thủ trên bốn máy ảo VMware với 20 tệp Work và một sentinel Protected. Kịch bản duy nhất tự động ghi vào Work là nối một dòng văn bản lành tính vào ba fixture xác định trước. Không dùng mã độc hoặc tác động lên dữ liệu thật.

**Phạm vi** · Chỉ triển khai trên VM được phép, mạng riêng, có người kiểm tra từng bước. Không chạy script vận hành trên host. Không để NAT, Bridged, thư mục dùng chung VMware hoặc đồng bộ clipboard khi thử nghiệm. Dùng tài khoản thường trên CL01. Không đưa mật khẩu, log thô, EVTX hoặc bản sao dữ liệu vào Git.

## Bắt đầu

1. Xem [sơ đồ và địa chỉ](docs/01-topology.md), [rủi ro](docs/02-risk-model.md), [ma trận kiểm soát](docs/03-control-matrix.md). Thống nhất mục tiêu RPO/RTO và ngưỡng FIM trước khi thử.
2. Làm theo [quy trình từng VM](docs/04-deployment.md) và hướng dẫn gốc `Huong_dan_trien_khai_De_tai_29_VMware.md` ở thư mục cha. Giữ cả thư mục `scripts/` cùng nhau. Dùng Windows PowerShell 5.1, Bash trên Ubuntu 24.04 và Python 3.10+ không cần pip.
3. Sao chép [test matrix](docs/05-test-matrix.csv), [timeline](docs/06-incident-timeline.csv) và [index](docs/09-evidence-index.csv) vào nơi lưu chứng cứ riêng từng run. Chỉ đánh dấu PASS/FAIL/BLOCKED sau khi có kết quả. Hoàn thành [báo cáo restore](docs/07-restore-report.md) và [PIR](docs/08-post-incident-review.md).
4. Tại VM phân tích, dùng `python3 scripts/analyze_results.py timeline.csv --json`. Bỏ `--json` để xuất CSV. Quy ước nhập dữ liệu ở [phần đo lường](docs/04-deployment.md#timeline).

| Nơi chạy | Tác vụ | Tệp chính |
|---|---|---|
| FS01 admin | Tạo Golden/R001, run mới | New-LabDataset.ps1 |
| FS01 admin | B0, thay đổi được duyệt, kiểm tra Recovery | Get-LabManifest.ps1 |
| FS01 admin | Quan sát 120 lần, báo một lần khi ≥3 đường dẫn khác trong cùng lượt | Watch-LabIntegrity.ps1 |
| CL01 thường | Xem trước, xác nhận R001 và ghi log cục bộ | Invoke-SafeScenario.ps1 |
| BK01 root | Pull từ mount ro đã kiểm tra, staging, snapshot, check | backup-lab.sh |
| BK01 root | Chọn ID sạch, kiểm tra repo và khôi phục ra đích mới | restore-lab.sh |
| BK01 / Windows | Kiểm kê, SHA-256, kích thước, bản B0 độc lập | verify_restore.py |
| FS01 admin | EVTX, CSV Security, share ACL và chỉ mục có hash | Export-LabEvidence.ps1 |

Các tệp Common và `snapshot_info.py` là thư viện hỗ trợ. Script cố ý dừng khi có đích cũ. Bảo toàn run dở dang để điều tra. Không xóa hoặc ghi đè để chạy lại. Tài khoản, ACL, cấu hình mạng, FSRM, cô lập, tái xuất bản và rollback đều có bước kiểm tra thủ công.

## Kiểm tra mã ngoại tuyến

Trong thư mục dự án, chạy từng kiểm thử phù hợp với môi trường phát triển được phép. Chúng dùng dữ liệu tạm hay đối tượng giả, không gọi mạng hoặc thao tác với repo.

- Python · `python -B -m unittest discover -s tests -v`
- PowerShell · `.\tests\Test-Offline.ps1` trong môi trường cho phép chạy test cục bộ.
- Bash · `bash tests/test_mount.sh`

Kiểm thử mã không xác nhận trạng thái trên VM. Chưa có số liệu thực nghiệm, bằng chứng truy cập hay kết quả nghiệm thu. Repo local trên một host còn rủi ro hỏng chung. Các biểu mẫu trong docs không chứa kết quả giả.
