-- =====================================================================
-- BẢNG THEO DÕI BỘ PHẬN cho báo cáo MMTB (giống Nhân sự)
-- Chạy 1 lần trong Supabase → SQL Editor. Cần đã chạy bo-phan.sql trước
-- (dùng bảng bo_phan, cột employee_don_vi.bo_phan_id, hàm bo_phan_lay_danh_sach, _nv_xac_thuc).
--
-- KHÔNG đụng dữ liệu báo cáo và KHÔNG đụng bảng nhansu_bo_phan của Nhân sự:
-- trạng thái MMTB lưu ở bảng RIÊNG mmtb_bo_phan.
-- Cột trong MMTB là loại máy (không gán bộ phận) → người của bộ phận nào sửa
-- thì bộ phận đó được tính "đã báo cáo (có chỉnh sửa)".
-- =====================================================================
begin;

create table if not exists public.mmtb_bo_phan (
  don_vi_id  text   not null,
  ngay       text   not null,             -- 'YYYY-MM-DD', giống mmtb.ngay
  bo_phan_id bigint not null references public.bo_phan(id) on delete cascade,
  dn         boolean not null default false, -- người của bộ phận đã vào báo cáo MMTB
  sua        boolean not null default false, -- người của bộ phận đã sửa / bấm "Không đổi"
  thay       boolean not null default false, -- (dự phòng, giữ cùng dạng với Nhân sự)
  thay_boi   text,
  cap_nhat   timestamptz not null default now(),
  primary key (don_vi_id, ngay, bo_phan_id)
);
alter table public.mmtb_bo_phan enable row level security;
revoke all on public.mmtb_bo_phan from anon, authenticated;

-- Ghi trạng thái trong ngày — server tự xác định người này thuộc bộ phận nào
-- p_loai: 'login' | 'edit' | 'khong_doi'
create or replace function public.mmtb_ghi_bo_phan(
  p_ten text, p_pin text, p_ngay text, p_don_vi_id text, p_loai text)
returns boolean language plpgsql security definer set search_path = public as $$
declare d jsonb; v_emp bigint; v_bp bigint;
begin
  if p_loai not in ('login', 'edit', 'khong_doi') then raise exception 'LOAI_KHONG_HOP_LE'; end if;
  d := public._nv_xac_thuc(p_ten, p_pin, p_don_vi_id);
  select id into v_emp from public.employees where lower(trim(ten)) = lower(trim(d ->> 'ten')) order by id limit 1;
  select bo_phan_id into v_bp from public.employee_don_vi where employee_id = v_emp and don_vi_id = p_don_vi_id;
  if v_bp is null then return false; end if;
  insert into public.mmtb_bo_phan as t (don_vi_id, ngay, bo_phan_id, dn, sua)
  values (p_don_vi_id, p_ngay, v_bp, true, p_loai <> 'login')
  on conflict (don_vi_id, ngay, bo_phan_id) do update
    set dn = true, sua = t.sua or excluded.sua, cap_nhat = now();
  return true;
end $$;

-- Đọc bảng theo dõi MMTB của 1 ngày (phải đăng nhập)
create or replace function public.mmtb_lay_bo_phan(p_ten text, p_pin text, p_ngay text, p_don_vi_id text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare d jsonb; v_emp bigint; v_bp bigint; v_ed jsonb;
begin
  d := public._nv_xac_thuc(p_ten, p_pin, p_don_vi_id);
  select id into v_emp from public.employees where lower(trim(ten)) = lower(trim(d ->> 'ten')) order by id limit 1;
  select bo_phan_id into v_bp from public.employee_don_vi where employee_id = v_emp and don_vi_id = p_don_vi_id;
  select coalesce(data -> 'editors', '{}'::jsonb) into v_ed
    from public.mmtb where ngay = p_ngay and don_vi_id = p_don_vi_id order by id limit 1;
  return jsonb_build_object(
    'cua_toi', v_bp,
    'bo_phan', public.bo_phan_lay_danh_sach(p_don_vi_id),
    'trang_thai', (select coalesce(jsonb_object_agg(t.bo_phan_id::text, jsonb_build_object(
                      'dn', t.dn, 'sua', t.sua, 'thay', t.thay, 'thay_boi', t.thay_boi)), '{}'::jsonb)
                   from public.mmtb_bo_phan t where t.don_vi_id = p_don_vi_id and t.ngay = p_ngay),
    -- {bo_phan_id: "Tên A, Tên B"} — người thuộc bộ phận đã vào / đã sửa MMTB ngày đó
    'nguoi', (select coalesce(jsonb_object_agg(x.bp::text, x.ds), '{}'::jsonb) from (
                select m.bo_phan_id as bp, string_agg(distinct e.ten, ', ') as ds
                from jsonb_object_keys(coalesce(v_ed, '{}'::jsonb)) k
                join public.employees e on lower(trim(e.ten)) = lower(trim(split_part(k, ' - ', 1)))
                join public.employee_don_vi m on m.employee_id = e.id and m.don_vi_id = p_don_vi_id
                where m.bo_phan_id is not null
                group by m.bo_phan_id) x));
end $$;

revoke execute on function public.mmtb_ghi_bo_phan(text, text, text, text, text) from public;
grant execute on function public.mmtb_ghi_bo_phan(text, text, text, text, text) to anon, authenticated;
revoke execute on function public.mmtb_lay_bo_phan(text, text, text, text) from public;
grant execute on function public.mmtb_lay_bo_phan(text, text, text, text) to anon, authenticated;

commit;
