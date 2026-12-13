/* Tin nhắn nổi ở trang chủ:
   - Bong bóng kéo thả tới bất cứ đâu trên màn hình (tự bám mép, nhớ vị trí), hiện số tin chưa đọc.
   - Bấm → mở khung chat NỔI ngay trên trang (không rời trang) → vừa nhắn tin vừa làm báo cáo.
     Thu nhỏ lại bong bóng thì khung chat vẫn chạy ngầm (vẫn nhận tin, cuộc gọi vẫn tiếp tục).
   - Có cuộc gọi đến khi chưa mở khung chat: hiện khung đổ chuông, bấm Nghe là mở khung chat để bắt máy. */
(function(){
  if(window.__chatNut) return; window.__chatNut = true;
  var URL_ = 'https://jqwjzvucwvlwbcgxhath.supabase.co', KEY = 'sb_publishable_hI0g6zHtG2aWOkmMCm8d5g_t1wspsgv';
  var LS_VT = 'bch_chat_nut_vt';
  var ICON = '<svg viewBox="0 0 24 24" width="26" height="26" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M7.9 20A9 9 0 1 0 4 16.1L2 22Z"/></svg>';

  var st = document.createElement('style');
  st.textContent =
    '#cn-nut{position:fixed;width:54px;height:54px;border-radius:50%;background:#0068ff;color:#fff;display:flex;align-items:center;justify-content:center;'
    + 'box-shadow:0 4px 14px rgba(0,104,255,.45);z-index:9000;cursor:grab;touch-action:none;user-select:none;-webkit-user-select:none;transition:left .2s,top .2s,opacity .2s}'
    + '#cn-nut.keo{transition:none;cursor:grabbing;opacity:.85}'
    + '#cn-so{display:none;position:absolute;top:-4px;right:-4px;background:#e53935;color:#fff;font-size:11px;font-weight:800;'
    + 'min-width:20px;height:20px;border-radius:10px;padding:0 5px;align-items:center;justify-content:center;border:2px solid #fff;font-family:sans-serif}'
    + '#cn-khung{position:fixed;z-index:9001;background:#fff;border-radius:14px;box-shadow:0 10px 40px rgba(0,0,0,.3);overflow:hidden;display:none;'
    + 'width:380px;height:min(620px,calc(100vh - 32px))}'
    + '#cn-khung iframe{width:100%;height:100%;border:0;display:block}'
    + '@media (max-width:767px){#cn-khung{left:0!important;width:100vw;border-radius:0}}';
  document.head.appendChild(st);

  var nut = document.createElement('div');
  nut.id = 'cn-nut'; nut.title = 'Tin nhắn (kéo để di chuyển)'; nut.innerHTML = ICON + '<span id="cn-so"></span>';
  document.body.appendChild(nut);

  /* ---------- vị trí + kéo thả ---------- */
  function datViTri(x, y){
    var w = window.innerWidth, h = window.innerHeight, s = 54;
    x = Math.max(6, Math.min(w - s - 6, x)); y = Math.max(6, Math.min(h - s - 6, y));
    nut.style.left = x + 'px'; nut.style.top = y + 'px';
  }
  function bamMep(){ // thả ra → tự bám mép trái/phải gần nhất
    var r = nut.getBoundingClientRect(), w = window.innerWidth;
    datViTri(r.left + 27 < w / 2 ? 6 : w - 60, r.top);
    try{ localStorage.setItem(LS_VT, JSON.stringify({ phai: r.left + 27 >= w / 2, y: r.top / window.innerHeight })); }catch(e){}
  }
  (function khoiTao(){
    var vt = null; try{ vt = JSON.parse(localStorage.getItem(LS_VT) || 'null'); }catch(e){}
    var w = window.innerWidth, h = window.innerHeight;
    if(vt) datViTri(vt.phai ? w - 60 : 6, vt.y * h); else datViTri(w - 70, h - 140);
  })();
  window.addEventListener('resize', function(){ var r = nut.getBoundingClientRect(); datViTri(r.left, r.top); bamMep(); });
  var keo = null;
  nut.addEventListener('pointerdown', function(e){
    var r = nut.getBoundingClientRect();
    keo = { x: e.clientX, y: e.clientY, dx: e.clientX - r.left, dy: e.clientY - r.top, di: false };
    nut.setPointerCapture(e.pointerId);
  });
  nut.addEventListener('pointermove', function(e){
    if(!keo) return;
    if(!keo.di && Math.abs(e.clientX - keo.x) + Math.abs(e.clientY - keo.y) < 8) return;
    keo.di = true; nut.classList.add('keo');
    datViTri(e.clientX - keo.dx, e.clientY - keo.dy);
  });
  nut.addEventListener('pointerup', function(){
    if(!keo) return;
    var di = keo.di; keo = null; nut.classList.remove('keo');
    if(di) bamMep(); else moKhung();
  });
  nut.addEventListener('pointercancel', function(){ if(keo){ keo = null; nut.classList.remove('keo'); bamMep(); } });

  /* ---------- khung chat nổi ---------- */
  var khung = null, ifr = null;
  function taoKhung(hash){
    khung = document.createElement('div'); khung.id = 'cn-khung';
    ifr = document.createElement('iframe'); // nút thu nhỏ nằm sẵn ở góc trái trên của trang chat
    ifr.src = 'chat.html' + (hash || '');
    ifr.allow = 'camera; microphone; autoplay; clipboard-write; screen-wake-lock';
    khung.appendChild(ifr);
    document.body.appendChild(khung);
  }
  function moKhung(hash){
    if(!khung) taoKhung(hash);
    else if(hash){ try{ ifr.contentWindow.location.hash = hash.replace(/^#/, ''); }catch(e){ ifr.src = 'chat.html' + hash; } }
    // máy tính: đặt khung cạnh bong bóng
    var r = nut.getBoundingClientRect(), w = window.innerWidth, h = window.innerHeight, kw = 380, kh = Math.min(620, h - 32);
    var x = r.left + 27 < w / 2 ? r.right + 10 : r.left - kw - 10;
    x = Math.max(8, Math.min(w - kw - 8, x));
    var y = Math.max(8, Math.min(h - kh - 8, r.top - kh / 2));
    khung.style.left = x + 'px'; khung.style.top = y + 'px'; khung.style.height = kh + 'px';
    khung.style.display = 'block';
    if(window.innerWidth < 768){ nut.style.display = 'none'; document.documentElement.style.overflow = 'hidden'; } // trang báo cáo phía sau không bị cuộn theo
    khopBanPhim();
    dongGoi(); // khung chat tự lo cuộc gọi
  }
  /* Điện thoại: mở bàn phím thì trình duyệt KHÔNG thu nhỏ trang mà "trượt" vùng nhìn lên trên → khung chat
     (đặt theo trang) bị đẩy lên, mất thanh tiêu đề. Cách sửa: luôn đặt khung khít đúng vùng đang nhìn thấy. */
  function khopBanPhim(){
    if(!khung || khung.style.display === 'none' || window.innerWidth >= 768) return;
    var vv = window.visualViewport;
    khung.style.top = (vv ? vv.offsetTop : 0) + 'px';
    khung.style.height = (vv ? vv.height : window.innerHeight) + 'px';
  }
  if(window.visualViewport){
    window.visualViewport.addEventListener('resize', khopBanPhim);
    window.visualViewport.addEventListener('scroll', khopBanPhim);
  }
  window.addEventListener('resize', khopBanPhim);
  function thuNho(){
    if(khung) khung.style.display = 'none';
    nut.style.display = 'flex';
    document.documentElement.style.overflow = '';
    demChuaDoc();
  }
  window.addEventListener('message', function(e){
    if(e.origin !== location.origin || !e.data) return;
    if(e.data.chat === 'thu_nho') thuNho();
    if(e.data.chat === 'mo') moKhung();          // khung đang thu nhỏ mà có cuộc gọi đến → bung ra
    if(e.data.chat === 'chua_doc') demChuaDoc();
  });

  /* ---------- số tin chưa đọc + nghe cuộc gọi ---------- */
  function the(){ try{ return (JSON.parse(localStorage.getItem('bch_nv_login_v2') || '{}') || {}).token || ''; }catch(e){ return ''; } }
  var sb = window.sc || (window.supabase && window.supabase.createClient(URL_, KEY));
  if(!sb) return;
  async function demChuaDoc(){
    var t = the(); if(!t) return;
    try{
      var r = await sb.rpc('ht_tong_chua_doc', { p_token: t });
      var el = document.getElementById('cn-so');
      try{ if(navigator.setAppBadge && !r.error){ if(r.data > 0) navigator.setAppBadge(r.data).catch(function(){}); else navigator.clearAppBadge().catch(function(){}); } }catch(e){} // số trên biểu tượng app
      if(r.error || !r.data){ el.style.display = 'none'; return; }
      el.textContent = r.data > 99 ? '99+' : r.data; el.style.display = 'flex';
    }catch(e){}
  }
  async function nghe(){
    var t = the(); if(!t) return;
    try{
      var r = await sb.rpc('ht_toi', { p_token: t });
      if(r.error || !r.data || !r.data.kenh) return;
      var tre = null, toiId = r.data.id;
      sb.channel('u:' + r.data.kenh, { config: { broadcast: { self: false } } })
        .on('broadcast', { event: 'tin' }, function(m){ clearTimeout(tre); tre = setTimeout(demChuaDoc, 500); if(!khung && m.payload && m.payload.tu && m.payload.tu !== toiId) tich(m.payload.ht); })
        .on('broadcast', { event: 'xem' }, function(){ clearTimeout(tre); tre = setTimeout(demChuaDoc, 500); })
        .on('broadcast', { event: 'goi' }, function(m){ if(m.payload && m.payload.nguoi_nghe === toiId && !khung) goiDen(m.payload, toiId); })
        .on('broadcast', { event: 'goi_kt' }, function(m){ if(m.payload && dangDo && m.payload.id === dangDo.id) dongGoi(); })
        .subscribe();
    }catch(e){}
  }

  var dangDo = null, chuong = null, AC = null, hoiGoi = null;
  ['pointerdown', 'keydown', 'touchstart'].forEach(function(ev){
    document.addEventListener(ev, function(){ try{ if(!AC) AC = new (window.AudioContext || window.webkitAudioContext)(); if(AC.state === 'suspended') AC.resume(); }catch(e){} }, { passive: true });
  });
  // Tin nhắn mới khi đang ở trang chủ: kêu "tích tích" ngắn (khung chat đã mở thì khung chat tự kêu; hội thoại tắt thông báo thì im)
  var tichLuc = 0;
  function tich(ht){
    if(dangDo || Date.now() - tichLuc < 1000) return;
    try{ if((JSON.parse(localStorage.getItem('bch_ht_tat_tb') || '[]') || []).indexOf(ht) >= 0) return; }catch(e){}
    tichLuc = Date.now();
    try{
      if(!AC) return; if(AC.state === 'suspended') AC.resume();
      var t = AC.currentTime;
      [0, 0.14].forEach(function(x){
        var o = AC.createOscillator(), gn = AC.createGain();
        o.frequency.value = 1600; gn.gain.setValueAtTime(0, t + x); gn.gain.linearRampToValueAtTime(0.18, t + x + 0.005); gn.gain.linearRampToValueAtTime(0, t + x + 0.06);
        o.connect(gn); gn.connect(AC.destination); o.start(t + x); o.stop(t + x + 0.07);
      });
    }catch(e){}
  }
  function esc(s){ return String(s == null ? '' : s).replace(/[&<>"']/g, function(c){ return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]; }); }
  var toiId = null;
  function goiDen(g, id){
    toiId = id;
    if(dangDo) return;
    dangDo = g;
    var d = document.createElement('div');
    d.id = 'cn-goi';
    // Màn hình cuộc gọi đến TOÀN MÀN HÌNH (giống Zalo): ảnh/chữ cái đầu, tên, 2 nút tròn Từ chối / Nghe
    d.style.cssText = 'position:fixed;inset:0;z-index:9999;background:linear-gradient(160deg,#0b2a5b,#081c36);color:#fff;display:flex;flex-direction:column;'
      + 'align-items:center;justify-content:space-between;padding:max(60px,env(safe-area-inset-top)) 16px max(50px,env(safe-area-inset-bottom));font-family:sans-serif;text-align:center';
    var nutTron = function(id, mau, nhan, svg){
      return '<div style="display:flex;flex-direction:column;align-items:center;gap:8px"><button id="' + id + '" style="width:68px;height:68px;border-radius:50%;border:none;background:' + mau
        + ';color:#fff;display:flex;align-items:center;justify-content:center;box-shadow:0 4px 14px rgba(0,0,0,.35)' + (id === 'cn-ng' ? ';animation:cnNhay 1.2s infinite' : '') + '">' + svg + '</button>'
        + '<span style="font-size:13px;opacity:.9">' + nhan + '</span></div>';
    };
    var dt = '<svg viewBox="0 0 24 24" width="30" height="30" fill="currentColor"><path d="M22 16.92v3a2 2 0 0 1-2.18 2 19.79 19.79 0 0 1-8.63-3.07 19.5 19.5 0 0 1-6-6 19.79 19.79 0 0 1-3.07-8.67A2 2 0 0 1 4.11 2h3a2 2 0 0 1 2 1.72c.13.96.36 1.9.7 2.81a2 2 0 0 1-.45 2.11L8.09 9.91a16 16 0 0 0 6 6l1.27-1.27a2 2 0 0 1 2.11-.45c.91.34 1.85.57 2.81.7A2 2 0 0 1 22 16.92z"/></svg>';
    d.innerHTML = '<style>@keyframes cnNhay{50%{transform:scale(1.12)}}@keyframes cnSong{50%{box-shadow:0 0 0 22px rgba(255,255,255,.05)}}</style>'
      + '<div><div style="width:110px;height:110px;border-radius:50%;background:#1e88e5;margin:0 auto 16px;display:flex;align-items:center;justify-content:center;font-size:40px;font-weight:700;'
      + 'box-shadow:0 0 0 10px rgba(255,255,255,.08);animation:cnSong 1.4s infinite">' + esc(String(g.ten_goi || '?').trim().split(/\s+/).pop().charAt(0).toUpperCase()) + '</div>'
      + '<div style="font-size:24px;font-weight:700">' + esc(g.ten_goi) + '</div>'
      + '<div style="font-size:15px;opacity:.85;margin-top:6px">Cuộc gọi ' + (g.loai === 'video' ? 'video' : 'thoại') + ' đến...</div></div>'
      + '<div style="display:flex;justify-content:space-around;width:min(360px,100%)">'
      + nutTron('cn-tc', '#e53935', 'Từ chối', dt.replace('<svg ', '<svg style="transform:rotate(135deg)" '))
      + nutTron('cn-ng', '#2dc653', 'Nghe', dt) + '</div>';
    document.body.appendChild(d);
    // báo người gọi: máy mình đang đổ chuông
    try{
      var chBao = sb.channel('c:' + g.kenh, { config: { broadcast: { self: false } } });
      var guiBao = function(){ try{ chBao.send({ type: 'broadcast', event: 'do_chuong', payload: { tu: toiId } }); }catch(e){} };
      chBao.subscribe(function(st){ if(st === 'SUBSCRIBED'){ guiBao(); setTimeout(guiBao, 2000); setTimeout(function(){ try{ sb.removeChannel(chBao); }catch(e){} }, 3500); } });
      g._chBao = chBao;
    }catch(e){}
    document.getElementById('cn-ng').onclick = function(){ var h = '#ht=' + g.ht + '&goi=' + g.id + '&nghe=1'; dongGoi(); moKhung(h); }; // bắt máy luôn, không phải bấm Nghe lần 2
    document.getElementById('cn-tc').onclick = function(){ sb.rpc('ht_tra_loi_goi', { p_token: the(), p_goi: g.id, p_nghe: false }); dongGoi(); };
    var keu = function(){
      try{
        if(!AC) return; if(AC.state === 'suspended') AC.resume();
        var t = AC.currentTime;
        [0, 0.6].forEach(function(x){ // chuông "reng reng" đơn giản (2 hồi rung ngắn)
          var o = AC.createOscillator(), gn = AC.createGain();
          o.frequency.value = 880; gn.gain.setValueAtTime(0, t + x);
          for(var k = 0; k < 16; k++) gn.gain.setValueAtTime(k % 2 ? 0 : 0.2, t + x + k * 0.025); // bật/tắt rất nhanh → tiếng "rrr"
          gn.gain.setValueAtTime(0, t + x + 0.4);
          o.connect(gn); gn.connect(AC.destination); o.start(t + x); o.stop(t + x + 0.42);
        });
      }catch(e){}
      try{ if(navigator.vibrate) navigator.vibrate([700, 400, 700]); }catch(e){}
    };
    keu(); chuong = setInterval(keu, 2500);
    // hỏi lại server mỗi 3 giây: người gọi đã tắt / đã nghe-từ chối trên máy khác → ngừng đổ chuông
    hoiGoi = setInterval(function(){
      if(!dangDo || dangDo.id !== g.id) return;
      sb.rpc('ht_xem_goi', { p_token: the(), p_goi: g.id }).then(function(r){
        if(r && !r.error && r.data && r.data.trang_thai !== 'do_chuong' && dangDo && dangDo.id === g.id) dongGoi();
      }, function(){});
    }, 3000);
    setTimeout(function(){ if(dangDo && dangDo.id === g.id) dongGoi(); }, 60000);
  }
  function dongGoi(){
    if(dangDo){ // tắt luôn thông báo đổ chuông của máy + báo service worker ngừng kêu lặp lại
      var id = dangDo.id;
      if('serviceWorker' in navigator) navigator.serviceWorker.ready.then(function(reg){
        if(reg.active) reg.active.postMessage({ bch_goi_xong: id });
        return reg.getNotifications({ tag: 'goi-' + id });
      }).then(function(ds){ (ds || []).forEach(function(n){ n.close(); }); }).catch(function(){});
    }
    if(hoiGoi){ clearInterval(hoiGoi); hoiGoi = null; }
    if(dangDo && dangDo._chBao){ try{ sb.removeChannel(dangDo._chBao); }catch(e){} }
    dangDo = null;
    if(chuong){ clearInterval(chuong); chuong = null; }
    try{ if(navigator.vibrate) navigator.vibrate(0); }catch(e){}
    var d = document.getElementById('cn-goi'); if(d) d.remove();
  }

  // Bấm thông báo cuộc gọi đến khi đang ở trang chủ → bung khung chat nổi tới đúng cuộc gọi (nút "Nghe" → bắt máy luôn)
  if('serviceWorker' in navigator){
    navigator.serviceWorker.addEventListener('message', function(e){
      var h = e.data && e.data.bch_goi;
      if(h && /goi=\d+/.test(h)){ dongGoi(); moKhung(h); }
    });
    if(navigator.serviceWorker.startMessages) navigator.serviceWorker.startMessages();
  }
  // Lưu thẻ phiên cho service worker (giống trang chat) → thông báo cuộc gọi biết khi nào ngừng đổ chuông, nút Từ chối chạy được
  (function(){
    var t = the(); if(!t || !window.indexedDB) return;
    try{
      var rq = indexedDB.open('bch-chat', 1);
      rq.onupgradeneeded = function(){ rq.result.createObjectStore('kv'); };
      rq.onsuccess = function(){ try{ rq.result.transaction('kv', 'readwrite').objectStore('kv').put(t, 'token'); }catch(e){} };
    }catch(e){}
  })();
  demChuaDoc(); nghe();
  setInterval(function(){ if(!document.hidden) demChuaDoc(); }, 60000);
  document.addEventListener('visibilitychange', function(){ if(!document.hidden) demChuaDoc(); });
})();
