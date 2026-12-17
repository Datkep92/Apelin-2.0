// Một mô-đun nhỏ, tự chứa, để đo bộ trích quan hệ mã: phần khai báo ở tệp này,
// lời gọi ở tệp kia. Không nhập mô-đun nào bên ngoài, nên bộ đọc chạy được ở mọi
// nơi — kể cả máy này — và câu trả lời «đã giải» mới nói lên điều gì.
//
// Đừng "sửa cho đẹp": bài đo cần đúng một khai báo và đúng một lời gọi.
func doThing(value: Int) -> Int {
    value + 1
}
