-- ĐẶT MÁY CHỦ CHUYỂN TIẾP CUỘC GỌI (TURN) — để gọi qua 4G / khác mạng vẫn nối được (giống Zalo).
-- Chỉ đổi dòng 'ice' trong ht_cai_dat. KHÔNG đụng khoá thông báo đẩy (VAPID) hay dữ liệu khác.
--
-- Cách lấy TURN miễn phí (metered.ca có gói miễn phí, đủ cho gọi thoại nội bộ):
--   1. Đăng ký tại https://www.metered.ca/stun-turn → tạo app → mục "TURN Server" → "Add Credential".
--   2. Chép Username và Credential (mật khẩu) vào 2 chỗ <USERNAME> và <CREDENTIAL> bên dưới.
--   3. Nếu trang metered ghi địa chỉ khác "global.relay.metered.ca" thì sửa theo trang đó.
--   4. Chạy cả file trong Supabase → SQL Editor. Không cần cập nhật app, máy người dùng tự nhận khi gọi lần sau
--      (mở lại app 1 lần cho chắc).
-- (Nếu chưa thay <USERNAME>/<CREDENTIAL> thì lệnh dưới KHÔNG ghi gì — dòng kiểm tra cuối sẽ báo co_turn = false.)
insert into public.ht_cai_dat (khoa, gia_tri)
select 'ice', v from (select '[
  {"urls":"stun:stun.l.google.com:19302"},
  {"urls":"stun:stun.relay.metered.ca:80"},
  {"urls":["turn:global.relay.metered.ca:80",
           "turn:global.relay.metered.ca:80?transport=tcp",
           "turn:global.relay.metered.ca:443",
           "turns:global.relay.metered.ca:443?transport=tcp"],
   "username":"<USERNAME>", "credential":"<CREDENTIAL>"}
]'::text as v) x
where v not like '%<USERNAME>%' and v not like '%<CREDENTIAL>%' and v::jsonb is not null
on conflict (khoa) do update set gia_tri = excluded.gia_tri;

-- Kiểm tra lại: phải thấy co_turn = true
select gia_tri as ice_moi, gia_tri ~* '"turns?:' as co_turn from public.ht_cai_dat where khoa = 'ice';
