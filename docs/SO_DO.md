# Sơ đồ của BaoEFI

Vẽ từ mã nguồn ở commit `eba9f88`. Chữ tiếng Anh là tên nút, tên file hoặc tên trong code.

## 1. Sequence: một lần sửa EFI, từ Copy đến Write

Không vẽ phần Infrastructure đứng giữa use case và công cụ, để sơ đồ dễ đọc. Mất điện khi đang ghi thì không có bước 42 trở đi: lần mở app sau sẽ đọc log để biết kết quả.

```mermaid
sequenceDiagram
    autonumber
    actor U as Bạn
    participant A as AppModel<br/>(Presentation)
    participant C as Use case<br/>(Application, Domain)
    participant M as Backup và image<br/>trên máy
    participant G as GitHub
    participant S as efi-safe<br/>(quyền của bạn)
    participant R as efi-safe<br/>(tiến trình root)
    participant E as Phân vùng EFI

    rect rgba(66, 133, 244, 0.10)
    Note over U,E: 1. COPY
    U->>A: Bấm Copy to This Mac
    A->>C: CopyEFI: chép EFI ra máy
    C->>S: efi-safe pull: đọc phân vùng
    S->>E: Unmount, nếu đang mount
    S->>U: Nhờ macOS hỏi mật khẩu
    U-->>R: Mật khẩu đúng, macOS chạy tiến trình root
    R->>E: Đọc cả phân vùng, lưu thành original.img
    R->>E: Đọc lần hai, chỉ tính mã băm
    R-->>S: Mã băm của lần hai, qua log
    Note over S: So hai lần đọc,<br/>khác nhau thì dừng
    S-->>C: Bản chép và mã băm
    C->>M: Ép xuống ổ đĩa, rồi mới thành Backup
    C-->>A: Backup và cảnh báo file rỗng có sẵn
    A->>C: PrepareOpenCore: nhận diện OpenCore
    C->>M: Tra mã băm OpenCore.efi để biết phiên bản
    opt Chưa có ocvalidate của phiên bản này
        C->>G: Tải gói OpenCore chính thức
        G-->>C: ocvalidate, kiểm tra đúng phiên bản
    end
    C-->>A: Sẵn sàng sửa
    end

    rect rgba(251, 188, 4, 0.12)
    Note over U,E: 2. EDIT và 3. REVIEW
    U->>A: Bấm Continue, chọn thư mục có config.plist
    loop Mỗi lần chọn thư mục, bấm Reload hoặc đổi nguồn thiết lập
        A->>C: PrepareEdit: áp thay đổi, kiểm tra
        Note over C: Huỷ kết quả kiểm tra cũ
        C->>M: Đọc thư mục của bạn và Backup
        Note over C: Ghép thiết lập riêng của ổ,<br/>lập ChangePlan
        C->>M: Tạo work.img mới từ Backup, áp thay đổi bằng mtools
        C->>M: Chạy 10 kiểm tra cho work.img, gồm ocvalidate
        C-->>A: Thay đổi, vấn đề, mã băm của work.img
    end
    U->>A: Bấm Review Changes, chỉ mở khi mọi kiểm tra đạt
    A-->>U: Danh sách thay đổi, ổ đích, Backup
    end

    rect rgba(234, 67, 53, 0.08)
    Note over U,E: 4. WRITE
    U->>A: Bấm nút Write để ghi lên ổ đích
    A->>C: WriteEFI: ghi bản đã kiểm tra
    Note over C: Xét quyền ghi, tạo WriteRequest
    C->>M: So lại mã băm của Backup và work.img
    C->>M: Ghi sổ pending-write.json
    C->>S: efi-safe push: ghi phân vùng
    Note over S: Chép riêng work.img,<br/>kiểm tra lại, so mã băm
    S->>U: Nhờ macOS hỏi mật khẩu
    U-->>R: Mật khẩu đúng, macOS chạy tiến trình root
    Note over R: Tạo khoá, chép riêng<br/>bản gốc và bản mới
    R->>E: Unmount nếu cần, rồi đọc cả phân vùng
    alt EFI đã đổi từ lúc Copy, hoặc app đã đóng
        R-->>S: not-written, chưa ghi gì
    else Được phép ghi
        R->>M: Ghi "@ writing" vào log, ép Backup và log xuống ổ
        R->>E: Ghi bản mới bằng dd
        R->>E: Đọc lại, so SHA-256
        alt Khớp
            R-->>S: written, đã ghi đúng
        else Không khớp, EFI vẫn như trước khi ghi
            R-->>S: not-written, macOS đã chặn
        else Không khớp, EFI đã bị thay đổi
            R->>E: Ghi lại bản gốc, đọc lại để so
            R-->>S: rolled-back, hoặc damaged nếu vẫn sai
        end
    end
    S-->>C: Kết quả, đọc từ efi-safe.log
    C->>M: Xoá sổ. Nếu EFI có thể hỏng thì ghi lại vào sổ
    C-->>A: WriteOutcome: kết quả ghi
    A-->>U: Màn hình kết quả
    end
```

## 2. Flowchart: toàn bộ app, gồm cả Khôi phục

Nút bo tròn màu cam hoặc xanh là chỗ kết thúc một nhánh. Từ đó bạn quay về bước Edit hoặc màn hình chọn ổ.

```mermaid
flowchart TD
    subgraph S0 [Mở app]
        open([Mở app]) --> record{Sổ ghi của<br/>lần ghi trước?}
        record -->|Không đọc được| newest{Log mới nhất<br/>có đủ rõ?}
        newest -->|Không rõ| unsettled[Hỏi bạn: bỏ qua<br/>hay khôi phục?]
        record -->|Còn dang dở| resume[Đọc log, đang ghi<br/>thì chờ đến hết]
        newest -->|Đang ghi hoặc bị hỏng| resume
    end
    record -->|Không có| start
    newest -->|Đã kết thúc tốt| start
    unsettled -->|Bỏ qua, bấm Ignore| start
    unsettled -->|Chọn một Backup| repair
    resume --> outcome

    start([Chọn ổ ở thanh bên])
    start -->|Bấm Copy to This Mac| copy
    start -->|Bấm vào một Backup| ask

    subgraph S1 [1. Copy]
        copy[Đọc EFI hai lần, so khớp<br/>lưu thành Backup] --> copied{Chép được?}
        copied -->|Có| identify[Nhận diện OpenCore,<br/>tải ocvalidate nếu thiếu]
        identify --> ready{Biết phiên bản và<br/>có ocvalidate?}
        ready -->|Không, thử lại| identify
        copied -->|Không| copyFailed([Báo lỗi,<br/>về màn hình chọn ổ])
    end
    ready -->|Có, bấm Continue| folder

    subgraph S2 [2. Edit và 3. Review]
        folder[/Chọn thư mục có<br/>config.plist/] --> prepare[Tạo work.img từ Backup,<br/>áp thay đổi,<br/>chạy 10 kiểm tra]
        prepare --> passed{Đạt hết và<br/>có thay đổi?}
        passed -->|Không| fix[Sửa thư mục hoặc<br/>đổi nguồn thiết lập]
        fix -->|Kiểm tra lại từ đầu| prepare
        passed -->|Có| review[Xem lại thay đổi]
    end
    review -->|Bấm nút Write| push

    subgraph S5 [Khôi phục]
        ask{Lần ghi trước có thể<br/>đã làm hỏng EFI này?}
        ask -->|Không| current[Sao lưu<br/>EFI hiện tại]
        current --> healthy{Hệ thống file tốt,<br/>đọc được mọi file?}
        healthy -->|Có| oc[Chỉ thay EFI/OC<br/>trong bản chép]
        healthy -->|Không| agree{Bạn đồng ý khôi phục<br/>cả phân vùng?}
        agree -->|Không| refused([Dừng, chưa ghi gì])
        agree -->|Có| whole[efi-safe restore<br/>ghi cả phân vùng]
        ask -->|Có| repair[efi-safe restore<br/>ghi cả phân vùng,<br/>không sao lưu trước]
    end
    oc --> push
    whole --> outcome
    repair --> repaired

    subgraph S4 [4. Write và kết quả]
        push[efi-safe push<br/>kiểm tra lại, hỏi mật khẩu,<br/>ghi, đọc lại, so khớp] --> outcome{Kết quả?}
        outcome -->|written, restored| done([Xong])
        outcome -->|not-written| untouched([Chưa ghi gì<br/>Huỷ mật khẩu thì<br/>về bước trước])
        outcome -->|rolled-back| back([Đã trả lại bản gốc])
        outcome -->|damaged, bị ngắt| damaged[EFI có thể hỏng<br/>ĐỪNG KHỞI ĐỘNG LẠI]
        repaired{Khôi phục được?} -->|Có| done
        repaired -->|Không| damaged
        damaged -->|Ổ không còn cắm| giveUp([Bỏ ổ này,<br/>bấm Give Up This Drive])
    end
    damaged -->|Bấm Restore Backup Now| repair

    classDef good fill:#d7f0dd,stroke:#2e7d32,color:#10331a
    classDef warn fill:#fdebc8,stroke:#b26a00,color:#3d2600
    classDef bad fill:#f9d2cf,stroke:#b3261e,color:#410e0b
    class done good
    class untouched,back,unsettled,refused,copyFailed,giveUp warn
    class damaged bad
```
