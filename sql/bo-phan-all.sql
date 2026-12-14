-- =====================================================================
-- Quyền "All" (nhập tất cả) cho tài khoản — báo cáo Nhân sự
-- Chạy 1 lần trong Supabase → SQL Editor, SAU bo-phan.sql và bo-phan-nguoi.sql.
--
-- "All" KHÔNG phải bộ phận: người vẫn thuộc bộ phận của mình, chỉ được bật thêm
-- quyền nhập/sửa mọi cột (để sửa khi bộ phận khác nhập sai hoặc chưa nhập).
-- Thêm 1 cột nhap_tat_ca (mặc định tắt) vào employee_don_vi. Không đụng dữ liệu báo cáo.
-- =====================================================================
begin;

alter table public.employee_don_vi add column if not exists nhap_tat_ca boolean not null default false;

-- Trang Quản lý tài khoản: ai đang có quyền All → {employee_id: true}
create or replace function public.admin_lay_nhap_tat_ca(p_pass text, p_don_vi_id text)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not public.admin_dang_nhap(p_pass) then raise exception 'SAI_MAT_KHAU'; end if;
  return (select coalesce(jsonb_object_agg(m.employee_id::text, true), '{}'::jsonb)
          from public.employee_don_vi m where m.don_vi_id = p_don_vi_id and m.nhap_tat_ca);
end $$;

-- Bật / tắt quyền All cho 1 tài khoản trong đơn vị
create or replace function public.admin_gan_nhap_tat_ca(p_pass text, p_employee_id bigint, p_don_vi_id text, p_bat boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.admin_dang_nhap(p_pass) then raise exception 'SAI_MAT_KHAU'; end if;
  update public.employee_don_vi set nhap_tat_ca = coalesce(p_bat, false)
   where employee_id = p_employee_id and don_vi_id = p_don_vi_id;
  if not found then raise exception 'KHONG_THUOC_DON_VI'; end if;
end $$;

-- Thay nhansu_lay_bo_phan (giống bản bo-phan-nguoi.sql) + trả thêm 'tat_ca' = người này có quyền All
create or replace function public.nhansu_lay_bo_phan(p_ten text, p_pin text, p_ngay text, p_don_vi_id text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare d jsonb; v_emp bigint; v_bp bigint; v_ed jsonb; v_all boolean;
begin
  d := public._nv_xac_thuc(p_ten, p_pin, p_don_vi_id);
  select id into v_emp from public.employees where lower(trim(ten)) = lower(trim(d ->> 'ten')) order by id limit 1;
  select bo_phan_id, nhap_tat_ca into v_bp, v_all from public.employee_don_vi where employee_id = v_emp and don_vi_id = p_don_vi_id;
  select coalesce(data -> 'editors', '{}'::jsonb) into v_ed
    from public.nhansu where ngay = p_ngay and don_vi_id = p_don_vi_id order by id limit 1;
  return jsonb_build_object(
    'cua_toi', v_bp,
    'tat_ca', coalesce(v_all, false),
    'bo_phan', public.bo_phan_lay_danh_sach(p_don_vi_id),
    'trang_thai', (select coalesce(jsonb_object_agg(t.bo_phan_id::text, jsonb_build_object(
                      'dn', t.dn, 'sua', t.sua, 'thay', t.thay, 'thay_boi', t.thay_boi)), '{}'::jsonb)
                   from public.nhansu_bo_phan t where t.don_vi_id = p_don_vi_id and t.ngay = p_ngay),
    'nguoi', (select coalesce(jsonb_object_agg(x.bp::text, x.ds), '{}'::jsonb) from (
                select m.bo_phan_id as bp, string_agg(distinct e.ten, ', ') as ds
                from jsonb_object_keys(coalesce(v_ed, '{}'::jsonb)) k
                join public.employees e on lower(trim(e.ten)) = lower(trim(split_part(k, ' - ', 1)))
                join public.employee_don_vi m on m.employee_id = e.id and m.don_vi_id = p_don_vi_id
                where m.bo_phan_id is not null
                group by m.bo_phan_id) x));
end $$;

do $$
declare f text;
begin
  foreach f in array array['admin_lay_nhap_tat_ca(text,text)', 'admin_gan_nhap_tat_ca(text,bigint,text,boolean)']
  loop
    execute format('revoke execute on function public.%s from public', f);
    execute format('grant execute on function public.%s to anon, authenticated', f);
  end loop;
end $$;

commit;
