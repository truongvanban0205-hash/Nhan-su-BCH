-- =====================================================================
-- BẢN TIN KIỂU MẠNG XÃ HỘI: nhiều ảnh, thả cảm xúc, bình luận + trả lời,
-- sửa bài, ghim bài, tắt thông báo từng bài, báo bài mới lên điện thoại.
-- Chạy 1 lần trong Supabase → SQL Editor (cần đã chạy giai-doan-1.sql, chat-3.sql, chat-4.sql).
-- Toàn bộ trong 1 transaction: lỗi ở đâu thì không có gì bị đổi.
--
-- CHỈ THÊM: thêm cột mới vào ban_tin, thêm bảng mới, thêm hàm mới.
-- KHÔNG đổi / xoá hàm cũ (ban_tin_dang_v2, ban_tin_xoa_v2, ban_tin_lay_danh_sach vẫn dùng được).
-- Xoá bài vẫn dùng ban_tin_xoa_v2 (chủ bài hoặc ban_tin_admin như cũ).
-- Ảnh dùng chung kho 'ht-anh' + cơ chế "vé tải lên" của chat (thư mục bt/).
-- Thông báo dùng chung đường gửi của chat (_ht_day → Edge Function gui-push).
-- =====================================================================
begin;

-- 1. Cột mới cho bài viết
alter table public.ban_tin add column if not exists anh      jsonb not null default '[]'::jsonb; -- [{path, rong, cao}]
alter table public.ban_tin add column if not exists nguoi_id bigint;       -- mã nhân viên người đăng (để hiện ảnh đại diện)
alter table public.ban_tin add column if not exists sua_luc  timestamptz;  -- đã chỉnh sửa
alter table public.ban_tin add column if not exists ghim_luc timestamptz;  -- đang được ghim
-- bài cũ: gắn mã nhân viên theo tên người đăng
update public.ban_tin b set nguoi_id = e.id
  from public.employees e
 where b.nguoi_id is null and lower(trim(e.ten)) = lower(trim(b.nguoi_gui));
create index if not exists ban_tin_dv_id_idx on public.ban_tin (don_vi_id, id desc);

-- 2. Bảng mới
create table if not exists public.ban_tin_cam_xuc (
  bai_id      bigint not null references public.ban_tin(id) on delete cascade,
  employee_id bigint not null references public.employees(id) on delete cascade,
  cx          text   not null check (cx in ('👍', '❤️', '🥰', '😆', '😮', '😢', '😡')),
  luc         timestamptz not null default now(),
  primary key (bai_id, employee_id)
);
create table if not exists public.ban_tin_binh_luan (
  id          bigserial primary key,
  bai_id      bigint not null references public.ban_tin(id) on delete cascade,
  cha_id      bigint references public.ban_tin_binh_luan(id) on delete cascade, -- trả lời bình luận nào (chỉ 2 tầng như Facebook)
  nhac_id     bigint references public.employees(id) on delete set null,        -- trả lời ai (hiện tên màu)
  employee_id bigint not null references public.employees(id) on delete cascade,
  noi_dung    text   not null,
  tao_luc     timestamptz not null default now(),
  sua_luc     timestamptz
);
create index if not exists ban_tin_binh_luan_bai_idx on public.ban_tin_binh_luan (bai_id, id);
create table if not exists public.ban_tin_bl_cam_xuc (
  bl_id       bigint not null references public.ban_tin_binh_luan(id) on delete cascade,
  employee_id bigint not null references public.employees(id) on delete cascade,
  cx          text   not null check (cx in ('👍', '❤️', '🥰', '😆', '😮', '😢', '😡')),
  luc         timestamptz not null default now(),
  primary key (bl_id, employee_id)
);
create table if not exists public.ban_tin_tat_tb (
  bai_id      bigint not null references public.ban_tin(id) on delete cascade,
  employee_id bigint not null references public.employees(id) on delete cascade,
  primary key (bai_id, employee_id)
);
do $$
declare t text;
begin
  foreach t in array array['ban_tin_cam_xuc','ban_tin_binh_luan','ban_tin_bl_cam_xuc','ban_tin_tat_tb'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
end $$;

-- Vé tải ảnh: thêm mục đích 'bt' (ảnh bản tin) bên cạnh 'anh', 'av' của chat
alter table public.ht_ve drop constraint if exists ht_ve_muc_dich_check;
alter table public.ht_ve add constraint ht_ve_muc_dich_check check (muc_dich in ('anh', 'av', 'bt'));

-- 3. Hàm nội bộ
-- Xác thực bằng Họ tên + PIN (như bản tin cũ) + phải có quyền Bản tin ở đơn vị
create or replace function public._bt_nv(p_ten text, p_pin text, p_dv text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare d jsonb; v_id bigint;
begin
  d := public._nv_xac_thuc(p_ten, p_pin, p_dv);
  if coalesce(d -> 'quyen_dv' ->> 'ban_tin', '') <> 'true' then raise exception 'KHONG_CO_QUYEN'; end if;
  select id into v_id from public.employees where lower(trim(ten)) = lower(trim(d ->> 'ten')) order by id limit 1;
  if v_id is null then raise exception 'KHONG_TIM_THAY_NHAN_VIEN'; end if;
  return d || jsonb_build_object('id', v_id, 'dv', p_dv,
    'admin', coalesce(d -> 'quyen_dv' ->> 'ban_tin_admin', d -> 'quyen' ->> 'ban_tin_admin', '') = 'true');
end $$;

create or replace function public._bt_cx_json(p_bai bigint, p_bl bigint, p_me bigint)
returns jsonb language sql stable security definer set search_path = public as $$
  with x as (
    select employee_id, cx, luc from public.ban_tin_cam_xuc where p_bai is not null and bai_id = p_bai
    union all
    select employee_id, cx, luc from public.ban_tin_bl_cam_xuc where p_bl is not null and bl_id = p_bl)
  select jsonb_build_object(
    'tong', (select count(*) from x),
    'top', coalesce((select jsonb_agg(cx) from (select cx from x group by cx order by count(*) desc, min(luc) limit 3) t), '[]'::jsonb),
    'cua_toi', (select cx from x where employee_id = p_me),
    'ten', (select e.ten from x join public.employees e on e.id = x.employee_id where x.employee_id <> p_me order by x.luc desc limit 1));
$$;

create or replace function public._bt_json(p_id bigint, p_me bigint)
returns jsonb language sql stable security definer set search_path = public as $$
  select (to_jsonb(b) - 'msnv') || jsonb_build_object(
    'cx', public._bt_cx_json(b.id, null, p_me),
    'so_bl', (select count(*) from public.ban_tin_binh_luan where bai_id = b.id),
    'tat_tb', exists (select 1 from public.ban_tin_tat_tb where bai_id = b.id and employee_id = p_me),
    'cua_toi', (b.nguoi_id = p_me))
  from public.ban_tin b where b.id = p_id;
$$;

-- Kiểm ảnh gửi lên: ảnh cũ của bài (p_cu) giữ nguyên; ảnh mới phải là vé của chính người đó và đã tải lên
create or replace function public._bt_kiem_anh(p_me bigint, p_anh jsonb, p_cu jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare a jsonb; v_path text; kq jsonb := '[]'::jsonb;
begin
  if jsonb_typeof(coalesce(p_anh, '[]'::jsonb)) <> 'array' then raise exception 'ANH_KHONG_HOP_LE'; end if;
  if jsonb_array_length(coalesce(p_anh, '[]'::jsonb)) > 20 then raise exception 'TOI_DA_20_ANH'; end if;
  for a in select * from jsonb_array_elements(coalesce(p_anh, '[]'::jsonb)) loop
    v_path := a ->> 'path';
    if not exists (select 1 from jsonb_array_elements(coalesce(p_cu, '[]'::jsonb)) c where c ->> 'path' = v_path) then
      if not exists (select 1 from public.ht_ve where path = v_path and employee_id = p_me and muc_dich = 'bt'
                       and not da_dung and het_han > now() - interval '50 minutes') then raise exception 'ANH_KHONG_HOP_LE'; end if;
      if not exists (select 1 from storage.objects where bucket_id = 'ht-anh' and name = v_path) then raise exception 'ANH_CHUA_TAI_LEN'; end if;
      update public.ht_ve set da_dung = true where path = v_path;
    end if;
    kq := kq || jsonb_build_array(jsonb_build_object('path', v_path,
            'rong', least(greatest(coalesce((a ->> 'rong')::int, 0), 0), 10000),
            'cao',  least(greatest(coalesce((a ->> 'cao')::int, 0), 0), 10000)));
  end loop;
  return kq;
end $$;

-- Người nhận thông báo bài mới: thành viên đã duyệt của đơn vị có quyền Bản tin (trừ người đăng)
create or replace function public._bt_thanh_vien(p_dv text)
returns bigint[] language sql stable security definer set search_path = public as $$
  select coalesce(array_agg(distinct m.employee_id), '{}')
    from public.employee_don_vi m join public.employees e on e.id = m.employee_id
   where m.don_vi_id = p_dv and m.trang_thai = 'da_duyet'
     and coalesce((coalesce(to_jsonb(m) -> 'quyen', to_jsonb(e) -> 'quyen') ->> 'ban_tin')::boolean,
                  coalesce(to_jsonb(m) -> 'quyen', to_jsonb(e) -> 'quyen') is null);
$$;

-- Gửi thông báo (lỗi gửi thông báo không làm hỏng việc đăng bài / bình luận)
create or replace function public._bt_day(p_ids bigint[], p_tu bigint, p_title text, p_body text, p_url text, p_tag text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_ids is null or cardinality(p_ids) = 0 then return; end if;
  perform public._ht_day(jsonb_build_object('loai', 'tb', 'ids', to_jsonb(p_ids), 'tu', p_tu,
    'title', left(p_title, 120), 'body', left(coalesce(p_body, ''), 160), 'url', p_url, 'tag', p_tag));
exception when others then null;
end $$;

create or replace function public._bt_bao_bai(p_id bigint)
returns void language plpgsql security definer set search_path = public as $$
declare b public.ban_tin; v_ids bigint[];
begin
  select * into b from public.ban_tin where id = p_id;
  select coalesce(array_agg(x), '{}') into v_ids from unnest(public._bt_thanh_vien(b.don_vi_id)) x where x is distinct from b.nguoi_id;
  perform public._bt_day(v_ids, b.nguoi_id, '📰 ' || coalesce(b.nguoi_gui, 'Bản tin') || ' đã đăng bản tin',
    coalesce(nullif(trim(coalesce(b.tieu_de, '')), '') || ': ', '')
      || coalesce(nullif(trim(coalesce(b.noi_dung, '')), ''), '📷 ' || jsonb_array_length(b.anh) || ' ảnh'),
    './ban-tin.html#bai=' || p_id, 'bt-' || p_id);
exception when others then null;
end $$;

create or replace function public._bt_bao_bl(p_bl bigint)
returns void language plpgsql security definer set search_path = public as $$
declare c public.ban_tin_binh_luan; b public.ban_tin; v_ten text; v_tl bigint[] := '{}'; v_khac bigint[]; v_url text; v_nd text; v_cha bigint;
begin
  select * into c from public.ban_tin_binh_luan where id = p_bl;
  select * into b from public.ban_tin where id = c.bai_id;
  v_ten := public._ht_ten(c.employee_id);
  v_url := './ban-tin.html#bai=' || b.id || '&bl=' || c.id;
  v_nd := left(c.noi_dung, 140);
  -- người được trả lời: chủ bình luận gốc + người được nhắc tên
  if c.cha_id is not null then
    select employee_id into v_cha from public.ban_tin_binh_luan where id = c.cha_id;
    v_tl := array_remove(array_remove(array[v_cha, c.nhac_id], null), c.employee_id);
  end if;
  -- chủ bài
  if b.nguoi_id is not null and b.nguoi_id <> c.employee_id
     and not exists (select 1 from public.ban_tin_tat_tb where bai_id = b.id and employee_id = b.nguoi_id) then
    perform public._bt_day(array[b.nguoi_id], c.employee_id,
      v_ten || case when b.nguoi_id = any(v_tl) then ' đã trả lời bình luận của bạn' else ' đã bình luận về bài viết của bạn' end,
      v_nd, v_url, 'bt-' || b.id);
  end if;
  -- người được trả lời (không phải chủ bài)
  select coalesce(array_agg(distinct x), '{}') into v_tl from unnest(v_tl) x
   where x is distinct from b.nguoi_id
     and not exists (select 1 from public.ban_tin_tat_tb t where t.bai_id = b.id and t.employee_id = x);
  perform public._bt_day(v_tl, c.employee_id, v_ten || ' đã trả lời bình luận của bạn', v_nd, v_url, 'bt-' || b.id);
  -- những người khác đã bình luận bài này
  select coalesce(array_agg(distinct x.employee_id), '{}') into v_khac from public.ban_tin_binh_luan x
   where x.bai_id = b.id and x.employee_id <> c.employee_id and x.employee_id is distinct from b.nguoi_id
     and not (x.employee_id = any(v_tl))
     and not exists (select 1 from public.ban_tin_tat_tb t where t.bai_id = b.id and t.employee_id = x.employee_id);
  perform public._bt_day(v_khac, c.employee_id,
    v_ten || ' cũng đã bình luận về bài viết của ' || case when c.employee_id = b.nguoi_id then 'mình' else coalesce(b.nguoi_gui, 'Bản tin') end,
    v_nd, v_url, 'bt-' || b.id);
exception when others then null;
end $$;

-- Xoá bài → ảnh của bài vào hàng đợi xoá khỏi kho (app chat tự dọn như ảnh chat)
create or replace function public._bt_trg_xoa()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.ht_xoa_tep (path)
  select a ->> 'path' from jsonb_array_elements(coalesce(old.anh, '[]'::jsonb)) a where a ->> 'path' is not null
  on conflict do nothing;
  return old;
exception when others then return old;
end $$;
drop trigger if exists ban_tin_xoa_anh on public.ban_tin;
create trigger ban_tin_xoa_anh after delete on public.ban_tin for each row execute function public._bt_trg_xoa();

-- 4. HÀM CHO APP
-- Trang bản tin: lần đầu (p_truoc_id null) gồm bài ghim + 10 bài mới nhất; sau đó tải tiếp bài cũ hơn p_truoc_id
create or replace function public.ban_tin_trang(p_ten text, p_pin text, p_don_vi_id text,
  p_truoc_id bigint default null, p_so int default 10)
returns jsonb language plpgsql security definer set search_path = public as $$
declare d jsonb := public._bt_nv(p_ten, p_pin, p_don_vi_id); v_me bigint := (d ->> 'id')::bigint;
begin
  return coalesce((select jsonb_agg(public._bt_json(x.id, v_me) order by x.g desc nulls last, x.id desc) from (
      select id, ghim_luc as g from public.ban_tin
       where don_vi_id = p_don_vi_id and ghim_luc is not null and p_truoc_id is null
      union all
      (select id, null::timestamptz from public.ban_tin
        where don_vi_id = p_don_vi_id and ghim_luc is null and (p_truoc_id is null or id < p_truoc_id)
        order by id desc limit least(greatest(coalesce(p_so, 10), 1), 30))
    ) x), '[]'::jsonb);
end $$;

create or replace function public.ban_tin_mot_bai(p_ten text, p_pin text, p_don_vi_id text, p_id bigint)
returns jsonb language plpgsql security definer set search_path = public as $$
declare d jsonb := public._bt_nv(p_ten, p_pin, p_don_vi_id);
begin
  if not exists (select 1 from public.ban_tin where id = p_id and don_vi_id = p_don_vi_id) then raise exception 'KHONG_TIM_THAY'; end if;
  return public._bt_json(p_id, (d ->> 'id')::bigint);
end $$;

-- Có bao nhiêu bài mới (của người khác) sau bài p_sau_id → hiện nút "↑ Bài viết mới"
create or replace function public.ban_tin_so_moi(p_ten text, p_pin text, p_don_vi_id text, p_sau_id bigint)
returns int language plpgsql security definer set search_path = public as $$
declare d jsonb := public._bt_nv(p_ten, p_pin, p_don_vi_id);
begin
  return (select count(*) from public.ban_tin where don_vi_id = p_don_vi_id and id > coalesce(p_sau_id, 0)
            and nguoi_id is distinct from (d ->> 'id')::bigint);
end $$;

-- Xin vé tải 1 ảnh bản tin
create or replace function public.ban_tin_xin_ve(p_ten text, p_pin text, p_don_vi_id text, p_duoi text default 'jpg')
returns text language plpgsql security definer set search_path = public as $$
declare d jsonb := public._bt_nv(p_ten, p_pin, p_don_vi_id); v_me bigint := (d ->> 'id')::bigint; v_path text;
begin
  if (select count(*) from public.ht_ve where employee_id = v_me and het_han > now() - interval '1 hour') > 200 then
    raise exception 'GUI_QUA_NHIEU';
  end if;
  v_path := 'bt/' || regexp_replace(p_don_vi_id, '[^a-zA-Z0-9_-]', '', 'g') || '/' || replace(gen_random_uuid()::text, '-', '')
            || '.' || case when p_duoi in ('png', 'webp', 'gif') then p_duoi else 'jpg' end;
  insert into public.ht_ve (path, employee_id, muc_dich) values (v_path, v_me, 'bt');
  return v_path;
end $$;

-- Đăng bài (dùng lại ban_tin_dang cũ để giữ nguyên quy tắc lưu) + ảnh + báo thông báo
create or replace function public.ban_tin_dang_v3(p_ten text, p_pin text, p_don_vi_id text,
  p_tieu_de text default null, p_noi_dung text default null, p_mau text default null, p_icon text default null,
  p_anh jsonb default '[]'::jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare d jsonb := public._bt_nv(p_ten, p_pin, p_don_vi_id); v_me bigint := (d ->> 'id')::bigint; v_anh jsonb; r jsonb; v_id bigint;
begin
  if length(coalesce(p_noi_dung, '')) > 5000 then raise exception 'NOI_DUNG_QUA_DAI'; end if;
  v_anh := public._bt_kiem_anh(v_me, p_anh, '[]'::jsonb);
  if trim(coalesce(p_noi_dung, '')) = '' and jsonb_array_length(v_anh) = 0 then raise exception 'NOI_DUNG_RONG'; end if;
  r := public.ban_tin_dang(d ->> 'ten', d ->> 'msnv', nullif(trim(coalesce(p_tieu_de, '')), ''),
                           coalesce(p_noi_dung, ''), nullif(p_mau, ''), nullif(p_icon, ''), p_don_vi_id);
  v_id := (r ->> 'id')::bigint;
  update public.ban_tin set anh = v_anh, nguoi_id = v_me, icon = coalesce(p_icon, ''),
         mau = coalesce(nullif(p_mau, ''), mau) where id = v_id;
  perform public._bt_bao_bai(v_id);
  return public._bt_json(v_id, v_me);
end $$;

-- Sửa bài: chỉ chủ bài
create or replace function public.ban_tin_sua(p_ten text, p_pin text, p_id bigint,
  p_tieu_de text, p_noi_dung text, p_mau text, p_icon text, p_anh jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare b public.ban_tin; d jsonb; v_me bigint; v_anh jsonb;
begin
  select * into b from public.ban_tin where id = p_id;
  if b.id is null then raise exception 'KHONG_TIM_THAY'; end if;
  d := public._bt_nv(p_ten, p_pin, b.don_vi_id); v_me := (d ->> 'id')::bigint;
  if not (b.nguoi_id = v_me or (b.nguoi_id is null and lower(trim(b.nguoi_gui)) = lower(trim(d ->> 'ten')))) then
    raise exception 'CHI_CHU_BAI_DUOC_SUA';
  end if;
  if length(coalesce(p_noi_dung, '')) > 5000 then raise exception 'NOI_DUNG_QUA_DAI'; end if;
  v_anh := public._bt_kiem_anh(v_me, p_anh, b.anh);
  if trim(coalesce(p_noi_dung, '')) = '' and jsonb_array_length(v_anh) = 0 then raise exception 'NOI_DUNG_RONG'; end if;
  update public.ban_tin set tieu_de = nullif(trim(coalesce(p_tieu_de, '')), ''), noi_dung = coalesce(p_noi_dung, ''),
         mau = coalesce(nullif(p_mau, ''), mau), icon = coalesce(p_icon, ''), anh = v_anh, nguoi_id = v_me, sua_luc = now()
   where id = p_id;
  insert into public.ht_xoa_tep (path)
  select c ->> 'path' from jsonb_array_elements(b.anh) c
   where not exists (select 1 from jsonb_array_elements(v_anh) n where n ->> 'path' = c ->> 'path')
  on conflict do nothing;
  return public._bt_json(p_id, v_me);
end $$;

-- Ghim / bỏ ghim: chỉ người có quyền ban_tin_admin
create or replace function public.ban_tin_ghim(p_ten text, p_pin text, p_id bigint, p_ghim boolean)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_dv text; d jsonb;
begin
  select don_vi_id into v_dv from public.ban_tin where id = p_id;
  if v_dv is null then raise exception 'KHONG_TIM_THAY'; end if;
  d := public._bt_nv(p_ten, p_pin, v_dv);
  if not (d ->> 'admin')::boolean then raise exception 'CHI_ADMIN_BAN_TIN_DUOC_GHIM'; end if;
  update public.ban_tin set ghim_luc = case when p_ghim then now() end where id = p_id;
  return public._bt_json(p_id, (d ->> 'id')::bigint);
end $$;

-- Tắt / bật thông báo bình luận của 1 bài
create or replace function public.ban_tin_tat_tb(p_ten text, p_pin text, p_id bigint, p_tat boolean)
returns void language plpgsql security definer set search_path = public as $$
declare v_dv text; d jsonb;
begin
  select don_vi_id into v_dv from public.ban_tin where id = p_id;
  if v_dv is null then raise exception 'KHONG_TIM_THAY'; end if;
  d := public._bt_nv(p_ten, p_pin, v_dv);
  if p_tat then
    insert into public.ban_tin_tat_tb (bai_id, employee_id) values (p_id, (d ->> 'id')::bigint) on conflict do nothing;
  else
    delete from public.ban_tin_tat_tb where bai_id = p_id and employee_id = (d ->> 'id')::bigint;
  end if;
end $$;

-- Thả / đổi / bỏ cảm xúc cho bài (p_cx null = bỏ)
create or replace function public.ban_tin_cam_xuc(p_ten text, p_pin text, p_id bigint, p_cx text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_dv text; d jsonb; v_me bigint;
begin
  select don_vi_id into v_dv from public.ban_tin where id = p_id;
  if v_dv is null then raise exception 'KHONG_TIM_THAY'; end if;
  d := public._bt_nv(p_ten, p_pin, v_dv); v_me := (d ->> 'id')::bigint;
  if p_cx is null or p_cx = '' then
    delete from public.ban_tin_cam_xuc where bai_id = p_id and employee_id = v_me;
  else
    insert into public.ban_tin_cam_xuc (bai_id, employee_id, cx) values (p_id, v_me, p_cx)
    on conflict (bai_id, employee_id) do update set cx = excluded.cx, luc = now();
  end if;
  return public._bt_cx_json(p_id, null, v_me);
end $$;

-- Ai đã thả cảm xúc (bài hoặc bình luận)
create or replace function public.ban_tin_ds_cam_xuc(p_ten text, p_pin text, p_id bigint, p_bl bigint default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_dv text; d jsonb;
begin
  select b.don_vi_id into v_dv from public.ban_tin b where b.id = coalesce(p_id, (select bai_id from public.ban_tin_binh_luan where id = p_bl));
  if v_dv is null then raise exception 'KHONG_TIM_THAY'; end if;
  d := public._bt_nv(p_ten, p_pin, v_dv);
  return coalesce((select jsonb_agg(jsonb_build_object('id', x.employee_id, 'ten', e.ten, 'cx', x.cx) order by x.luc desc)
    from (select employee_id, cx, luc from public.ban_tin_cam_xuc where p_bl is null and bai_id = p_id
          union all select employee_id, cx, luc from public.ban_tin_bl_cam_xuc where p_bl is not null and bl_id = p_bl) x
    join public.employees e on e.id = x.employee_id), '[]'::jsonb);
end $$;

-- Bình luận của 1 bài (app tự xếp: bình luận gốc + phản hồi)
create or replace function public.ban_tin_bl_lay(p_ten text, p_pin text, p_id bigint)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_dv text; d jsonb; v_me bigint;
begin
  select don_vi_id into v_dv from public.ban_tin where id = p_id;
  if v_dv is null then raise exception 'KHONG_TIM_THAY'; end if;
  d := public._bt_nv(p_ten, p_pin, v_dv); v_me := (d ->> 'id')::bigint;
  return coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'cha_id', c.cha_id, 'employee_id', c.employee_id,
      'ten', e.ten, 'noi_dung', c.noi_dung, 'tao_luc', c.tao_luc, 'sua_luc', c.sua_luc,
      'nhac_id', c.nhac_id, 'nhac_ten', public._ht_ten(c.nhac_id), 'cx', public._bt_cx_json(null, c.id, v_me)) order by c.id)
    from public.ban_tin_binh_luan c join public.employees e on e.id = c.employee_id where c.bai_id = p_id), '[]'::jsonb);
end $$;

create or replace function public.ban_tin_bl_gui(p_ten text, p_pin text, p_id bigint, p_noi_dung text,
  p_cha bigint default null, p_nhac bigint default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_dv text; d jsonb; v_me bigint; v_goc bigint; v_cha_cua_cha bigint; v_id bigint;
begin
  select don_vi_id into v_dv from public.ban_tin where id = p_id;
  if v_dv is null then raise exception 'KHONG_TIM_THAY'; end if;
  d := public._bt_nv(p_ten, p_pin, v_dv); v_me := (d ->> 'id')::bigint;
  if trim(coalesce(p_noi_dung, '')) = '' then raise exception 'NOI_DUNG_RONG'; end if;
  if length(p_noi_dung) > 2000 then raise exception 'BINH_LUAN_QUA_DAI'; end if;
  if p_cha is not null then
    select id, cha_id into v_goc, v_cha_cua_cha from public.ban_tin_binh_luan where id = p_cha and bai_id = p_id;
    v_goc := coalesce(v_cha_cua_cha, v_goc); -- trả lời phản hồi → vẫn nằm dưới bình luận gốc
  end if;
  insert into public.ban_tin_binh_luan (bai_id, cha_id, nhac_id, employee_id, noi_dung)
  values (p_id, v_goc, case when v_goc is not null and p_nhac <> v_me then p_nhac end, v_me, p_noi_dung)
  returning id into v_id;
  perform public._bt_bao_bl(v_id);
  return jsonb_build_object('id', v_id, 'cha_id', v_goc, 'employee_id', v_me, 'ten', public._ht_ten(v_me),
    'noi_dung', p_noi_dung, 'tao_luc', now(), 'nhac_id', case when v_goc is not null and p_nhac <> v_me then p_nhac end,
    'nhac_ten', case when v_goc is not null and p_nhac <> v_me then public._ht_ten(p_nhac) end,
    'cx', public._bt_cx_json(null, v_id, v_me));
end $$;

-- Sửa bình luận: chỉ người viết. Xoá: người viết, chủ bài, hoặc ban_tin_admin
create or replace function public.ban_tin_bl_sua(p_ten text, p_pin text, p_bl bigint, p_noi_dung text)
returns void language plpgsql security definer set search_path = public as $$
declare c public.ban_tin_binh_luan; d jsonb;
begin
  select * into c from public.ban_tin_binh_luan where id = p_bl;
  if c.id is null then raise exception 'KHONG_TIM_THAY'; end if;
  d := public._bt_nv(p_ten, p_pin, (select don_vi_id from public.ban_tin where id = c.bai_id));
  if c.employee_id <> (d ->> 'id')::bigint then raise exception 'KHONG_CO_QUYEN'; end if;
  if trim(coalesce(p_noi_dung, '')) = '' then raise exception 'NOI_DUNG_RONG'; end if;
  if length(p_noi_dung) > 2000 then raise exception 'BINH_LUAN_QUA_DAI'; end if;
  update public.ban_tin_binh_luan set noi_dung = p_noi_dung, sua_luc = now() where id = p_bl;
end $$;

create or replace function public.ban_tin_bl_xoa(p_ten text, p_pin text, p_bl bigint)
returns void language plpgsql security definer set search_path = public as $$
declare c public.ban_tin_binh_luan; d jsonb; v_me bigint;
begin
  select * into c from public.ban_tin_binh_luan where id = p_bl;
  if c.id is null then return; end if;
  d := public._bt_nv(p_ten, p_pin, (select don_vi_id from public.ban_tin where id = c.bai_id)); v_me := (d ->> 'id')::bigint;
  if not (c.employee_id = v_me or (d ->> 'admin')::boolean
          or exists (select 1 from public.ban_tin where id = c.bai_id and nguoi_id = v_me)) then
    raise exception 'KHONG_CO_QUYEN';
  end if;
  delete from public.ban_tin_binh_luan where id = p_bl; -- phản hồi của nó tự xoá theo
end $$;

create or replace function public.ban_tin_bl_cam_xuc(p_ten text, p_pin text, p_bl bigint, p_cx text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_bai bigint; d jsonb; v_me bigint;
begin
  select bai_id into v_bai from public.ban_tin_binh_luan where id = p_bl;
  if v_bai is null then raise exception 'KHONG_TIM_THAY'; end if;
  d := public._bt_nv(p_ten, p_pin, (select don_vi_id from public.ban_tin where id = v_bai)); v_me := (d ->> 'id')::bigint;
  if p_cx is null or p_cx = '' then
    delete from public.ban_tin_bl_cam_xuc where bl_id = p_bl and employee_id = v_me;
  else
    insert into public.ban_tin_bl_cam_xuc (bl_id, employee_id, cx) values (p_bl, v_me, p_cx)
    on conflict (bl_id, employee_id) do update set cx = excluded.cx, luc = now();
  end if;
  return public._bt_cx_json(null, p_bl, v_me);
end $$;

-- Ảnh đại diện (đặt trong Tin nhắn) của nhiều người: {id: path, _toi: mã của mình}
create or replace function public.ban_tin_anh_dai_dien(p_ten text, p_pin text, p_don_vi_id text, p_ids bigint[])
returns jsonb language plpgsql security definer set search_path = public as $$
declare d jsonb := public._bt_nv(p_ten, p_pin, p_don_vi_id);
begin
  return (select coalesce(jsonb_object_agg(employee_id::text, anh), '{}'::jsonb)
          from public.ht_nguoi where anh is not null and employee_id = any(coalesce(p_ids, '{}') || (d ->> 'id')::bigint))
         || jsonb_build_object('_toi', (d ->> 'id')::bigint); -- mã nhân viên của chính mình
end $$;

-- 5. Quyền gọi hàm
do $$
declare f text;
begin
  foreach f in array array['_bt_nv(text,text,text)', '_bt_cx_json(bigint,bigint,bigint)', '_bt_json(bigint,bigint)',
    '_bt_kiem_anh(bigint,jsonb,jsonb)', '_bt_thanh_vien(text)', '_bt_day(bigint[],bigint,text,text,text,text)',
    '_bt_bao_bai(bigint)', '_bt_bao_bl(bigint)']
  loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', f);
  end loop;
  foreach f in array array['ban_tin_trang(text,text,text,bigint,int)', 'ban_tin_mot_bai(text,text,text,bigint)',
    'ban_tin_so_moi(text,text,text,bigint)', 'ban_tin_xin_ve(text,text,text,text)',
    'ban_tin_dang_v3(text,text,text,text,text,text,text,jsonb)', 'ban_tin_sua(text,text,bigint,text,text,text,text,jsonb)',
    'ban_tin_ghim(text,text,bigint,boolean)', 'ban_tin_tat_tb(text,text,bigint,boolean)',
    'ban_tin_cam_xuc(text,text,bigint,text)', 'ban_tin_ds_cam_xuc(text,text,bigint,bigint)',
    'ban_tin_bl_lay(text,text,bigint)', 'ban_tin_bl_gui(text,text,bigint,text,bigint,bigint)',
    'ban_tin_bl_sua(text,text,bigint,text)', 'ban_tin_bl_xoa(text,text,bigint)', 'ban_tin_bl_cam_xuc(text,text,bigint,text)',
    'ban_tin_anh_dai_dien(text,text,text,bigint[])']
  loop
    execute format('revoke execute on function public.%s from public', f);
    execute format('grant execute on function public.%s to anon, authenticated', f);
  end loop;
end $$;

commit;
