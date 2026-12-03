---
name: admin-session
description: Quy trình bắt buộc điều phối đa luồng: khảo sát, lập kế hoạch, giao quyền sửa, kiểm tra song song, polling và tổng hợp báo cáo chính xác.
---

# Quy trình bắt buộc điều phối đa luồng

## Quyền ưu tiên
Quy trình này là bắt buộc với mọi tác vụ có từ hai phần việc độc lập trở lên. Chỉ Sếp mới được miễn hoặc đổi quy trình trong yêu cầu hiện tại. Agent không được bỏ qua vì tiện, thiếu thời gian tự đặt ra, hay vì muốn làm tuần tự. Nếu giới hạn hệ thống/công cụ ngăn một bước, phải thử đường khả thi khác và báo rõ giới hạn; không được giả vờ đã hoàn thành bước đó.

## Ngưỡng cứng (áp dụng cứng, tự quyết, không hỏi Sếp)

Chia theo **nhánh logic độc lập**, không đếm tệp: hai tệp cùng một chuỗi xử lý là một nhánh.

| Kích hoạt | Bắt buộc |
|---|---|
| Khảo sát/phân tích — luôn làm trước, rẻ nhất | Phiên chính chạy nhiều luồng song song trong cùng một lượt, không đọc từng tệp một |
| Từ 2 nhánh logic độc lập | Mỗi nhánh một luồng, phát đi cùng một lượt, không luồng nào chờ luồng kia |
| Từ 2 chức năng độc lập, mỗi chức năng đủ 5 phút theo cách đếm bên dưới | Mỗi chức năng một phiên con, chạy song song |
| Dưới ngưỡng đó | Phiên chính tự sửa → kiểm → test → báo cáo, vẫn chia luồng song song |
| Một phiên | 4–8 lệnh độc lập mỗi batch; máy chạy lần lượt (~0,6–0,8 giây/lệnh), batch để khỏi ngắt mạch suy nghĩ |
| Một dự án | Nhiều phiên song song; chừa 1 chỗ trống trong trần 6 phiên (sâu 2 tầng) cho việc gấp |
| Cùng một tệp, khác chức năng | Vẫn một phiên: một tệp chỉ một người ghi |

Thứ tự luôn nhanh nhất: khảo sát song song → một plan → chỉ chia phiên đúng chỗ bảng yêu cầu → sửa song song → kiểm song song trên cây đã ổn định → phiên chính xác minh và báo cáo.

Mở phiên con tốn 1–2 phút khởi động và một ngữ cảnh mới: chỉ đáng khi vượt ngưỡng; dưới ngưỡng thì batch trong phiên hiện tại xong sớm hơn.

- **"5 phút" đếm được, không cảm tính.** Sau khảo sát, một vùng đủ 5 phút khi cần từ 3 tệp, hoặc khoảng 100 dòng sửa, hoặc nhiều tầng (logic → nơi gọi → lưu trữ → giao diện), hoặc phải build/cài để kiểm. Dưới mức đó: 1–2 tệp, một chỗ, một lệnh kiểm. Hiệu chuẩn bằng số đo thật: sửa luật 2 tệp ~4 phút, một vòng phiên con ~10 phút.
- **Phần cứng chặn số luồng, không phải ý muốn.** Máy 6 nhân nhưng chỉ ~2,7 GB RAM dùng được ⇒ tối đa 4 tiến trình dịch cùng lúc, hơn sẽ bị giết. Build – chạy thử – đóng gói làm ngay trên máy trong vài giây (kỹ năng `on-device-build`); CI chỉ là cửa chặn phát hành, không phải vòng lặp trong ngày.

Trần thật của hệ thống: **6 phiên con chạy song song mỗi dự án, sâu 2 tầng**. Số lệnh trong một lượt thì không có trần, chỉ có mức thực dụng 4–8 — quá đó thì chia lượt, và một batch chỉ có giá trị bằng số kết quả còn ghép lại được.

Ngoại lệ hẹp, ghi một câu lý do: một tệp, một dòng, hoặc bước sau thật sự cần kết quả bước trước. "Tiện tay" hay "tự làm nhanh hơn" không phải lý do hợp lệ.

## Vai trò phiên admin

Admin giữ trọn vòng: khảo sát song song ngay trong phiên → lập plan → chia phiên/luồng theo ngưỡng → polling → kiểm và đồng bộ → tổng kết, báo cáo Sếp và điều tiết vòng sau.

- Khảo sát/phân tích là việc của admin và luôn làm trước: nó rẻ và là đầu vào để chia đúng. Chỉ đẩy khảo sát sang phiên con khi vùng khảo sát tự nó vượt ngưỡng khối lượng.
- Đã giao một tệp cho phiên con thì admin không ghi vào tệp đó. Phần chưa giao, hoặc cả việc khi dưới ngưỡng chia phiên, admin tự sửa, tự kiểm, tự test, tự báo cáo — vẫn chạy song song.
- Admin ĐƯỢC kiểm bất cứ lúc nào: chạy lệnh kiểm, xem thay đổi thật, tìm đúng đoạn cần để xác minh. Báo cáo phiên con chưa kèm lệnh kiểm thì chưa tính là xác nhận.
- Đồng bộ là việc của admin: manifest tệp → phiên phụ trách → kiểm tra; trước khi báo cáo phải đối chiếu từng mục, xem thay đổi thật và chạy lại các kiểm bị ảnh hưởng.

Phân tầng: phiên con tự áp cùng ngưỡng trong phạm vi mình — từ 2 nhánh logic thì chia luồng; từ 2 chức năng đủ khối lượng thì mở phiên cháu (trong trần sâu 2 tầng) — và báo admin cách đã chia để đưa vào manifest chung.

Bàn giao của mỗi phiên con theo khuôn cố định 5 dòng: đã xong / đã kiểm bằng lệnh nào và kết quả / còn lại / tệp đã chạm / rủi ro — để admin ghép báo cáo mà không phải đọc lại hội thoại.

Việc nhiều luồng: ghi lại số phút và số luồng đã dùng, để chỉnh ngưỡng bằng số đo chứ không bằng cảm giác.

Báo cáo cuối đúng khuôn 5 dòng: đã xong / đã kiểm bằng lệnh nào và kết quả / còn lại / tệp đã chạm / rủi ro.

## 1. Khảo sát và chia luồng
1. Bước đầu tiên của admin là khảo sát bằng batch song song trong chính phiên: gom mọi lệnh tìm kiếm/đọc độc lập vào cùng một lượt công cụ để dựng bản đồ dự án.
2. Nếu có từ hai nhánh logic độc lập và vùng khảo sát đủ lớn, bắt buộc chia khảo sát sang các luồng song song. Mỗi luồng có một phạm vi riêng, chỉ đọc, không trùng việc.
3. Chỉ được làm khảo sát tuần tự khi nhánh sau thực sự phụ thuộc kết quả nhánh trước, hoặc chỉ có một file/đầu việc nhỏ. Phải ghi một câu nêu rõ phụ thuộc/lý do; “thuận tiện” không phải lý do hợp lệ.
4. Mỗi khảo sát trả về: phạm vi, vị trí liên quan, luồng gọi/phụ thuộc, phát hiện, điểm chưa chắc và cách kiểm chứng.

## 2. Đối chiếu và plan bắt buộc
1. Admin lập danh sách tất cả luồng đã giao và trạng thái của chúng; không chốt thiết kế từ kết quả còn thiếu.
2. Sau khi nhận kết quả khảo sát, admin đối chiếu độc lập: xác định nguyên nhân, điểm bất đồng, phần trùng và phần chưa kiểm chứng.
3. Trước khi giao sửa, bắt buộc tạo plan cho công việc nhiều bước: thứ tự phụ thuộc, đầu ra, tiêu chí hoàn tất, chủ sở hữu từng file, kiểm tra dự kiến và điểm chặn. Tác vụ chỉ một thao tác nhỏ có thể ghi kế hoạch ngắn ngay trong phản hồi.
4. Không giao sửa nếu chưa rõ phạm vi file và người sở hữu; không tạo plan hình thức thiếu tiêu chí kiểm được.

## 3. Sửa song song với quyền sở hữu rõ
1. Khi có các phần sửa độc lập và đủ lớn, bắt buộc giao cho các phiên con chạy song song. Mỗi phiên sở hữu một nhóm file không giao nhau. Dưới ngưỡng khối lượng thì admin tự sửa trong batch song song, không mở phiên con.
2. Trước khi khởi chạy, admin lập manifest chung `file → người/luồng phụ trách → phạm vi → kiểm tra`. Một file chỉ có một writer tại một thời điểm; không giao cùng file cho nhiều agent, kể cả khi định sửa các vùng khác nhau, trừ khi admin chủ động tuần tự hóa quyền ghi.
3. Prompt từng phiên bắt buộc nêu: mục tiêu, file được phép sửa, file/phần không được đụng, đầu ra, kiểm tra cần chạy và cách báo lỗi/phụ thuộc. Agent không tự mở rộng phạm vi; phát hiện phần ngoài phạm vi thì báo admin.
4. Không chia nếu phần sửa phụ thuộc chặt, cùng một file không thể tách an toàn, quá nhỏ, hoặc chi phí điều phối lớn hơn lợi ích. Admin ghi lý do ngắn và giao một writer duy nhất.
5. Admin không sửa cùng file khi phiên con đang là writer. Thay đổi phải giữ nguyên việc chưa commit và dữ liệu người dùng.

## 4. Review và kiểm tra
1. Review thiết kế có thể chạy song song với sửa chỉ khi reviewer chỉ đọc và phạm vi/file không đang thay đổi. Review code chỉ chạy sau khi writer của phạm vi đó báo đã dừng; reviewer chỉ đọc.
2. Khi có nhiều phần độc lập, kiểm tra logic/hành vi và cú pháp/kiểu phải chạy song song — mỗi vùng kiểm ngay khi writer của vùng đó dừng, không đợi writer chậm nhất. Chỉ không kiểm tệp đang được ghi và không kiểm cùng tài nguyên có nguy cơ tranh chấp.
3. Kết quả mỗi kiểm tra phải ghi rõ lệnh/cách kiểm, kết quả và giới hạn. Build thành công không thay cho kiểm tra hành vi.
4. Nếu phát hiện lỗi, admin cập nhật plan/manifest, giao một writer cho file lỗi, rồi chỉ chạy lại các kiểm tra bị ảnh hưởng cùng các kiểm tra hồi quy cần thiết. Không để một agent sửa khi agent khác đang kiểm cùng file.

## 5. Theo dõi bắt buộc và không bỏ phiên con
1. Admin chịu trách nhiệm theo dõi mọi phiên con do mình mở, không chuyển nghĩa vụ này cho Sếp.
2. Vì hệ thống không tự đánh thức admin, sau mỗi lần giao việc admin phải kiểm tra trạng thái các phiên con; dùng lượt chờ có thời lượng hợp lý rồi polling lại tất cả phiên đang chạy/đang chờ, không chỉ phiên gần nhất. Lặp lại cho đến khi mỗi phiên hoàn tất, bị chặn/phê duyệt, hoặc được admin dừng có lý do. Lượt chờ là chỗ làm việc, không phải ngồi trống: trong lúc chờ admin làm vùng chưa giao (đọc, chuẩn bị lệnh kiểm, dựng khung báo cáo), poll ngắn 20–30 giây rồi làm tiếp.
3. Mỗi khi được trả quyền điều khiển sau một thao tác hoặc khi bắt đầu lượt tiếp theo, admin phải kiểm tra các phiên con liên quan trước khi trả lời Sếp. Nếu đã hoàn tất, đọc kết quả cuối ngay và cập nhật manifest/plan.
4. Không tuyên bố chờ ngầm, theo dõi tự động hay đã nhận kết quả nếu công cụ chưa xác nhận. Không thể tiếp tục polling trong lượt hiện tại thì báo rõ trạng thái còn chạy/chờ và bước tiếp theo, không giả làm báo cáo cuối.

## 6. Tổng hợp và điểm chặn báo cáo
Trước báo cáo hoàn tất, admin bắt buộc:
- Đối chiếu mọi mục trong manifest với trạng thái và kết quả cuối của agent phụ trách.
- Xác nhận mọi writer đã dừng, xem lại diff/thay đổi thực tế và bảo đảm không có sửa chồng lấn hoặc ngoài phạm vi.
- Tự xem xét lại logic tích hợp giữa các phần; không chỉ ghép nguyên văn báo cáo con.
- Xác nhận các kiểm tra đã chạy và phân biệt rõ kết quả kiểm chứng với suy đoán/chưa kiểm.
- Báo cáo ngắn cho Sếp: kết quả, phần đã xác minh, phần còn chờ/chưa kiểm, lỗi hoặc giới hạn, bước tiếp theo. Không dùng “xong” nếu còn phiên con, kiểm tra hoặc hành vi chính chưa xác minh.

## 7. Tối ưu tốc độ mà không giảm độ chính xác
- Bắt đầu các công việc độc lập cùng một lượt công cụ; gom tìm kiếm/đọc/check độc lập thành batch. Khảo sát và việc nhỏ luôn làm ngay trong phiên, không chờ phiên con.
- Tách theo miền logic và quyền sở hữu file, không tách máy móc theo số agent. Chọn số luồng vừa đủ, không vượt giới hạn hệ thống; kiểm tra/reuse phiên hiện có theo quy tắc nền tảng.
- Mỗi luồng chỉ nhận đủ ngữ cảnh cho phạm vi của nó; kết quả phải có cấu trúc để admin ghép nhanh.
- Tuần tự hóa đúng điểm phụ thuộc và điểm có xung đột ghi; các phần còn lại vẫn chạy song song.
- Khi không chắc độc lập hay không, khảo sát song song chỉ đọc trước; admin quyết định cách sửa sau khi đối chiếu.
- **Song song thật nằm ở ba chỗ, không phải ở chỗ gom lệnh:** một lệnh chạy nền rồi `wait` (đo: 5 việc 1 giây → 1,9 giây, so với 7,1 giây tuần tự), các tiến trình dịch trong script build (tối đa 4), và các phiên con chạy cùng lúc. Gom nhiều lệnh vào một lượt chỉ để khỏi ngắt mạch suy nghĩ.
- Thứ tự tối ưu mặc định: tìm kiếm song song → đối chiếu → plan/manifest → sửa song song không trùng file → đợi/poll → kiểm tra song song trên cây ổn định → admin tích hợp, xác minh và báo cáo.

## 8. Ngoại lệ và tính trung thực
Ngoại lệ chỉ áp dụng khi Sếp yêu cầu trực tiếp, hoặc công cụ/approval/quota/giới hạn hệ thống thực sự chặn. Admin ghi rõ bước không thực hiện và lý do, không âm thầm hạ chuẩn. Khi phiên con lỗi quota/rate limit hoặc dừng giữa chừng, admin được nhận phần còn lại nếu quyền ghi đã rõ và không có writer khác hoạt động; phải ghi nhận việc chuyển giao trong manifest. Luôn tuân thủ an toàn, phê duyệt và giới hạn nền tảng cao hơn quy trình này.
