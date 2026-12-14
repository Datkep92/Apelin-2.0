# Kế hoạch triển khai C5 — Chuyên gia và Router trong ngân sách được phép

## 1. Mục tiêu và phạm vi

**Mục tiêu**: Triển khai bộ định tuyến (router) chọn chuyên gia/model cho tác vụ con, tuân thủ ngân sách token/tiền/thời gian đã duyệt, có fall-back giới hạn và audit trail đầy đủ. Mặc định giữ chế độ chọn model thủ công, router chỉ bật khi đạt ngưỡng chất lượng/chi phí/độ trễ đã chốt.

**Phạm vi (trong C5)**:
- Router nhận đầu vào: loại task/capability/ngữ cảnh, chính sách dữ liệu, bảng giá có ngày hiệu lực
- Router trả: cấu hình ID + model + lý do chọn + budget reservation
- Allowlist provider/model đã duyệt; giá không biết → `unknown`, không tự nhận miễn phí
- Tranh giới: tổng calls / token / tiền / deadline / concurrency
- Fallback: tối đa 1 model dự phòng cho mỗi lỗi đủ điều kiện, ghi lại cấu hình đã thử, không lặp vòng
- Quay khóa (E12/E03): thống nhất một ngân sách attempt toàn tuyến, không nhân retry × key × model × agent
- Kết quả: ghi vai, model, chi phí, lý do chọn/dừng cho mỗi lượt gọi con
- Tắt router → quay về chọn thủ công, không mất cấu hình

**Cái KHÔNG làm trong C5**:
- Không dựng "đội agent" song song ngoài host; chỉ dùng helper/phiên con, skill fork hiện có
- Không cho router tự tăng giá, đổi nơi nhận dữ liệu khi không có model hợp lệ
- Không retry lỗi từ chối quyền/chính sách, không fallback sau thao tác có side effect chưa rõ trạng thái
- Không lấy "nhiều chuyên gia" làm tiêu chí thành công
- Không tự bật model mới, không tự sửa system prompt/luật quyền/Keychain
- Không build scheduler ngang hàng với host

---

## 2. Lát cắt nhỏ đầu tiên (MVP trong một phiên)

**Mục tiêu**: Có thể chạy thử một tác vụ đơn giản (ví dụ: "đọc file A và file B → tóm tắt") qua router, thấy được:
- Router xác định 2 vai khác nhau (Reader + Summarizer)
- Chọn model từ allowlist, in ra lý do chọn
- Ghi log: call_id, role, model, provider, token_est, cost_est, budget_remaining, retry_count
- Fallback 1 lần sang model dự phòng khi lỗi 429/5xx/timeout
- Dừng khi hết budget, in tổng chi phí thực
- Tắt router bằng flag → chạy lại task bằng chọn thủ công, cấu hình vẫn đọc được

**Độ lớn**: ~200–300 dòng code mới (router core + allowlist + budget tracker + audit log), không đổi schema provider/key.

**Tiêu chí xong phiên**: Chạy `node pick-model.mjs --task "read+summarize" --router` ra log audit đầy đủ, tắt `--router` vẫn chạy được.

---

## 3. Cách truy vết một lượt gọi (trước khi thiết kế bộ chọn)

Mọi lượt gọi con (sub-call) phải ghi bản ghi audit **trước khi gọi model**, chứa:

| Trường | Ý nghĩa |
|--------|---------|
| `call_id` | UUID v4, duy nhất cho lượt gọi này |
| `parent_call_id` | call_id của cha (router hoặc host) |
| `role` | vai chuyên gia: `reader`, `writer`, `verifier`, `summarizer`, `coder`, `reviewer`... |
| `model_id` | định danh model được chọn (ví dụ: `openai/gpt-4o-mini`) |
| `provider` | provider: `openai`, `anthropic`, `openrouter`, `local`... |
| `key_id` | khóa API được dùng (hash ngắn, không log full key) |
| `attempt` | số thứ tự thử (1 = lần đầu, 2 = fallback) |
| `max_attempts` | giới hạn attempt cho lỗi này (mặc định 2: 1 chính + 1 dự phòng) |
| `budget_token_in` | token dự trù đầu vào |
| `budget_token_out` | token dự trù đầu ra |
| `budget_usd_est` | chi phí ước tính USD |
| `budget_remaining_usd` | ngân sách còn lại trước gọi này |
| `data_policy` | `public` / `internal` / `restricted` / `pii` — quyết định có được gửi ra provider ngoài không |
| `reason` | lý do chọn model này (ví dụ: "capability=code, cost<0.01, latency<p50") |
| `timestamp` | ISO 8601 UTC |
| `status` | `pending` → `success` / `fallback` / `budget_exhausted` / `policy_denied` / `error` |
| `error_code` | nếu lỗi: `429`, `5xx`, `timeout`, `auth_failed`, `policy_denied`, `budget_exhausted` |
| `latency_ms` | độ trễ thực tế |

**Lưu trữ**: Append-only JSONL tại `.apel/audit/calls-YYYYMMDD.jsonl`. Không ghi secret, không ghi nội dung prompt/response.

**Ai trả tiền**: `key_id` ánh xạ đến tài khoản billing (env `BILLING_ACCOUNT`). Router kiểm tra `budget_remaining_usd > 0` trước khi cho gọi.

---

## 4. Danh sách chuyên gia (vai) và điều kiện từ chối

| Vai (role) | Mô tả | Capability yêu cầu | Điều kiện từ chối (router KHÔNG chọn vai này) |
|------------|-------|-------------------|-----------------------------------------------|
| `reader` | Đọc file, grep, glob, search | `read`, `glob`, `grep` | Task không cần đọc nguồn dữ liệu |
| `coder` | Sửa code, sinh patch | `edit`, `write`, `bash` | Task không sửa mã nguồn |
| `verifier` | Chạy test, verify UI, so sánh ảnh | `bash`, `verify_ui`, `compare_images` | Không có oracle/test để kiểm |
| `summarizer` | Tóm tắt, trích xuất ý chính | `read`, `reasoning` | Input > context window model rẻ nhất |
| `reviewer` | Review diff, tìm lỗi logic | `read`, `reasoning` | Không có diff/patch để review |
| `planner` | Phân rã task, lập kế hoạch | `reasoning` | Task đã có kế hoạch rõ ràng |
| `researcher` | Tìm kiếm web, tra tài liệu | `webfetch`, `read` | Không cần thông tin bên ngoài |
| `test_writer` | Viết test mới | `write`, `bash` | Đã có test cover yêu cầu |

**Quy tắc**: Router chỉ gán vai khi task thực sự cần capability đó. Nếu không vai nào khớp → dừng, yêu cầu chọn thủ công.

---

## 5. Chính sách ngân sách

- **Một lượt thu (single budget envelope)**: Mỗi task gốc được cấp 1 ngân sách tổng (`total_budget_usd`, `total_token_budget`, `deadline_ms`, `max_calls`). TẤT CẢ gọi con chia sẻ ngân sách này — **không nhân ngân sách theo số agent/vai**.
- **Reservation**: Trước mỗi gọi, router trừ `budget_usd_est` khỏi `budget_remaining_usd`. Nếu không đủ → `budget_exhausted`, dừng, không fallback.
- **Fallback model dự phòng**: Tối đa **1 lần** đổi sang model dự phòng (cheaper/smaller) khi lỗi đủ điều kiện (`429`, `5xx`, `timeout`, `context_length_exceeded`). Ghi `attempt=2`, `fallback_from=model_id`.
- **Không fallback** cho: `auth_failed`, `policy_denied`, `invalid_request`, side-effect đã xảy ra (write/file/delete/push).
- **Quay khóa (E12/E03)**: Ngân sách attempt toàn tuyến = `max_total_attempts` (mặc định 3). Retry cùng key + model khác + agent khác đều trừ từ cái này. Không nhân `retry × key × model × agent`.
- **Ghi lại đã tiêu**: Khi task kết thúc (thành công/thất bại/hết budget), ghi summary: `total_calls`, `total_tokens_in/out`, `total_usd_actual`, `budget_remaining_usd`, `fallback_count`, `denied_calls`.

---

## 6. Quyền riêng tư dữ liệu (Data Policy)

Mỗi task/conversation mang nhãn `data_policy` (mặc định `internal`). Router **KHÔNG** gửi dữ liệu ra provider ngoài khi:

| Policy | Mô tả | Hành động router |
|--------|-------|------------------|
| `public` | Có thể chia sẻ công khai | Cho phép mọi provider trong allowlist |
| `internal` | Chỉ trong tổ chức | Chỉ provider đã ký DPA / self-hosted / local |
| `restricted` | Nhạy cảm, không xuất khỏi máy | **Chỉ local model** (ollama, llama.cpp, v.v.) |
| `pii` | Chứa PII (email, phone, tên, ID...) | **Chỉ local model**, tự động redact trước khi gửi nếu buộc phải dùng external |

**Kiểm tra**: Router đọc `data_policy` từ task context. Nếu không có model local phù hợp trong allowlist cho `restricted`/`pii` → `policy_denied`, dừng, yêu cầu chọn thủ công.

---

## 7. Cách tắt về chế độ chọn tay (manual) không mất cấu hình

- Flag toàn cục: `APELIN_ROUTER=0` (env) hoặc `--no-router` (CLI) hoặc `router.enabled=false` trong config project.
- Khi tắt: Router **không chạy**, host dùng `manual_model_config` (đã lưu từ lần chọn tay trước) để gọi model.
- Cấu hình router (allowlist, budget defaults, fallback map, policy map) **vẫn đọc được** từ file config (`~/.apel/router.config.json`) — không xóa, không ghi đè.
- Bật lại (`APELIN_ROUTER=1`) → router tiếp tục dùng cùng config, không cần thiết lập lại.

---

## 8. Tiêu chí đo (Quality / Cost / Latency) và ngưỡng chốt

Trước khi sửa mã bật router mặc định, phải chạy benchmark trên **bộ task cố định (B09/B10)** so với chọn thủ công:

| Chỉ số | Cách đo | Ngưỡng chốt (router mới bật được) |
|--------|---------|-----------------------------------|
| **Quality** | Pass rate B09/B10 (holdout) | ≥ manual_pass_rate - 2% |
| **Cost** | USD trung bình / task thành công | ≤ manual_cost × 1.1 (tăng tối đa 10%) |
| **Latency** | p50 / p95 end-to-end ms | p50 ≤ manual_p50 × 1.2; p95 ≤ manual_p95 × 1.3 |
| **Budget compliance** | % task không vượt budget | 100% |
| **Policy compliance** | % call tuân thủ data_policy | 100% |
| **Fallback rate** | % task cần fallback | < 5% |
| **Audit completeness** | % call có full audit record | 100% |

**Quy trình chốt**: Chạy 30 task mẫu (10 B09, 10 B10, 10 mixed) với router bật → thu thập metrics → so sánh baseline manual (đã đo trước) → chỉ merge khi **TẤT CẢ** ngưỡng đạt.

---

## 9. Bài kiểm (Test cases)

| ID | Mô tả | Kỳ vọng |
|----|-------|---------|
| TC5-1 | Task cần 2 vai (read+summarize) → router chọn 2 model khác nhau | Log có 2 call_id, role khác nhau, model phù hợp capability |
| TC5-2 | Model chính trả 429 → fallback sang model dự phòng | `attempt=2`, `fallback_from=model_A`, cost trong budget |
| TC5-3 | Model chính trả 503 → fallback, model dự phòng cũng 5xx | `status=error`, `error_code=5xx`, dừng, không retry tiếp |
| TC5-4 | Lỗi auth_failed (key sai/hết hạn) | `status=policy_denied`, **không fallback**, dừng ngay |
| TC5-5 | Task `data_policy=restricted` nhưng allowlist chỉ có external provider | `status=policy_denied`, router không gọi external |
| TC5-6 | Budget hết giữa chừng (call 3/5) | Call 4 bị `budget_exhausted`, dừng, summary ghi tổng đã tiêu |
| TC5-7 | Quay khóa E12: 3 key, 2 model, 1 agent → tổng attempt ≤ 3 | Không nhân 3×2×1=6 attempt |
| TC5-8 | Tắt router (`--no-router`) → chạy lại task bằng manual config | Thành công, không lỗi "config missing" |
| TC5-9 | Provider bị tắt (config `enabled=false`) | Router không chọn provider đó, chọn cái khác hoặc deny |
| TC5-10 | Task nhạy cảm (PII) → router redact hoặc chọn local-only | Không log PII, không gửi external |
| TC5-11 | Cancellation (Ctrl+C) giữa chừng | Ghi `status=cancelled`, audit trail còn lại intact |
| TC5-12 | Fallback không được phép (side effect đã write file) | `status=error`, không fallback, ghi lý do |

---

## 10. Cách lui (Rollback / Migration)

- **Tắt router ngay lập tức**: `APELIN_ROUTER=0` hoặc `router.enabled=false` — không cần deploy lại, không restart host.
- **Không đổi/xóa provider hoặc khóa** khi rollback — config cũ vẫn đọc được.
- **Policy version**: Config router có `policy_version`. Phiên bản cũ vẫn parse được (backward compatible). Migration chỉ thêm field, không xóa field.
- **Audit log**: Giữ nguyên format JSONL. Tool đọc log phải hỗ trợ đọc cả version cũ.
- **Manual config**: `manual_model_config` không bị ghi đè khi router chạy. Rollback chỉ cần đọc lại file này.

---

## 11. Rủi ro và điều KHÔNG ĐƯỢC TUYÊN BỐ

| Rủi ro | Giảm thiểu |
|--------|------------|
| Model/giá thay đổi giữa chừng (provider update pricing) | Bảng giá có ngày hiệu lực (`pricing_effective_date`), router đọc phiên bản tại thời điểm chạy; không tự nhận giá mới |
| Token ước tính khác billing thực tế | Dùng `max_tokens` + safety margin 1.2× cho estimate; log cả estimate và actual |
| Chuyên gia trùng việc (hai vai cùng đọc file) | Router kiểm tra capability overlap, gộp vai nếu có thể |
| Fan-out quá lớn gây OOM / rate limit | Giới hạn `max_concurrent_calls` (mặc định 3), queue các call vượt |
| Prompt injection qua task input | Data policy `restricted`/`pii` buộc local model; sanitize input trước khi gửi external |
| Tự củng cố sai (router học từ fallback thành công) | **Không học** trong C5. Fallback chỉ ghi log, không cập nhật allowlist/priority |
| Kỹ năng chồng nhau, context bloat | Giới hạn `max_context_tokens` cho mỗi vai; tóm tắt trước khi truyền cho vai sau |

**Điều KHÔNG ĐƯỢC TUYÊN BỐ (non-goals, không cam kết)**:
- "Router thông minh hơn chọn thủ công" — chỉ bật khi đạt ngưỡng đo, không tự nhận tốt hơn
- "Tự động tối ưu chi phí liên tục" — C5 chỉ tuân thủ budget, không tối ưu hóa
- "Hỗ trợ mọi provider/model mới ngay lập tức" — Chỉ allowlist đã duyệt, thêm mới cần review bảo mật/giá
- "Exactly-once cho mọi lệnh shell" — Chỉ đối soát job nền (C6), router không đảm bảo này
- "Không bao giờ bị timeout/rate limit" — Fallback có giới hạn, vẫn có thể thất bại
- "Zero-config" — Cần allowlist, budget, policy config trước khi dùng

---

## 12. Checklist sẵn sàng merge (Definition of Done)

- [ ] Router core (`router.ts`) + allowlist loader + budget tracker + audit logger
- [ ] Config schema (`router.config.json`) với version, allowlist, fallback_map, policy_map
- [ ] CLI flag `--router` / `--no-router` + env `APELIN_ROUTER`
- [ ] Audit log JSONL append-only, không chứa secret
- [ ] 12 bài kiểm (TC5-1..12) pass trên CI
- [ ] Benchmark 30 task: quality/cost/latency đạt ngưỡng §8
- [ ] Rollback test: tắt router mid-flight, manual config vẫn chạy
- [ ] Docs: `docs/router.md` (cách bật/tắt, config, audit log format)
- [ ] Không file nào ngoài `Documents/Plan/IDE-C5.md` bị sửa trong PR này