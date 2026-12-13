-- KIỂM TRA: cuộc gọi đã có máy chủ chuyển tiếp (TURN) chưa? Chỉ ĐỌC, không sửa gì.
-- Chạy trong Supabase → SQL Editor.
--   co_turn = true  → đã có TURN, gọi qua 4G / Wi-Fi khác nhau sẽ nối được.
--   co_turn = false → CHƯA có TURN: hai máy khác mạng (nhất là 4G) thường "Không nối được cuộc gọi".
--                     Khi đó chạy file goi-dat-turn.sql.
select coalesce((select gia_tri from public.ht_cai_dat where khoa = 'ice'), '(chưa đặt — chỉ có STUN mặc định)') as ice_hien_tai,
       coalesce((select gia_tri from public.ht_cai_dat where khoa = 'ice') ~* '"turns?:', false) as co_turn;
