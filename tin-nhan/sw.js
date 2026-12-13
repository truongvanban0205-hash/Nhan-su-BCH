// Service worker riêng của app "Tin nhắn" (thư mục tin-nhan/).
// Dùng chung toàn bộ xử lý của sw.js gốc (thông báo tin nhắn, cuộc gọi, số chưa đọc...),
// chỉ khác phạm vi: thông báo đi ra từ biểu tượng app Tin nhắn, bấm vào thì mở app Tin nhắn.
importScripts('../sw.js');
