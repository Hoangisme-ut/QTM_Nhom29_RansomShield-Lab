# 04 · Quy trình triển khai có điểm kiểm tra

Mở thư mục `scripts` trên đúng VM. Thực hiện từng bước, kiểm tra kết quả rồi mới tiếp tục. Dừng khi sai máy, quyền, nguồn, hash hoặc đích. Giữ log và ghi BLOCKED nếu không xác minh được. Các lệnh cấu hình hệ thống chi tiết ở mục 1–8 của hướng dẫn VMware gốc. Không chạy toàn bộ tài liệu như script.

## 1. TV1 chuẩn bị

- Xác minh [topology](01-topology.md) và giờ UTC. Đặt đúng hostname. Kiểm tra `Get-NetIPConfiguration`, `Get-NetRoute -AddressFamily IPv4`, `Get-NetIPInterface -AddressFamily IPv4`, `ip -br a`, `ip route`. Không còn default route. FS01 có hai IP tĩnh, CL01 và BK01 mỗi máy một IP.
- FS01 cài FS-FileServer và FS-Resource-Manager kèm Management Tools. Trên ổ data NTFS đã xác nhận, tạo `D:\LAB` chỉ SYSTEM và Administrators Full, không kế thừa quyền rộng. Tạo Runs, Evidence, Recovery bên dưới. Không có junction, liên kết, mount lạ hoặc dữ liệu thật. Tạo bốn user cục bộ trong bảng dưới đây, mật khẩu riêng, không thuộc Administrators. Giữ recovery_writer vô hiệu hóa đến khi cần.
- BK01 chuẩn bị restic, cifs-utils, rsync, python3, util-linux và smbclient trước khi ngắt NAT. Đặt bộ mã đã kiểm tra trong thư mục root quản lý, không cho user khác sửa. Chạy thủ công bài kiểm tra mount, backup, restore theo tài liệu gốc trên run phụ trước khi dùng wrapper với run chính.

## 2. FS01 tạo dữ liệu và phân quyền

PowerShell admin chạy `.\New-LabDataset.ps1` một lần tạo Golden và R001. Dành R001 cho demo ba marker, không dùng để thử rename/ghi thêm tệp. Để tạo dữ liệu khác từ Golden dùng `.\New-LabDataset.ps1 -RunId R002`, rồi chọn R003, R004… cho các thử nghiệm độc lập. Trên mỗi run cấp đúng NTFS thừa kế cho file con và kiểm tra Effective Access.

| Vùng | NTFS ngoài admin/SYSTEM | Share ngoài admin Full |
|---|---|---|
| Runs\Rnnn | backup_reader RX xuống dưới | LAB_BACKUP_READ chỉ backup_reader Read |
| Work | lab_user01 Modify, lab_user02 RX | LAB_WORK user01 Change, user02 Read |
| Protected | cả hai lab_user RX | LAB_PROTECTED cả hai Read |
| Meta | backup_reader RX kế thừa | Không tạo share riêng |
| Golden, Evidence, Recovery | không cấp user thường ở gốc | Không share |
| QuotaTest riêng | lab_user01 Modify | LAB_QUOTA chỉ lab_user01 Change |

Không cấp Everyone rộng. Tài khoản trong bảng thuộc FS01. Kiểm tra đường dẫn share bằng `Get-SmbShare` và quyền bằng `Get-SmbShareAccess`. Đóng mapping thử cũ đã xác định trước khi đổi run. TV1 đổi mapping share, screen path và quyền có chủ ý, TV2 đổi RunId và kiểm tra lại. Không trộn run. Quay lại ánh xạ R001 trước demo CL01.

**FSRM và quyền** · Bật File Screen Audit và warning Event Log cho nhóm LAB29-DemoExtensions chứa `*.labdemo`. Tạo hai template LAB29-Passive và LAB29-Active, áp một template trên Work mỗi run. CL01 đổi tên bằng tay asset-004.txt thành asset-004.labdemo trên hai run riêng. Thu tên, SHA-256 và log Application thực tế. Thử hard quota 1 MiB tại QuotaTest với đúng hai fixture 600 KiB khác tên. Thử quyền đọc/ghi, từ chối ghi Protected và từ chối LAB_BACKUP_READ cho client trên run thử. Kiểm tra hash sentinel trước/sau. Không dùng admin để thử.

**Audit** · Trong Advanced Audit Policy bật Success/Failure cho File System và Detailed File Share. Đối chiếu `auditpol /get /category:*`. Đặt SACL giới hạn Work/Protected cho lab_user01 với Write data, Append data, Delete, Write attributes. Lưu ACL, owner, SID, ảnh share và đường dẫn. Lưu riêng quyền từng file nếu khác quyền kế thừa.

## 3. TV2 chốt B0

Trước run, mở một phiên PowerShell trên FS01 và lưu `$start = [DateTimeOffset]::UtcNow` để xuất audit sau này. Giữ phiên đó mở. Chạy watcher ở phiên thứ hai.

Dừng ghi và đối chiếu đúng share R001. Chạy `.\Get-LabManifest.ps1 -RunId R001`. Kiểm tra đủ 21 hàng dữ liệu và Meta gồm manifest.csv, source_utc.txt, folder-acl.csv. Bản độc lập ở `D:\LAB\Evidence\R001\B0-manifest.csv`. Ghi SHA-256 64 chữ số hex của **bản độc lập** để TV3 đối chiếu trên BK01 qua console. Lấy SOURCE_CLEAN từ source_utc.txt. Giữ quyền chỉ admin đối với Evidence. Không lấy hash tin cậy từ chính bản restore.

Script cũng giữ `B0-folder-acl.csv` và `B0-source_utc.txt` trong Evidence. Giữ nguyên cả ba bản B0. Các run xuất phát từ cùng Golden có thể trùng hash manifest. Đối chiếu thêm đường dẫn share, run ID, tag, ID snapshot và thời điểm chốt trên FS01 với log BK01. Nếu có dữ liệu tạo từ phiên bản cũ chỉ lưu manifest, giữ nguyên chứng cứ và so khớp metadata thủ công từ hồ sơ gốc. Không lấy metadata phục hồi làm chuẩn.

## 4. BK01 backup

Chuẩn bị một lần bằng `sudo install -d -m 0700 /srv/lab-backup /srv/lab-backup/{repo,staging,restore,logs}` trong Bash, trên thư mục riêng mới. Kiểm tra chủ sở hữu root. Tạo mountpoint rỗng `sudo mkdir -p /mnt/lab-source`. Khởi tạo repo **chỉ lần đầu** bằng `sudo restic -r /srv/lab-backup/repo init`. Nhập mật khẩu tương tác và lưu an toàn ngoài Git.

Khi nguồn đã đóng ghi, chạy riêng lệnh mount sau.

```bash
sudo mount -t cifs //10.29.20.10/LAB_BACKUP_READ /mnt/lab-source -o username=backup_reader,domain=FS01,vers=3.1.1,ro,nosuid,nodev,noexec
```

Dùng `findmnt -M /mnt/lab-source`, kiểm tra tài khoản, ro và ba thư mục nguồn. Nhập `read -r -p 'SHA256 B0 FS01: ' B0`. Sau đó chạy `sudo bash backup-lab.sh R001 "$B0"`. Ghi mã thoát ngay. Wrapper kiểm tra mount, kiểm kê nguồn, tạo staging mới, rsync, unmount, kiểm kê staging, backup, lấy ID đầy đủ từ JSON và chạy check. Nếu dừng trước unmount, kiểm tra đúng mount rồi tháo thủ công. Thư mục log ở `/srv/lab-backup/logs/`, lưu cả thông báo lỗi console đã loại thông tin nhạy cảm. Không tiếp tục nếu exit khác 0. Đối chiếu ID, tag và thời điểm trong snapshots. Chỉ mở ghi khi B0 đã xác minh.

Kiểm tra riêng bằng `sudo python3 verify_restore.py /srv/lab-backup/staging/R001-B0 /srv/lab-backup/staging/R001-B0/Meta/manifest.csv --b0-sha256 "$B0"`. Mã thoát 0 là khớp, 1 là có sai khác, 2 là đầu vào không hợp lệ hoặc không đọc được. Kiểm tra nghiêm ngặt đúng bộ fixture phẳng của đề tài. Khi thiếu cả thư mục, có link hoặc thư mục lạ, dừng để điều tra.

## 5. TC12 tùy run và quan sát

Nếu đo TC12, sau backup B0 và trước impact, duyệt **một** cập nhật hợp lệ ở Work/asset-020.txt. Dùng trình soạn thảo trong VM với tài khoản được phép để lưu đúng một dòng UTF-8 `LAB29 FIXTURE asset-020.txt VERSION B1`. Ghi UTC và hash mới, dừng ghi. FS01 chạy `.\Get-LabManifest.ps1 -Mode Approved` rồi dùng `.\Watch-LabIntegrity.ps1 -Baseline Approved`. Không backup B1 trong test này. So sánh phiên bản phục hồi với manifest Approved và B0, ghi số bản hợp lệ bị thiếu.

Nếu bỏ qua TC12, chạy `.\Watch-LabIntegrity.ps1`. Ghi UTC đầu run. Xác minh log START, không có lỗi đọc và đúng baseline. Watcher đọc 21 đường dẫn mỗi lượt, tối đa 120 lượt, nghỉ một giây giữa hai lượt. Ba đường dẫn đổi hash hoặc thiếu trong cùng lượt tạo một cảnh báo. Lỗi đọc ghi BLOCKED, không quy kết actor. Tệp mới cần kiểm kê riêng. Không có cơ chế tự cô lập.

## 6. CL01 và ứng phó

Kịch bản chỉ chấp nhận ba tệp mẫu của Windows với đúng một dòng UTF-8 kết thúc bằng CRLF, có hoặc không có BOM. Bước ghi mở tệp đã tồn tại và kiểm tra lại nội dung trên cùng lượt mở. Nếu tệp biến mất hoặc đã có marker, script dừng. Sau lỗi, kiểm tra cả tệp cuối được nhắc trong log.

Chỉ dùng CL01 thường, CMD chạy `net use Z: \\10.29.10.10\LAB_WORK /user:FS01\lab_user01 *` và kiểm tra mapping với `Get-CimInstance Win32_NetworkConnection` trong PowerShell cùng phiên. Xác nhận RemoteName và UserName. Nếu thông tin tài khoản thiếu hoặc sai, dừng. TV1 xác nhận share thực sự trỏ R001, Work không có reparse point, các tệp sạch. TV3 xác nhận backup, TV2 xác nhận watcher.

1. Xem trước bằng `.\Invoke-SafeScenario.ps1`. So sánh hash để xác nhận chưa ghi. Thử xác nhận sai phải dừng.
2. Khi đủ điều kiện, chạy `.\Invoke-SafeScenario.ps1 -Execute` và xác nhận `LAB29-R001`. Script tự lưu `%LOCALAPPDATA%\LAB29-R001-actions.log`. Không dùng Tee ghi đè log. Nếu có lỗi, dừng, đối chiếu các thao tác đã xong và không retry. Sau khi đã có marker, có thể kiểm tra TC11 bằng dry-run khi CL01 còn được phép truy cập trong bài kiểm tra riêng. Không trì hoãn cô lập vì test phụ.
3. TV2 ghi IMPACT từ lần ghi thành công đầu tiên và DETECT từ alerts.log. TV1 xác nhận đúng VM, thêm rule LAB29-Isolate-CL01 theo mục 7 hướng dẫn gốc, giới hạn TCP 445 từ 10.29.10.21 đến 10.29.10.10. Kiểm tra session, chỉ đóng ID đã đối chiếu đúng CL01 và account khi cần. Xác minh CL01 không mở SMB mới và CL02 còn đọc trước khi ghi CONTAINED. Không suy diễn số thao tác đã ngăn được. Chỉ rollback rule cụ thể sau phê duyệt.
4. FS01 lưu ngay log gốc bằng `.\Export-LabEvidence.ps1 -RunId R001 -StartUtc $start`, với `$start` là DateTimeOffset UTC ghi từ đầu run, ví dụ đặt `$start = [DateTimeOffset]::UtcNow` **trước khi bắt đầu**. Lưu export riêng mỗi lần. Đối chiếu Security 4663 với truy cập đã dùng, 4656 với yêu cầu handle và 5145 với kiểm tra quyền share. Không kết luận ghi thành công chỉ từ 5145. Không đoán ID sự kiện FSRM. Nếu không thấy sự kiện, kiểm tra mốc giờ và SACL, bảo toàn EVTX.

## 7. Restore và đưa dịch vụ trở lại

TV3 xem `sudo restic -r /srv/lab-backup/repo snapshots --tag R001-B0`. Đối chiếu log backup và nhập `read -r -p 'Clean snapshot ID: ' SNAP` (ưu tiên đủ 64 ký tự). Kiểm tra lại B0 từ Evidence. Chạy `sudo bash restore-lab.sh R001 "$SNAP" "$B0"`. Wrapper từ chối latest, ID mơ hồ, sai tag/path hoặc đích cũ. Sau check --read-data và restore vào vùng mới, lấy root đã xác minh từ dòng VERIFIED. Đối chiếu source_utc với E04. Nếu layout lạ, dừng và xác minh đúng root bằng verify_restore.py. Giữ nguyên Work bị ảnh hưởng.

TV1 tạo `D:\LAB\Recovery\R001` mới, cấp recovery_writer Modify tạm ở đây, bật riêng tài khoản này và share LAB_RECOVERY_DROP với Change cho writer và Full cho admin. TV3 mount riêng share này bằng recovery_writer trên IP BACKUP, xác nhận đúng đích trống. Dùng `rsync -rt` từ nội dung root đã xác minh vào mount, tuyệt đối không dùng tùy chọn xóa. Kiểm tra exit, unmount. TV1 thu hồi share, quyền và vô hiệu hóa writer. Áp lại owner, SID, ACL, inheritance theo bản ghi đã đối chiếu từ FS01. Meta chỉ admin ghi. Chạy `.\Get-LabManifest.ps1 -Mode Recovery` tại FS01 để đối chiếu 21 tệp với E04. Không áp SDDL chưa kiểm chứng.

Recovery phải chứa đúng Work, Protected và Meta. Script đối chiếu cả ba tệp Meta với Evidence độc lập, kể cả khi thư mục Runs cũ không còn đọc được. Việc so khớp tệp mô tả ACL vẫn cần đi kèm kiểm tra quyền thực tế. Chỉ sau khi đúng hash, inventory và ACL mới chia sẻ LAB_RECOVERY read-only cho lab_user02. Thử đọc và bị từ chối ghi từ CL02. Ghi USABLE khi dịch vụ đã được xác nhận. Giữ CL01 cô lập tới khi duyệt. Hoàn thành E07/E09 và báo cáo.

<a id="timeline"></a>
## 8. Timeline và chỉ số

Dùng đúng header CSV trong docs/06, một dòng mỗi sự kiện, UTC ISO 8601 với Z hoặc +00:00. Ghi run_id R001…R999, actor, action, result, evidence_id. Dòng có UTC hoặc evidence_id là NA không tạo mốc. Các quyết định khác có thể ghi trong timeline bằng action riêng. Không ghi 0 thay dữ liệu chưa đo.

| action | result và cách lấy |
|---|---|
| SOURCE_CLEAN, IMPACT, DETECT, CONTAINED, USABLE | OK khi xác minh. Chỉ ghi SOURCE_CLEAN của bản thực tế đã phục hồi. Các mốc lặp lấy giờ hợp lệ sớm nhất. Sau khi sửa quyền và kiểm tra lại, phải xác nhận lại USABLE. |
| AFFECTED | Đường dẫn gốc như Work/asset-004.txt, mỗi asset tính một lần dù đổi tên. Chỉ ghi thay đổi do sự cố. |
| INVENTORY_COMPLETE | OK khi đã kiểm kê xong cả 21 tệp, kể cả khi không có ảnh hưởng. |
| BLOCKED_OPS, NEW_FILES, MISSING_UPDATES | Mỗi loại một dòng tổng số đã xác minh. Tách rename khỏi tệp mới. |
| RESTORE_MATCHED, RESTORE_EXTRA | Mỗi loại một dòng tổng từ matched và độ dài danh sách extra trong JSON xác minh. |
| ACL_VERIFIED, ACCESS_VERIFIED | PASS hoặc FAIL theo kết quả kiểm tra quyền và CL02. Lấy lần kiểm tra cuối. Kết quả trái nhau cùng mốc UTC sẽ dừng phân tích. |

Chạy `python3 analyze_results.py timeline.csv` trên VM phân tích. Chênh lệch tính bằng giây. Detection là DETECT trừ IMPACT, containment là CONTAINED trừ DETECT, RPO là IMPACT trừ SOURCE_CLEAN, RTO là USABLE trừ IMPACT. Tuổi điểm phục hồi cần đọc cùng MISSING_UPDATES. Tỷ lệ ảnh hưởng và checksum có mẫu số 21. Hash đủ vẫn cần không có extra và đạt cả hai kiểm tra quyền. Nếu thiếu mốc sẽ có NA. Khi thời gian đảo ngược, rà soát đồng hồ trước khi tính lại.

Nếu đã ghi nhận lỗi checksum, tệp thừa, lỗi quyền hoặc USABLE sớm hơn lần kiểm tra quyền cuối, RTO sẽ là NA. Nếu có dòng AFFECTED thiếu chứng cứ, tỷ lệ ảnh hưởng cũng là NA. Giữ số 0 cho trường hợp đã xác nhận không có ảnh hưởng.

TV2 nhập index.csv xuất tự động vào bản làm việc docs/09, bổ sung E01–E11 từ từng VM, đường dẫn, UTC thu và SHA-256 gốc. Nếu export dừng giữa chừng, index chỉ ghi nhận tệp đã có. Ghi BLOCKED cho phần thiếu và kiểm tra lỗi trước khi dùng kết quả. E01 mạng, E02 quyền, E03 FSRM/quota, E04 B0, E05 FIM/audit, E06 backup, E07 restore, E08 cô lập, E09 quyền phục hồi, E10 guardrails, E11 cập nhật hợp lệ.
