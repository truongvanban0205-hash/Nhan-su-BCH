-- =====================================================================
-- CUỘC GỌI — báo "Máy bận" giống Zalo (chạy SAU chat-8.sql)
-- Trước: chỉ báo bận khi người nhận ĐANG NÓI CHUYỆN. Người nhận đang có cuộc gọi khác đổ chuông
--        thì người gọi cứ chờ "Đang gọi..." tới hết giờ.
-- Nay:   người nhận đang nói chuyện, đang đổ chuông, hoặc đang gọi đi cho người khác → báo "Máy bận" ngay.
-- Chỉ thay hàm ht_goi, không đổi bảng, không đổi dữ liệu. Quyền dùng hàm giữ nguyên.
-- =====================================================================
create or replace function public.ht_goi(p_token text, p_ht bigint, p_loai text default 'thoai')
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me bigint := public._ht_nv(p_token); v_kia bigint; g public.ht_cuoc_goi;
begin
  perform public._ht_don_goi_treo();
  if not public._ht_la_tv(p_ht, v_me) then raise exception 'KHONG_PHAI_THANH_VIEN'; end if;
  if (select loai from public.ht_hoi_thoai where id = p_ht) <> 'rieng' then raise exception 'CHI_GOI_1_1'; end if;
  select employee_id into v_kia from public.ht_thanh_vien where hoi_thoai_id = p_ht and employee_id <> v_me limit 1;
  -- máy bận: người nhận đang nói chuyện, HOẶC đang đổ chuông / đang gọi đi cuộc khác (không tính cuộc của chính mình gọi họ)
  if exists (select 1 from public.ht_cuoc_goi
              where v_kia in (nguoi_goi, nguoi_nghe)
                and (trang_thai = 'dang_goi'
                     or (trang_thai = 'do_chuong' and tao_luc > now() - interval '60 seconds' and nguoi_goi <> v_me))) then
    raise exception 'NGUOI_NHAN_DANG_BAN';
  end if;
  -- cuộc gọi cũ của chính mình còn đổ chuông (bấm gọi 2 lần) → huỷ cái cũ
  for g in update public.ht_cuoc_goi set trang_thai = 'nho', ket_thuc_luc = now()
            where nguoi_goi = v_me and trang_thai = 'do_chuong' returning * loop
    perform public._ht_ghi_ket_thuc_goi(g);
  end loop;
  insert into public.ht_cuoc_goi (hoi_thoai_id, nguoi_goi, nguoi_nghe, loai)
  values (p_ht, v_me, v_kia, case when p_loai = 'video' then 'video' else 'thoai' end)
  returning * into g;
  perform public._ht_bao(public._ht_kenh(v_kia), 'goi', public._ht_goi_json(g));
  perform public._ht_day(jsonb_build_object('loai', 'goi', 'goi', g.id));
  return public._ht_goi_json(g);
end $$;
