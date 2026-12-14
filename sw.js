const CACHE_NAME = 'bch-app-v11';
const urlsToCache = ['./index.html', './manifest.json', './icon.png'];

self.addEventListener('install', function(e){
  self.skipWaiting();
  e.waitUntil(caches.open(CACHE_NAME).then(function(c){return c.addAll(urlsToCache);}));
});

self.addEventListener('activate', function(e){
  e.waitUntil(
    caches.keys().then(function(keys){
      return Promise.all(keys.filter(function(k){return k!==CACHE_NAME;}).map(function(k){return caches.delete(k);}));
    }).then(function(){return self.clients.claim();})
  );
});

self.addEventListener('fetch', function(e){
  if(e.request.method !== 'GET') return; // Không cache POST (vd: gọi Supabase) — tránh lỗi Console vô hại
  // Chỉ cache file của chính app (cùng domain). Dữ liệu Supabase (báo cáo, chat, ảnh) không lưu vào máy.
  if(new URL(e.request.url).origin !== self.location.origin) return;
  // Luôn hỏi lại máy chủ (no-cache) để vừa up GitHub là máy người dùng nhận bản mới, không kẹt bản cũ
  e.respondWith(
    fetch(e.request.url, {cache:'no-cache', credentials:'same-origin'}).then(function(r){
      if(r.ok){
        var copy=r.clone();
        caches.open(CACHE_NAME).then(function(c){c.put(e.request,copy);});
      }
      return r;
    }).catch(function(){
      return caches.match(e.request);
    })
  );
});

// ============ THÔNG BÁO ĐẨY (PUSH) — Tin nhắn nội bộ & cuộc gọi ============
// Dữ liệu từ Edge Function gui-push: {title, body, url, tag, goi, ht}
self.addEventListener('push', function(e){
  var data={};
  try{ data=e.data ? e.data.json() : {}; }catch(err){ data={title:'Tin nhắn', body:'Có tin nhắn mới'}; }
  e.waitUntil(self.clients.matchAll({type:'window', includeUncontrolled:true}).then(function(list){
    // Đang mở đúng hội thoại đó trên màn hình → không cần báo (tin đã hiện ngay trong app)
    if(!data.goi && data.ht){
      for(var i=0;i<list.length;i++){
        var c=list[i], m=c.url.match(/[#&]ht=(\d+)/);
        if(c.visibilityState==='visible' && c.url.indexOf('chat.html')>=0 && m && Number(m[1])===Number(data.ht)) return;
      }
    }
    var tb = {
      body: data.body || '',
      icon: data.icon || './icon.png',     // ảnh đại diện người gửi / người gọi
      badge: './icon.png',
      tag: data.tag || undefined,          // cùng hội thoại → gộp thành 1 thông báo, tin mới thay tin cũ
      renotify: !!data.tag,                // nhưng vẫn rung/kêu lại
      requireInteraction: !!data.goi,      // cuộc gọi: giữ trên màn hình tới khi bấm
      vibrate: data.goi ? [700,400,700,400,700,400,700] : [200,100,200],
      data: { url: data.url || './chat.html', goi: data.goi ? goiId(data.url) : null }
    };
    if(!data.goi) return self.registration.showNotification(data.title || 'Tin nhắn', tb).then(capNhatSoIcon);
    tb.actions = [{action:'nghe', title:'Nghe'}, {action:'tu_choi', title:'Từ chối'}];
    // Cuộc gọi: ĐỔ CHUÔNG NGAY, không chờ hỏi server trước. Trước đây hỏi server trước khi hiện → lúc máy đang
    // ngủ, mạng chậm/treo thì chuông không kêu, tới khi cuộc gọi xong mới thấy thông báo.
    // Push gọi chỉ sống 60 giây (TTL) nên không sợ đổ chuông cuộc gọi quá cũ; sau đó cứ 5 giây hỏi lại server,
    // ai đó đã nghe / từ chối / tắt máy thì tự gỡ thông báo.
    return self.registration.showNotification(data.title || 'Cuộc gọi đến', tb).then(function(){
      return doChuongLap(data.title, tb); // kêu + rung lại mỗi 5 giây tới khi bắt máy / từ chối / hết giờ
    });
  }));
});

/* ----- cuộc gọi khi app đang đóng ----- */
var SB_URL = 'https://jqwjzvucwvlwbcgxhath.supabase.co', SB_KEY = 'sb_publishable_hI0g6zHtG2aWOkmMCm8d5g_t1wspsgv';
function goiId(url){ var m = String(url || '').match(/goi=(\d+)/); return m ? Number(m[1]) : null; }
function layThe(){ // thẻ phiên do trang chat lưu vào IndexedDB
  return new Promise(function(ok){
    try{
      var rq = indexedDB.open('bch-chat', 1);
      rq.onupgradeneeded = function(){ rq.result.createObjectStore('kv'); };
      rq.onsuccess = function(){ try{ var g = rq.result.transaction('kv').objectStore('kv').get('token'); g.onsuccess = function(){ ok(g.result || ''); }; g.onerror = function(){ ok(''); }; }catch(e){ ok(''); } };
      rq.onerror = function(){ ok(''); };
    }catch(e){ ok(''); }
  });
}
function goiRpc(ten, p){
  return layThe().then(function(t){
    if(!t) return null;
    p.p_token = t;
    // tối đa 4 giây: mạng treo thì coi như chưa biết (vẫn đổ chuông tiếp), không làm kẹt thông báo
    var huy = typeof AbortController !== 'undefined' ? new AbortController() : null;
    var hen = setTimeout(function(){ if(huy) huy.abort(); }, 4000);
    return fetch(SB_URL + '/rest/v1/rpc/' + ten, { method:'POST', headers:{ 'Content-Type':'application/json', apikey:SB_KEY }, body:JSON.stringify(p), signal: huy ? huy.signal : undefined })
      .then(function(r){ clearTimeout(hen); return r.ok ? r.json() : null; }).catch(function(){ clearTimeout(hen); return null; });
  });
}
// Trang app báo "cuộc gọi này đã xong" (đã từ chối / đã nghe / đã tắt) → ngừng đổ chuông ngay, không chờ hỏi server
var goiXong = {};
function danhDauGoiXong(id){
  if(!id) return Promise.resolve();
  goiXong[id] = 1;
  return self.registration.getNotifications({ tag:'goi-' + id }).then(function(ds){ ds.forEach(function(n){ n.close(); }); }).catch(function(){});
}
self.addEventListener('message', function(e){
  if(e.data && e.data.bch_goi_xong) e.waitUntil(danhDauGoiXong(Number(e.data.bch_goi_xong)));
});
function doChuongLap(title, tb){
  var id = tb.data.goi, lan = 0;
  return new Promise(function(xong){
    function vong(){
      if(++lan > 8 || goiXong[id]) return xong();
      setTimeout(function(){
        if(goiXong[id]) return xong();
        goiRpc('ht_xem_goi', { p_goi:id }).then(function(g){
          if(g && g.trang_thai !== 'do_chuong'){ // đã nghe / từ chối / nhỡ → bỏ thông báo đổ chuông (mất mạng → chưa biết, cứ đổ tiếp)
            self.registration.getNotifications({ tag:tb.tag }).then(function(ds){ ds.forEach(function(n){ n.close(); }); });
            return xong();
          }
          if(goiXong[id]) return xong(); // vừa từ chối / nghe trong lúc đang hỏi server
          self.registration.showNotification(title, tb).then(vong, vong);
        });
      }, 5000);
    }
    vong();
  });
}

self.addEventListener('notificationclick', function(e){
  e.notification.close();
  var d = e.notification.data || {};
  if(e.action === 'tu_choi' && d.goi){ // từ chối ngay trên thông báo, không cần mở app
    goiXong[d.goi] = 1;
    e.waitUntil(goiRpc('ht_tra_loi_goi', { p_goi:d.goi, p_nghe:false }));
    return;
  }
  if(d.goi){ goiXong[d.goi] = 1; e.waitUntil(moCuocGoi(d, true)); return; }
  var targetUrl = new URL((e.notification.data && e.notification.data.url) || './chat.html', self.registration.scope).href;
  e.waitUntil(
    self.clients.matchAll({type:'window', includeUncontrolled:true}).then(function(list){
      // Thông báo Bản tin: mở trang bản tin trong cửa sổ app đang mở (không đụng khung chat nổi)
      if(targetUrl.indexOf('chat.html')<0){
        for(var k=0;k<list.length;k++){
          if(list[k].frameType !== 'nested' && list[k].url.indexOf('chat.html')<0 && 'navigate' in list[k]){
            return list[k].navigate(targetUrl).then(function(c){ return c && c.focus(); })
              .catch(function(){ return self.clients.openWindow && self.clients.openWindow(targetUrl); });
          }
        }
        if(self.clients.openWindow) return self.clients.openWindow(targetUrl);
        return;
      }
      // Ưu tiên tab chat đang mở: chuyển nó tới đúng hội thoại / cuộc gọi
      for(var i=0;i<list.length;i++){
        if(list[i].url.indexOf('chat.html')>=0 && 'navigate' in list[i]){
          return list[i].navigate(targetUrl).then(function(c){ return c && c.focus(); });
        }
      }
      if(self.clients.openWindow) return self.clients.openWindow(targetUrl);
    })
  );
});

// Bấm thông báo cuộc gọi đến (giống Zalo):
//  - bấm nút "Nghe" → mở app và BẮT MÁY LUÔN (không phải bấm Nghe lần nữa)
//  - bấm vào chính thông báo cũng NGHE LUÔN (iPhone không có nút Nghe; muốn từ chối thì bấm nút Từ chối hoặc vuốt bỏ)
// App đang mở sẵn → dùng luôn cửa sổ đó (trang chủ thì bung khung chat nổi), không mở thêm cửa sổ mới.
function moCuocGoi(d, nghe){
  var url = new URL(d.url || ('./chat.html#goi=' + d.goi), self.registration.scope);
  var hash = url.hash + (nghe ? '&nghe=1' : '');
  return self.clients.matchAll({type:'window', includeUncontrolled:true}).then(function(list){
    var top = list.filter(function(c){ return c.frameType !== 'nested'; }); // bỏ qua khung chat nổi (iframe) bên trong trang chủ
    var chon = null;
    for(var i=0;i<top.length && !chon;i++) if(new URL(top[i].url).pathname.indexOf('chat.html')>=0) chon = top[i];   // trang chat mở riêng
    for(var j=0;j<top.length && !chon;j++) if(/\/(index\.html)?$/.test(new URL(top[j].url).pathname)) chon = top[j]; // trang chủ app (có bong bóng chat)
    if(chon){
      chon.postMessage({bch_goi: hash});
      return chon.focus().catch(function(){});
    }
    url.hash = hash;
    if(self.clients.openWindow) return self.clients.openWindow(url.href);
  });
}

// Số tin chưa đọc trên biểu tượng app (kể cả khi app đang đóng)
function capNhatSoIcon(){
  if(!self.navigator || !self.navigator.setAppBadge) return;
  return goiRpc('ht_tong_chua_doc', {}).then(function(n){
    if(typeof n !== 'number') return;
    return n > 0 ? self.navigator.setAppBadge(n) : self.navigator.clearAppBadge();
  }).catch(function(){});
}

// Trình duyệt tự đổi "địa chỉ nhận thông báo" (hết hạn / làm mới) → tự đăng ký lại với server,
// không thì máy im lặng mất thông báo cho tới khi người dùng mở lại app.
self.addEventListener('pushsubscriptionchange', function(e){
  e.waitUntil(
    goiRpc('ht_cau_hinh', {}).then(function(cfg){
      var khoa = (e.oldSubscription && e.oldSubscription.options && e.oldSubscription.options.applicationServerKey)
        || (cfg && cfg.vapid_public ? khoaB64(cfg.vapid_public) : null);
      if(!khoa) return;
      return (e.newSubscription ? Promise.resolve(e.newSubscription)
        : self.registration.pushManager.subscribe({ userVisibleOnly:true, applicationServerKey:khoa }))
        .then(function(sub){
          var j = sub.toJSON();
          return goiRpc('ht_dang_ky_push', { p_endpoint:j.endpoint, p_p256dh:j.keys.p256dh, p_auth:j.keys.auth, p_thiet_bi:'(tự đăng ký lại) ' + (self.navigator ? self.navigator.userAgent : '').slice(0,150) });
        });
    }).catch(function(){})
  );
});
function khoaB64(s){
  var p = '='.repeat((4 - s.length % 4) % 4), b = atob((s + p).replace(/-/g, '+').replace(/_/g, '/'));
  var u = new Uint8Array(b.length); for(var i=0;i<b.length;i++) u[i] = b.charCodeAt(i); return u;
}
