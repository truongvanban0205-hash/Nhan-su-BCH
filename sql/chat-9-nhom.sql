-- =====================================================================
-- CHAT NỘI BỘ — PHẦN 9: NHÓM CHAT GIỐNG ZALO
-- Chạy 1 lần trong Supabase → SQL Editor (cần đã chạy chat-1 ... chat-8). Chạy lại nhiều lần cũng không sao.
--
--  • Trưởng nhóm (1 người) · Phó nhóm (nhiều người) · Thành viên
--  • Trưởng nhóm: giải tán nhóm, bổ nhiệm / bỏ phó nhóm, chuyển quyền trưởng nhóm, mời bất kỳ ai ra
--  • Phó nhóm: mời thành viên thường ra, đổi cài đặt nhóm
--  • Cài đặt nhóm: chỉ trưởng/phó được đổi tên nhóm / ghim tin / thêm thành viên / gửi tin
--  • Người cuối cùng rời nhóm → nhóm tự xoá (trước đây nhóm "mồ côi" vẫn nằm trong dữ liệu)
--  • Sửa: rời/mời ra trên nhóm đã bị xoá không còn báo lỗi khó hiểu
-- =====================================================================
begin;

-- 1. Thêm vai trò "pho" (phó nhóm) + cột cài đặt nhóm
do $$
declare c text;
begin
  for c in select conname from pg_constraint
            where conrelid = 'public.ht_thanh_vien'::regclass and contype = 'c'
              and pg_get_constraintdef(oid) ilike '%vai_tro%' loop
    execute format('alter table public.ht_thanh_vien drop constraint %I', c);
  end loop;
end $$;
alter table public.ht_thanh_vien add constraint ht_thanh_vien_vai_tro_check check (vai_tro in ('truong', 'pho', 'tv'));
alter table public.ht_hoi_thoai add column if not exists cai_dat jsonb not null default '{}'::jsonb;
-- cai_dat: {"doi_ten":"qtv","ghim":"qtv","them_tv":"qtv","gui_tin":"qtv"}  ("qtv" = chỉ trưởng/phó nhóm; không có = ai cũng được)

-- 2. Hàm nội bộ
create or replace function public._ht_vai_tro(p_ht bigint, p_emp bigint)
returns text language sql stable security definer set search_path = public as $$
  select vai_tro from public.ht_thanh_vien where hoi_thoai_id = p_ht and employee_id = p_emp;
$$;

-- Kiểm tra quyền theo cài đặt nhóm (trưởng/phó luôn được)
create or replace function public._ht_duoc(p_ht bigint, p_emp bigint, p_khoa text)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(t.vai_tro in ('truong', 'pho') or coalesce(h.cai_dat ->> p_khoa, '') <> 'qtv', false)
    from public.ht_hoi_thoai h join public.ht_thanh_vien t on t.hoi_thoai_id = h.id and t.employee_id = p_emp
   where h.id = p_ht;
$$;

-- Xoá hẳn 1 nhóm: đưa ảnh vào hàng đợi xoá khỏi kho, rồi xoá hội thoại (tin, thành viên... tự xoá theo)
create or replace function public._ht_xoa_nhom(p_ht bigint)
returns void language plpgsql security definer set search_path = public as $$
begin
  insert into public.ht_xoa_tep (path)
  select tep ->> 'path' from public.ht_tin_nhan
   where hoi_thoai_id = p_ht and loai = 'anh' and not tep_het_han and tep ->> 'path' is not null
  on conflict do nothing;
  delete from public.ht_hoi_thoai where id = p_ht and loai = 'nhom';
end $$;

-- Khoá gửi tin: nhóm bật "chỉ trưởng/phó được gửi tin" thì thành viên thường không gửi được
create or replace function public._ht_trg_khoa_gui()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.loai <> 'he_thong' and new.nguoi_gui is not null
     and exists (select 1 from public.ht_hoi_thoai h where h.id = new.hoi_thoai_id and h.loai = 'nhom'
                   and h.cai_dat ->> 'gui_tin' = 'qtv')
     and coalesce(public._ht_vai_tro(new.hoi_thoai_id, new.nguoi_gui), 'tv') = 'tv' then
    raise exception 'CHI_TRUONG_PHO_DUOC_GUI';
  end if;
  return new;
end $$;
drop trigger if exists ht_khoa_gui on public.ht_tin_nhan;
create trigger ht_khoa_gui before insert on public.ht_tin_nhan for each row execute function public._ht_trg_khoa_gui();

-- 3. Thêm thành viên (theo cài đặt "them_tv")
create or replace function public.ht_them_tv(p_token text, p_ht bigint, p_thanh_vien bigint[])
returns void language plpgsql security definer set search_path = public as $$
declare v_me bigint := public._ht_nv(p_token); e bigint; v_ds text := '';
begin
  if coalesce((select loai from public.ht_hoi_thoai where id = p_ht), '') <> 'nhom' then raise exception 'NHOM_KHONG_CON'; end if;
  if not public._ht_la_tv(p_ht, v_me) then raise exception 'KHONG_PHAI_THANH_VIEN'; end if;
  if not public._ht_duoc(p_ht, v_me, 'them_tv') then raise exception 'KHONG_DU_QUYEN'; end if;
  foreach e in array coalesce(p_thanh_vien, '{}') loop
    if exists (select 1 from public.employee_don_vi where employee_id = e and trang_thai = 'da_duyet')
       and not public._ht_la_tv(p_ht, e) then
      insert into public.ht_thanh_vien (hoi_thoai_id, employee_id) values (p_ht, e);
      v_ds := v_ds || case when v_ds = '' then '' else ', ' end || public._ht_ten(e);
    end if;
  end loop;
  if v_ds <> '' then perform public._ht_he_thong(p_ht, public._ht_ten(v_me) || ' đã thêm ' || v_ds || ' vào nhóm'); end if;
end $$;

-- 4. Rời nhóm (chính mình) / mời ra (trưởng: mời ai cũng được; phó: chỉ mời thành viên thường).
--    Trưởng rời mà chưa chuyển quyền → tự giao cho phó nhóm vào sớm nhất, không có phó thì người vào sớm nhất.
--    Người cuối cùng rời → nhóm tự xoá.
create or replace function public.ht_xoa_tv(p_token text, p_ht bigint, p_emp bigint)
returns void language plpgsql security definer set search_path = public as $$
declare v_me bigint := public._ht_nv(p_token); v_vt text; v_vt_kia text; v_moi bigint;
begin
  if coalesce((select loai from public.ht_hoi_thoai where id = p_ht), '') <> 'nhom' then raise exception 'NHOM_KHONG_CON'; end if;
  v_vt := public._ht_vai_tro(p_ht, v_me);
  if v_vt is null then raise exception 'KHONG_PHAI_THANH_VIEN'; end if;
  v_vt_kia := public._ht_vai_tro(p_ht, p_emp);
  if v_vt_kia is null then return; end if;
  if p_emp <> v_me and not (v_vt = 'truong' or (v_vt = 'pho' and v_vt_kia = 'tv')) then raise exception 'KHONG_DU_QUYEN'; end if;

  delete from public.ht_thanh_vien where hoi_thoai_id = p_ht and employee_id = p_emp;
  perform public._ht_bao(public._ht_kenh(p_emp), 'tin', jsonb_build_object('ht', p_ht));

  if not exists (select 1 from public.ht_thanh_vien where hoi_thoai_id = p_ht) then
    perform public._ht_xoa_nhom(p_ht);
    return;
  end if;

  perform public._ht_he_thong(p_ht, case when p_emp = v_me then public._ht_ten(v_me) || ' đã rời nhóm'
                                         else public._ht_ten(v_me) || ' đã mời ' || public._ht_ten(p_emp) || ' ra khỏi nhóm' end);

  if not exists (select 1 from public.ht_thanh_vien where hoi_thoai_id = p_ht and vai_tro = 'truong') then
    select employee_id into v_moi from public.ht_thanh_vien where hoi_thoai_id = p_ht
     order by (vai_tro = 'pho') desc, tham_gia_luc limit 1;
    update public.ht_thanh_vien set vai_tro = 'truong' where hoi_thoai_id = p_ht and employee_id = v_moi;
    perform public._ht_he_thong(p_ht, public._ht_ten(v_moi) || ' đã trở thành trưởng nhóm');
  end if;
end $$;

-- 5. Bổ nhiệm / bỏ phó nhóm (chỉ trưởng nhóm). p_vai_tro: 'pho' | 'tv'
create or replace function public.ht_dat_vai_tro(p_token text, p_ht bigint, p_emp bigint, p_vai_tro text)
returns void language plpgsql security definer set search_path = public as $$
declare v_me bigint := public._ht_nv(p_token); v_cu text;
begin
  if coalesce((select loai from public.ht_hoi_thoai where id = p_ht), '') <> 'nhom' then raise exception 'NHOM_KHONG_CON'; end if;
  if coalesce(public._ht_vai_tro(p_ht, v_me), '') <> 'truong' then raise exception 'CHI_TRUONG_NHOM'; end if;
  if p_vai_tro not in ('pho', 'tv') then raise exception 'VAI_TRO_KHONG_HOP_LE'; end if;
  v_cu := public._ht_vai_tro(p_ht, p_emp);
  if v_cu is null then raise exception 'KHONG_PHAI_THANH_VIEN'; end if;
  if v_cu = 'truong' or v_cu = p_vai_tro then return; end if;
  update public.ht_thanh_vien set vai_tro = p_vai_tro where hoi_thoai_id = p_ht and employee_id = p_emp;
  perform public._ht_he_thong(p_ht, case when p_vai_tro = 'pho'
    then public._ht_ten(v_me) || ' đã bổ nhiệm ' || public._ht_ten(p_emp) || ' làm phó nhóm'
    else public._ht_ten(v_me) || ' đã bỏ quyền phó nhóm của ' || public._ht_ten(p_emp) end);
end $$;

-- 6. Chuyển quyền trưởng nhóm (chỉ trưởng nhóm). Trưởng cũ thành thành viên thường.
create or replace function public.ht_chuyen_truong(p_token text, p_ht bigint, p_emp bigint)
returns void language plpgsql security definer set search_path = public as $$
declare v_me bigint := public._ht_nv(p_token);
begin
  if coalesce((select loai from public.ht_hoi_thoai where id = p_ht), '') <> 'nhom' then raise exception 'NHOM_KHONG_CON'; end if;
  if coalesce(public._ht_vai_tro(p_ht, v_me), '') <> 'truong' then raise exception 'CHI_TRUONG_NHOM'; end if;
  if p_emp = v_me then return; end if;
  if public._ht_vai_tro(p_ht, p_emp) is null then raise exception 'KHONG_PHAI_THANH_VIEN'; end if;
  update public.ht_thanh_vien set vai_tro = 'tv' where hoi_thoai_id = p_ht and employee_id = v_me;
  update public.ht_thanh_vien set vai_tro = 'truong' where hoi_thoai_id = p_ht and employee_id = p_emp;
  perform public._ht_he_thong(p_ht, public._ht_ten(v_me) || ' đã chuyển quyền trưởng nhóm cho ' || public._ht_ten(p_emp));
end $$;

-- 7. Giải tán nhóm (chỉ trưởng nhóm): xoá nhóm và toàn bộ tin nhắn với mọi người
create or replace function public.ht_giai_tan_nhom(p_token text, p_ht bigint)
returns void language plpgsql security definer set search_path = public as $$
declare v_me bigint := public._ht_nv(p_token); v_ten text;
begin
  select ten into v_ten from public.ht_hoi_thoai where id = p_ht and loai = 'nhom';
  if not found then raise exception 'NHOM_KHONG_CON'; end if;
  if coalesce(public._ht_vai_tro(p_ht, v_me), '') <> 'truong' then raise exception 'CHI_TRUONG_NHOM'; end if;
  perform public._ht_bao_tv(p_ht, 'giai_tan', jsonb_build_object('ht', p_ht, 'ten', v_ten, 'boi', public._ht_ten(v_me), 'tu', v_me));
  perform public._ht_bao_tv(p_ht, 'tin', jsonb_build_object('ht', p_ht));  -- để số tin chưa đọc tự cập nhật
  perform public._ht_xoa_nhom(p_ht);
end $$;

-- 8. Cài đặt nhóm (trưởng/phó). p_khoa: doi_ten | ghim | them_tv | gui_tin ; p_chi_qtv = true → chỉ trưởng/phó
create or replace function public.ht_cai_dat_nhom(p_token text, p_ht bigint, p_khoa text, p_chi_qtv boolean)
returns void language plpgsql security definer set search_path = public as $$
declare v_me bigint := public._ht_nv(p_token); v_ten text;
begin
  if coalesce((select loai from public.ht_hoi_thoai where id = p_ht), '') <> 'nhom' then raise exception 'NHOM_KHONG_CON'; end if;
  if coalesce(public._ht_vai_tro(p_ht, v_me), 'tv') = 'tv' then raise exception 'KHONG_DU_QUYEN'; end if;
  v_ten := case p_khoa when 'doi_ten' then 'đổi tên nhóm' when 'ghim' then 'ghim tin nhắn'
                       when 'them_tv' then 'thêm thành viên' when 'gui_tin' then 'gửi tin nhắn' end;
  if v_ten is null then raise exception 'CAI_DAT_KHONG_HOP_LE'; end if;
  if coalesce((select cai_dat ->> p_khoa from public.ht_hoi_thoai where id = p_ht), '') = (case when p_chi_qtv then 'qtv' else '' end) then return; end if;
  update public.ht_hoi_thoai
     set cai_dat = case when p_chi_qtv then cai_dat || jsonb_build_object(p_khoa, 'qtv') else cai_dat - p_khoa end
   where id = p_ht;
  perform public._ht_he_thong(p_ht, public._ht_ten(v_me) || case when p_chi_qtv
    then ' đã đặt: chỉ trưởng/phó nhóm được ' else ' đã cho phép mọi thành viên ' end || v_ten);
end $$;

-- 9. Đổi tên nhóm (theo cài đặt "doi_ten")
create or replace function public.ht_doi_ten_nhom(p_token text, p_ht bigint, p_ten text)
returns void language plpgsql security definer set search_path = public as $$
declare v_me bigint := public._ht_nv(p_token);
begin
  if coalesce((select loai from public.ht_hoi_thoai where id = p_ht), '') <> 'nhom' then raise exception 'NHOM_KHONG_CON'; end if;
  if not public._ht_la_tv(p_ht, v_me) then raise exception 'KHONG_PHAI_THANH_VIEN'; end if;
  if not public._ht_duoc(p_ht, v_me, 'doi_ten') then raise exception 'KHONG_DU_QUYEN'; end if;
  if trim(coalesce(p_ten, '')) = '' then raise exception 'TEN_RONG'; end if;
  if (select ten from public.ht_hoi_thoai where id = p_ht) = left(trim(p_ten), 100) then return; end if;
  update public.ht_hoi_thoai set ten = left(trim(p_ten), 100) where id = p_ht;
  perform public._ht_he_thong(p_ht, public._ht_ten(v_me) || ' đã đổi tên nhóm thành "' || left(trim(p_ten), 100) || '"');
end $$;

-- 10. Ghim / bỏ ghim (nhóm: theo cài đặt "ghim")
create or replace function public.ht_ghim(p_token text, p_ht bigint, p_tin bigint)
returns void language plpgsql security definer set search_path = public as $$
declare v_me bigint := public._ht_nv(p_token);
begin
  if not public._ht_la_tv(p_ht, v_me) then raise exception 'KHONG_PHAI_THANH_VIEN'; end if;
  if (select loai from public.ht_hoi_thoai where id = p_ht) = 'nhom' and not public._ht_duoc(p_ht, v_me, 'ghim') then
    raise exception 'KHONG_DU_QUYEN';
  end if;
  if p_tin is not null and not exists (select 1 from public.ht_tin_nhan where id = p_tin and hoi_thoai_id = p_ht and not thu_hoi) then
    raise exception 'KHONG_TIM_THAY';
  end if;
  update public.ht_hoi_thoai set ghim_tin_id = p_tin where id = p_ht;
  perform public._ht_bao_tv(p_ht, 'ghim', jsonb_build_object('ht', p_ht, 'tin', p_tin));
end $$;

-- 11. Thông tin hội thoại: thêm cài đặt nhóm, người tạo; thành viên xếp Trưởng → Phó → Thành viên
create or replace function public.ht_thong_tin(p_token text, p_ht bigint)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me bigint := public._ht_nv(p_token);
begin
  if not public._ht_la_tv(p_ht, v_me) then raise exception 'KHONG_PHAI_THANH_VIEN'; end if;
  return (select jsonb_build_object(
    'id', h.id, 'loai', h.loai, 'ten', h.ten, 'kenh', h.kenh, 'tao_boi', h.tao_boi, 'tao_luc', h.tao_luc,
    'cai_dat', h.cai_dat,
    'ghim', (select jsonb_build_object('id', m.id, 'noi_dung', case when m.thu_hoi then null else left(m.noi_dung, 200) end,
                                       'loai', m.loai, 'ten_gui', public._ht_ten(m.nguoi_gui))
             from public.ht_tin_nhan m where m.id = h.ghim_tin_id),
    'thanh_vien', (select jsonb_agg(jsonb_build_object('id', e.id, 'ten', e.ten, 'chuc_vu', e.chuc_vu, 'vai_tro', t.vai_tro,
                       'doc_den', t.doc_den, 'tat_tb', t.tat_tb,
                       'online_luc', (select online_luc from public.ht_nguoi n where n.employee_id = e.id))
                     order by case t.vai_tro when 'truong' then 0 when 'pho' then 1 else 2 end, e.ten)
                   from public.ht_thanh_vien t join public.employees e on e.id = t.employee_id where t.hoi_thoai_id = h.id))
    from public.ht_hoi_thoai h where h.id = p_ht);
end $$;

-- 12. Dọn các nhóm "mồ côi" (không còn ai) do bản cũ để lại
do $$
declare v bigint;
begin
  for v in select h.id from public.ht_hoi_thoai h
            where h.loai = 'nhom' and not exists (select 1 from public.ht_thanh_vien t where t.hoi_thoai_id = h.id) loop
    perform public._ht_xoa_nhom(v);
  end loop;
end $$;

-- 13. Quyền gọi hàm: hàm nội bộ (_ht_*) khoá; hàm ht_* cho app gọi
do $$
declare f record;
begin
  for f in
    select p.oid::regprocedure as sig, p.proname
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname in ('_ht_vai_tro', '_ht_duoc', '_ht_xoa_nhom', '_ht_trg_khoa_gui',
      'ht_them_tv', 'ht_xoa_tv', 'ht_dat_vai_tro', 'ht_chuyen_truong', 'ht_giai_tan_nhom', 'ht_cai_dat_nhom',
      'ht_doi_ten_nhom', 'ht_ghim', 'ht_thong_tin')
  loop
    execute format('revoke execute on function %s from public, anon, authenticated', f.sig);
    if f.proname like 'ht\_%' then
      execute format('grant execute on function %s to anon, authenticated', f.sig);
    end if;
  end loop;
end $$;

commit;
