-- Bỏ chế độ "mặc định" cho Dự án và Loại ca: mọi dự án, mọi loại ca đều xoá được.
-- Chạy tay 1 lần trong Supabase SQL Editor.
-- Chỉ đổi cờ mac_dinh, KHÔNG xoá dự án/ca nào, KHÔNG đụng số liệu báo cáo đã lưu.
-- (Loại máy MMTB không đổi.)

update cauhinh_du_an   set mac_dinh = false where mac_dinh is distinct from false;
update cauhinh_loai_ca set mac_dinh = false where mac_dinh is distinct from false;

alter table cauhinh_du_an   alter column mac_dinh set default false;
alter table cauhinh_loai_ca alter column mac_dinh set default false;

-- Kiểm tra: 2 dòng đều phải ra 0
select 'du_an' as bang, count(*) as con_mac_dinh from cauhinh_du_an where mac_dinh
union all
select 'loai_ca', count(*) from cauhinh_loai_ca where mac_dinh;

-- Nếu sau khi chạy mà bấm Xoá vẫn báo "Không xoá được", chạy câu dưới rồi gửi kết quả cho Claude
-- (xem hàm xoá có chặn điều kiện nào khác không):
-- select pg_get_functiondef(p.oid) from pg_proc p where p.proname in ('admin_xoa_du_an','admin_xoa_loai_ca');
