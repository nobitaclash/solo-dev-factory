# solo-dev-factory

[English](README.md) · **Tiếng Việt**

Bộ skill, sub-agent và hook cho [Claude Code](https://code.claude.com), đưa một tính năng từ ý tưởng đến pull request.
Dành cho một người tự làm: bạn duyệt spec, chọn hướng, và merge. Phần còn lại agent làm.

Bản tiếng Anh là bản chính; nội dung các skill viết bằng tiếng Anh, nhưng agent trả lời bạn bằng ngôn ngữ bạn dùng.

> **Trạng thái: bản sớm.** Hook và script cài đặt đã có test (`./tests/run.sh`). Các skill chưa được chạy trọn một lượt trên dự án thật.

## Cách hoạt động

| Lệnh | Làm gì | Dừng ở đâu |
|---|---|---|
| `/verify-setup` | Sinh skill `verify-app` cho repo của bạn: cách khởi động, lái app, chụp bằng chứng, dọn. Tự chạy thử một lượt | Mở PR |
| `/spec <ý tưởng>` | Viết spec theo mẫu, có kịch bản nghiệm thu đánh mã và nhãn rủi ro | Chờ bạn duyệt |
| `/mockup <slug>` *(gói web)* | Dựng 2 mockup chạy được, chụp ảnh Desktop và Mobile | Chờ bạn chọn |
| `/build <slug>` | Viết test nghiệm thu trước rồi khóa; agent khác code cho qua test; xác minh; mở PR | Chờ bạn merge |
| `/quality-loop [số vòng] [phạm vi]` *(gói web)* | Tối đa 5 vòng: 3 tester độc lập, 1 agent sửa, xác minh lại | Mỗi vòng một PR |
| `/correct [lỗi]` | Biến lỗi agent hay lặp lại thành lint, test hoặc hook | Mở PR |
| `/next-step` | Đọc trạng thái và nói việc kế tiếp, kèm đúng lệnh | Chỉ trả lời |

Trạng thái lưu ở `product/STATE.md` trong repo của bạn. Mở phiên mới hoặc quay lại sau khi hết quota: gõ `/next-step`.

## Cài đặt

Cần `bash` và `python3` (Windows: Git Bash và Python).

```bash
git clone https://github.com/nobitaclash/solo-dev-factory
./solo-dev-factory/install.sh /duong/dan/toi/repo
```

Script chép skill, agent, hook vào `.claude/` của repo và gộp luật cấm cùng hook vào `.claude/settings.json` sẵn có, không xóa gì của bạn. Chạy lại để cập nhật.

Sau đó commit `.claude/`, mở Claude Code ở thư mục gốc repo và gõ `/verify-setup`.

## Dùng với dự án cũ

1. Cài, rồi chạy `/verify-setup` một lần.
2. Muốn rà phần đã có: `/quality-loop 1`, rồi xem PR.
3. Chỉ tính năng mới mới đi `/spec` → `/mockup` → `/build`; phần cũ không cần viết spec bù.
4. Việc vặt: chat như bình thường, hook vẫn có hiệu lực.

## Máy chặn những gì

| Luật | Cái gì chặn |
|---|---|
| Không push lên main/master, không force push | `block-main-push.sh` |
| Agent code không sửa được test nghiệm thu | `protect-acceptance-tests.sh` (công cụ sửa tệp; lệnh shell do bước `git diff` trong `/build` bắt) |
| Tester không sửa source | `reports-only-write.sh` (gói web) |
| Không xóa đệ quy, `git reset --hard`, `git clean`, `sudo`; không đọc, sửa `.env` | luật cấm trong `settings.json` |

Hook không thay được việc cấp cho agent key thử và cơ sở dữ liệu thử.

Chi tiết về cấu trúc thư mục, cách thêm gói mới (ví dụ game), và nguồn tham khảo: xem [README tiếng Anh](README.md).

## Giấy phép

[MIT](LICENSE)
