# 01 · Hai mạng VMware độc lập

```mermaid
flowchart LR
  subgraph U["VMnet2 · USER · 10.29.10.0/24"]
    A[CL01 .21] --- S[Virtual switch]
    B[CL02 .22] --- S
  end
  S ---|10.29.10.10| F[FS01 SMB · FSRM · Audit]
  F ---|10.29.20.10| T
  subgraph V["VMnet3 · BACKUP · 10.29.20.0/24"]
    T[Virtual switch] --- K[BK01 .20 · Restic]
  end
```

| Máy | OS | NIC tĩnh /24 | Vai trò |
|---|---|---|---|
| FS01 | Windows Server 2022 Desktop Experience | 10.29.10.10 và 10.29.20.10 | SMB, ACL, FSRM, SACL, Evidence trên D: |
| CL01 | Windows 11 | 10.29.10.21 | lab_user01 |
| CL02 | Windows 11 hoặc Ubuntu | 10.29.10.22 | lab_user02 |
| BK01 | Ubuntu Server 24.04 LTS | 10.29.20.20 | backup_reader, recovery_writer tạm |

TV1 đối chiếu MAC từng NIC với VMware. Host-only, tắt DHCP và host adapter trên cả hai switch. Không cấu hình gateway/DNS, RRAS, ICS, bridge, forwarding. Đây là hai virtual switch riêng. Kiểm tra UTC và loại bỏ NIC cài gói trước khi diễn tập.

Giữ firewall inbound Block. Rà soát rule SMB rộng. Chỉ cho TCP 445 đến IP USER của FS01 từ .21/.22 và IP BACKUP của FS01 từ .20 cùng subnet. BK01 không phục vụ SMB. Thu E01 gồm ảnh VMware, IP/mask, route, trạng thái forwarding, scope firewall và kết quả kết nối. Từ hai client xác minh SMB USER được phép, không tới được SMB BACKUP ở cả hai địa chỉ. BK01 chỉ đọc nguồn qua IP BACKUP. Đối chiếu đường đi và quyền cùng với kết quả kiểm tra cổng.
