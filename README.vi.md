# solo-dev-factory

[English](README.md) · **Tiếng Việt**

Bộ skill, sub-agent và hook cho [Claude Code](https://code.claude.com), đưa một tính năng từ ý tưởng đến pull request.
Dành cho một người tự làm: bạn duyệt spec, chọn hướng, và merge. Phần còn lại agent làm.

Bản tiếng Anh là bản chính; nội dung các skill viết bằng tiếng Anh, nhưng agent trả lời bạn bằng ngôn ngữ bạn dùng.

> **Trạng thái: bản sớm.** Hook và script cài đặt đã có test (`./tests/run.sh`). `/verify-setup`, `/spec` và `/build` đã được chạy trên chính repo này; `/mockup` và `/quality-loop` chưa được chạy trên dự án thật.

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

Nếu repo có tệp `AGENTS.md` ở thư mục gốc, script cài còn thêm một khối ngắn vào cuối tệp, nằm giữa hai dòng chú thích đánh dấu `solo-dev-factory`. Khối này cho các agent đọc `AGENTS.md` biết pipeline là gì, trạng thái nằm ở đâu và cần mở tệp skill nào cho từng việc (khối viết bằng tiếng Anh). Mọi thứ ngoài hai dòng đánh dấu được giữ nguyên từng byte; chạy lại script cài thì khối được thay ngay tại chỗ nó đang đứng, nên hãy viết nội dung của bạn ở ngoài hai dòng đánh dấu. Repo không có `AGENTS.md` thì script không tạo; `AGENTS.md` là symlink hoặc có dòng đánh dấu bị hỏng thì được để nguyên, và kết quả in ra nói rõ điều đó.

Tùy chọn: `--pack web` (mặc định) hoặc `--pack none` để chỉ cài phần lõi. `--dry-run` in ra việc cài sẽ thêm, ghi đè và gộp những gì, kể cả điều sẽ xảy ra với khối trong `AGENTS.md`, mà không đổi gì; nên chạy trước với repo đã có sẵn thư mục `.claude/`.

Sau đó commit `.claude/`, mở Claude Code ở thư mục gốc repo và gõ `/verify-setup`.

### Gỡ cài đặt

```bash
./solo-dev-factory/install.sh --uninstall --dry-run /duong/dan/toi/repo   # in ra những gì sẽ bị gỡ và được giữ, không đổi gì
./solo-dev-factory/install.sh --uninstall /duong/dan/toi/repo
```

Mỗi lần cài, script ghi `.claude/solo-dev-factory.manifest.json` trong repo của bạn: các tệp đã chép kèm checksum, các luật cấm và hook nó đã thêm vào `settings.json` (chỉ những mục bạn chưa có sẵn), và khối nó đã ghi vào `AGENTS.md` nếu có. `--uninstall` gỡ đúng những gì manifest liệt kê, rồi các thư mục bị bỏ trống, rồi chính manifest, và in ra từng thứ đã gỡ.

- Tệp bạn đã sửa sau khi cài được giữ lại và được nêu tên trong kết quả là đã sửa (modified).
- Khối trong `AGENTS.md` được gỡ cùng dòng trống mà script cài đã thêm phía trước, nên tệp trở lại đúng như trước khi cài. Nếu bạn đã sửa nội dung giữa hai dòng đánh dấu thì khối được giữ lại và được nêu tên là đã thay đổi. Manifest ghi từ trước khi có tính năng này không ghi khối, khi đó `AGENTS.md` được để nguyên; hãy xóa tay hai dòng đánh dấu và phần nằm giữa.
- Skill, agent, hook và các mục settings của riêng bạn không bị đụng tới, kể cả luật cấm bạn có sẵn trùng với luật của bộ cài.
- Những gì pipeline sinh ra trong lúc dùng vẫn ở lại: `product/`, `reports/`, skill `verify-app`, các dòng trong `CLAUDE.md`.
- Không có manifest thì `--uninstall` dừng lại và không đổi gì.

**Repo đã cài trước khi có tính năng gỡ** thì chưa có manifest. Chạy lại script cài một lần để tạo manifest, rồi mới gỡ. Manifest đó chỉ ghi được các mục settings thêm vào ở chính lần chạy ấy, nên luật cấm và hook do bản cài cũ đưa vào `settings.json` được coi là của bạn và ở lại; hãy xóa tay các mục đó.

## Dùng với dự án cũ

1. Cài, rồi chạy `/verify-setup` một lần.
2. Muốn rà phần đã có: `/quality-loop 1`, rồi xem PR.
3. Chỉ tính năng mới mới đi `/spec` → `/mockup` → `/build`; phần cũ không cần viết spec bù.
4. Việc vặt: chat như bình thường, hook vẫn có hiệu lực.

### Dùng thư mục riêng của dự án

Mặc định spec nằm ở `product/specs/`, hướng đã chọn ở `product/direction/`, test nghiệm thu ở `tests/acceptance/`. Dự án đã có chỗ riêng thì ghi vào `product/STATE.md`, phía trên bảng, mỗi dòng một thiết lập, dòng nào cũng có thể bỏ:

```
acceptance_dir: test/e2e
specs_dir: docs/plans
direction_dir: docs/design
check_command: scripts/check-all.sh
```

| Dòng | Tác dụng | Mặc định |
|---|---|---|
| `acceptance_dir` | Thư mục test nghiệm thu, bị khóa trong lúc `/build` | `tests/acceptance` |
| `specs_dir` | Nơi `/spec` ghi spec, `/mockup` và `/build` đọc từ đó | `product/specs` |
| `direction_dir` | Nơi `/mockup` ghi các phương án và `CHOSEN.md`, `/build` đọc từ đó | `product/direction` |
| `check_command` | Lệnh kiểm tra riêng của dự án. `/build` chạy nó ở bước xác minh, bên cạnh test nghiệm thu, và không mở PR khi nó còn lỗi; `/quality-loop` chạy nó sau mỗi vòng sửa | không có |

`.claude/hooks/project-settings.sh` in ra bốn giá trị đã xác định; các skill đọc từ script này, và đầu phiên mới sẽ nêu những thiết lập khác mặc định. Thư mục nằm ngoài repo, hoặc `specs_dir`, `direction_dir` trùng với `acceptance_dir`, bị từ chối: script nêu tên dòng sai, thoát với mã khác 0, và các skill dừng lại.

`product/STATE.md` và các tệp khóa vẫn ở nguyên chỗ. Các dòng này do bạn tự ghi; mẫu spec và tên tệp `<slug>.md` của bộ công cụ vẫn được dùng trong thư mục bạn chọn; spec đã có không tự chuyển chỗ khi đổi thiết lập.

### Dùng luật và skill riêng của dự án

Dự án đã có lịch sử thì có luật riêng về kết quả phải trông thế nào: `AGENTS.md`, tài liệu thiết kế, cổng nghiệm thu, lệnh kiểm tra và skill riêng. Hãy nêu chúng trong một tệp, `product/RULES.md`, dưới tối đa sáu tiêu đề cố định (giữ nguyên tiếng Anh). Bạn tự viết bằng lời của mình (hoặc nhờ agent viết); script cài không bao giờ đụng vào tệp này. Ví dụ cho một dự án có đủ những thứ trên:

```markdown
# Luật của dự án

## Always

- Đọc `AGENTS.md` trước: luật code, test bắt buộc, và việc nào cần chủ dự án đồng ý.

## Direction

- Thiết kế theo `docs/design/design-reference.md` và các mẫu màn hình trong `.ai/patterns/*.md`.
- Đọc và làm theo skill riêng của dự án, `.agents/skills/impeccable/SKILL.md`.

## Build

- Chạy `pnpm ui:verify` trước khi mở PR.

## Quality

- Chấm mọi màn hình theo `.ai/UI_ACCEPTANCE_GATE.md` và `docs/design/design-reference.md`, và dẫn tên hai tệp này trong báo cáo.
- Chạy `pnpm ui:verify` sau mỗi vòng sửa.
```

| Tiêu đề | Ai đọc |
|---|---|
| `## Always` | mọi skill và sub-agent, trước phần của giai đoạn mình |
| `## Spec` | `/spec` |
| `## Direction` | `/mockup` |
| `## Build` | `/build`, agent viết test và agent code |
| `## Quality` | `/quality-loop`, ba tester và agent sửa |
| `## Verify` | `/verify-setup` |

Mọi skill và sub-agent bắt đầu bằng việc chạy `.claude/hooks/project-rules.sh <giai đoạn>` (`always`, `spec`, `direction`, `build`, `quality` hoặc `verify`); script in phần `Always` rồi tới phần của giai đoạn đó, và agent làm theo những gì được in ra. Nhờ vậy luật tới được cả các sub-agent khởi đầu với ngữ cảnh trống. Tiêu đề khác (`## Notes`) là của riêng bạn và không bao giờ được in. Đầu phiên mới sẽ nêu tệp này có những giai đoạn nào. Không có tệp thì mọi thứ như cũ.

- **Đường dẫn được kiểm tra.** Thứ gì nằm trong dấu backtick mà trông như đường dẫn trong repo (có dấu gạch chéo hoặc đuôi tệp) thì phải tồn tại. Luật trỏ tới tệp đã chuyển chỗ, hoặc ra ngoài repo, làm script nêu tên đường dẫn cùng phần chứa nó và thoát với mã khác 0; skill dừng lại chứ không lặng lẽ bỏ qua luật. Lệnh có tham số, URL, glob (`.ai/patterns/*.md`), `<chỗ điền>` và từ đơn (`main`, `pnpm`) không bị kiểm tra. Lệnh gạch chéo hay tên nhánh thì đừng đặt trong backtick, kẻo bị coi là đường dẫn.
- **Lệnh được chạy.** Lệnh nêu trong một phần được chạy ở giai đoạn đó và mã thoát thật được báo lại; lệnh lỗi làm giai đoạn dừng, giống `check_command` lỗi.
- **Skill được đọc, không được chạy.** Một phần có thể bảo agent đọc và làm theo một tệp skill; không chạy nó như lệnh gạch chéo và không thay được một giai đoạn của bộ công cụ.
- **Bên nào thắng.** Khi luật của dự án và chỉ dẫn của bộ công cụ khác nhau, luật của dự án thắng. Luật của dự án không tắt được các khóa và chốt chặn của bộ công cụ (khóa test nghiệm thu, khóa tester, chặn push) cũng như việc bạn duyệt spec và merge.

Bộ công cụ chỉ đưa luật tới đúng giai đoạn và kiểm tra đường dẫn; nó không phân tích hay ép buộc nội dung các tệp đó.

## Máy chặn những gì

| Luật | Cái gì chặn |
|---|---|
| Không push lên main/master, không force push | `block-main-push.sh` |
| Không ai sửa được test nghiệm thu khi đang khóa | `protect-acceptance-tests.sh`, bật khi có tệp `product/TEST-LOCK` (chặn công cụ sửa tệp của mọi agent; lệnh shell do bước `git diff` và `git status` trong `/build` bắt) |
| Khi tester đang chạy, không ai sửa được tệp ngoài `reports/quality-review/`, nên tester không sửa được source | `tester-write-lock.sh` (gói web), bật khi có tệp `reports/quality-review/TESTING-LOCK`; `/quality-loop` bật khóa bằng `.claude/hooks/tester-lock.sh on <vòng>` trước khi gọi tester và tắt bằng `.claude/hooks/tester-lock.sh off` khi tester xong (chặn công cụ sửa tệp của mọi agent, không chặn lệnh shell) |
| Phiên mới biết trạng thái đã lưu, thiết lập nào khác mặc định, `product/RULES.md` có những giai đoạn nào và khóa nào còn bật | `resume-status.sh` |
| Không xóa đệ quy, `git reset --hard`, `git clean`, `sudo`; không đọc, sửa `.env` | luật cấm trong `settings.json` |

Giới hạn đã biết: hai khóa trên chỉ chặn công cụ sửa tệp, không chặn lệnh shell. Khóa tester tính theo khoảng thời gian chứ không theo agent nào đang ghi; nếu một lượt chạy bị ngắt để sót tệp `reports/quality-review/TESTING-LOCK` thì mọi thao tác sửa tệp ngoài thư mục báo cáo vẫn bị chặn cho tới khi bạn chạy `.claude/hooks/tester-lock.sh off` hoặc xóa tệp đó (đầu phiên mới sẽ nhắc). Tệp làm việc của tester (script, dữ liệu, ảnh chụp màn hình) nằm trong `reports/quality-review/round-NN/work/` và được Git bỏ qua, nên commit của một vòng chỉ gồm các báo cáo, còn ảnh chụp ở lại trên máy đã chạy vòng đó; linter nào không theo luật ignore của Git thì vẫn thấy các tệp này và phải tự loại trừ thư mục `reports/`. Mọi hook đều được đăng ký trong `settings.json`; một gói có thể kèm `settings.json` riêng và script cài gộp nó giống phần lõi.

Hook không thay được việc cấp cho agent key thử và cơ sở dữ liệu thử.

Chi tiết về cấu trúc thư mục, cách thêm gói mới (ví dụ game), và nguồn tham khảo: xem [README tiếng Anh](README.md).

## Giấy phép

[MIT](LICENSE)
