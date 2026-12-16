-- =====================================================================
-- Cấu hình Nhân sự (Dự án, Loại ca, Tên ca riêng, Ẩn ca theo dự án) sửa được
-- ngay trong Báo cáo nhân sự › 🔒 Quản lý › ⚙️ Cấu hình Nhân sự, bằng MẬT KHẨU VẬN HÀNH.
-- Chạy 1 lần trong Supabase → SQL Editor.
--
-- CHỈ THÊM hàm mới (tiền tố vh_), KHÔNG sửa các hàm admin_* cũ của Quản lý chung.
-- Mỗi hàm kiểm tra mật khẩu vận hành của đơn vị (baocao_kiem_tra_mat_khau, máy chủ nhận cả
-- mật khẩu Quản lý chung để dự phòng) VÀ kiểm tra dòng sửa thuộc đúng đơn vị đó, để mật khẩu
-- vận hành của đơn vị này không sửa được cấu hình của đơn vị khác.
-- =====================================================================
begin;

create or replace function public._vh_kiem(p_pass text, p_dv text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_dv is null or p_dv = '' or not coalesce(public.baocao_kiem_tra_mat_khau(p_pass, p_dv), false) then
    raise exception 'SAI_MAT_KHAU';
  end if;
end $$;

create or replace function public._vh_du_an_cua(p_id bigint, p_dv text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from public.cauhinh_du_an where id = p_id and don_vi_id = p_dv) then
    raise exception 'KHONG_THUOC_DON_VI';
  end if;
end $$;

create or replace function public._vh_ca_cua(p_id bigint, p_dv text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from public.cauhinh_loai_ca where id = p_id and don_vi_id = p_dv) then
    raise exception 'KHONG_THUOC_DON_VI';
  end if;
end $$;

-- ---------- DỰ ÁN ----------
create or replace function public.vh_them_du_an(p_pass text, p_don_vi_id text, p_ten text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_new public.cauhinh_du_an%rowtype;
begin
  perform public._vh_kiem(p_pass, p_don_vi_id);
  if trim(coalesce(p_ten, '')) = '' then raise exception 'TEN_RONG'; end if;
  insert into public.cauhinh_du_an(ten, thu_tu, don_vi_id)
  values (trim(p_ten),
          (select coalesce(max(thu_tu), 0) + 1 from public.cauhinh_du_an where don_vi_id = p_don_vi_id),
          p_don_vi_id)
  returning * into v_new;
  return row_to_json(v_new)::jsonb;
end $$;

create or replace function public.vh_doi_ten_du_an(p_pass text, p_don_vi_id text, p_id bigint, p_ten_moi text)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public._vh_kiem(p_pass, p_don_vi_id);
  perform public._vh_du_an_cua(p_id, p_don_vi_id);
  if trim(coalesce(p_ten_moi, '')) = '' then raise exception 'TEN_RONG'; end if;
  update public.cauhinh_du_an set ten = trim(p_ten_moi) where id = p_id;
end $$;

-- p_truong: 'an_nhansu' | 'an_mmtb' | 'ho_tro'
create or replace function public.vh_dat_co_du_an(p_pass text, p_don_vi_id text, p_id bigint, p_truong text, p_gia_tri boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public._vh_kiem(p_pass, p_don_vi_id);
  perform public._vh_du_an_cua(p_id, p_don_vi_id);
  if p_truong = 'an_nhansu' then
    update public.cauhinh_du_an set an_nhansu = coalesce(p_gia_tri, false) where id = p_id;
  elsif p_truong = 'an_mmtb' then
    update public.cauhinh_du_an set an_mmtb = coalesce(p_gia_tri, false) where id = p_id;
  elsif p_truong = 'ho_tro' then
    update public.cauhinh_du_an set ho_tro = coalesce(p_gia_tri, false) where id = p_id;
  else
    raise exception 'TRUONG_KHONG_HOP_LE';
  end if;
end $$;

create or replace function public.vh_xoa_du_an(p_pass text, p_don_vi_id text, p_id bigint)
returns boolean language plpgsql security definer set search_path = public as $$
begin
  perform public._vh_kiem(p_pass, p_don_vi_id);
  perform public._vh_du_an_cua(p_id, p_don_vi_id);
  if exists (select 1 from public.cauhinh_du_an where id = p_id and mac_dinh) then
    raise exception 'KHONG_THE_XOA_MAC_DINH';
  end if;
  delete from public.cauhinh_du_an where id = p_id;
  return found;
end $$;

create or replace function public.vh_doi_thu_tu_du_an(p_pass text, p_don_vi_id text, p_id1 bigint, p_id2 bigint)
returns void language plpgsql security definer set search_path = public as $$
declare v_tt1 integer; v_tt2 integer;
begin
  perform public._vh_kiem(p_pass, p_don_vi_id);
  perform public._vh_du_an_cua(p_id1, p_don_vi_id);
  perform public._vh_du_an_cua(p_id2, p_don_vi_id);
  select thu_tu into v_tt1 from public.cauhinh_du_an where id = p_id1 for update;
  select thu_tu into v_tt2 from public.cauhinh_du_an where id = p_id2 for update;
  update public.cauhinh_du_an set thu_tu = v_tt2 where id = p_id1;
  update public.cauhinh_du_an set thu_tu = v_tt1 where id = p_id2;
end $$;

-- ---------- LOẠI CA ----------
create or replace function public.vh_them_loai_ca(p_pass text, p_don_vi_id text, p_ma text, p_ten_mac_dinh text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_new public.cauhinh_loai_ca%rowtype;
begin
  perform public._vh_kiem(p_pass, p_don_vi_id);
  if trim(coalesce(p_ten_mac_dinh, '')) = '' then raise exception 'TEN_RONG'; end if;
  if exists (select 1 from public.cauhinh_loai_ca where don_vi_id = p_don_vi_id and ma = trim(p_ma)) then
    raise exception 'MA_DA_TON_TAI';
  end if;
  insert into public.cauhinh_loai_ca(ma, ten_mac_dinh, thu_tu, don_vi_id)
  values (trim(p_ma), trim(p_ten_mac_dinh),
          (select coalesce(max(thu_tu), 0) + 1 from public.cauhinh_loai_ca where don_vi_id = p_don_vi_id),
          p_don_vi_id)
  returning * into v_new;
  return row_to_json(v_new)::jsonb;
end $$;

create or replace function public.vh_doi_ten_ca(p_pass text, p_don_vi_id text, p_id bigint, p_ten_moi text)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public._vh_kiem(p_pass, p_don_vi_id);
  perform public._vh_ca_cua(p_id, p_don_vi_id);
  if trim(coalesce(p_ten_moi, '')) = '' then raise exception 'TEN_RONG'; end if;
  update public.cauhinh_loai_ca set ten_mac_dinh = trim(p_ten_moi) where id = p_id;
end $$;

create or replace function public.vh_an_hien_ca(p_pass text, p_don_vi_id text, p_id bigint, p_an boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public._vh_kiem(p_pass, p_don_vi_id);
  perform public._vh_ca_cua(p_id, p_don_vi_id);
  update public.cauhinh_loai_ca set an = coalesce(p_an, false) where id = p_id;
end $$;

create or replace function public.vh_xoa_loai_ca(p_pass text, p_don_vi_id text, p_id bigint)
returns boolean language plpgsql security definer set search_path = public as $$
begin
  perform public._vh_kiem(p_pass, p_don_vi_id);
  perform public._vh_ca_cua(p_id, p_don_vi_id);
  if exists (select 1 from public.cauhinh_loai_ca where id = p_id and mac_dinh) then
    raise exception 'KHONG_THE_XOA_MAC_DINH';
  end if;
  delete from public.cauhinh_loai_ca where id = p_id;
  return found;
end $$;

create or replace function public.vh_doi_thu_tu_loai_ca(p_pass text, p_don_vi_id text, p_id1 bigint, p_id2 bigint)
returns void language plpgsql security definer set search_path = public as $$
declare v_tt1 integer; v_tt2 integer;
begin
  perform public._vh_kiem(p_pass, p_don_vi_id);
  perform public._vh_ca_cua(p_id1, p_don_vi_id);
  perform public._vh_ca_cua(p_id2, p_don_vi_id);
  select thu_tu into v_tt1 from public.cauhinh_loai_ca where id = p_id1 for update;
  select thu_tu into v_tt2 from public.cauhinh_loai_ca where id = p_id2 for update;
  update public.cauhinh_loai_ca set thu_tu = v_tt2 where id = p_id1;
  update public.cauhinh_loai_ca set thu_tu = v_tt1 where id = p_id2;
end $$;

create or replace function public.vh_dat_loai_nghi(p_pass text, p_don_vi_id text, p_id bigint)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public._vh_kiem(p_pass, p_don_vi_id);
  perform public._vh_ca_cua(p_id, p_don_vi_id);
  update public.cauhinh_loai_ca set la_nghi = (id = p_id) where don_vi_id = p_don_vi_id;
end $$;

-- ---------- TÊN CA RIÊNG / ẨN CA THEO DỰ ÁN ----------
create or replace function public.vh_luu_ten_ca_rieng(p_pass text, p_don_vi_id text, p_du_an text, p_ma_ca text, p_ten_rieng text)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public._vh_kiem(p_pass, p_don_vi_id);
  if trim(coalesce(p_ten_rieng, '')) = '' then
    delete from public.cauhinh_ten_ca_rieng
     where don_vi_id = p_don_vi_id and du_an = p_du_an and ma_ca = p_ma_ca;
    return;
  end if;
  insert into public.cauhinh_ten_ca_rieng(du_an, ma_ca, ten_rieng, don_vi_id)
  values (p_du_an, p_ma_ca, trim(p_ten_rieng), p_don_vi_id)
  on conflict (don_vi_id, du_an, ma_ca) do update set ten_rieng = excluded.ten_rieng;
end $$;

create or replace function public.vh_an_hien_ca_du_an(p_pass text, p_don_vi_id text, p_du_an_id bigint, p_ma_ca text, p_an boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public._vh_kiem(p_pass, p_don_vi_id);
  perform public._vh_du_an_cua(p_du_an_id, p_don_vi_id);
  if p_an then
    insert into public.ns_ca_an (don_vi_id, du_an_id, ma_ca) values (p_don_vi_id, p_du_an_id, p_ma_ca)
    on conflict do nothing;
  else
    delete from public.ns_ca_an where don_vi_id = p_don_vi_id and du_an_id = p_du_an_id and ma_ca = p_ma_ca;
  end if;
end $$;

-- Hàm phụ _vh_* chỉ dùng nội bộ, không cho gọi thẳng từ app
revoke execute on function public._vh_kiem(text, text) from public, anon, authenticated;
revoke execute on function public._vh_du_an_cua(bigint, text) from public, anon, authenticated;
revoke execute on function public._vh_ca_cua(bigint, text) from public, anon, authenticated;

commit;
