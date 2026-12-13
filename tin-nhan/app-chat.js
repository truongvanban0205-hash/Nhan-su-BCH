/* Chỉ chạy trong app "Tin nhắn" riêng.
   Khi app Tin nhắn đã nhận được thông báo, gỡ đăng ký thông báo cũ của app chính trên CÙNG máy/trình duyệt
   → mỗi tin nhắn / cuộc gọi chỉ báo 1 lần, và báo qua biểu tượng Tin nhắn (không bị báo 2 lần).
   Đánh dấu 'bch_tb_app_chat' để chat trong app chính không tự đăng ký lại. */
(function(){
  if(!window.BCH_APP_CHAT || !('serviceWorker' in navigator) || !('PushManager' in window) || !('Notification' in window)) return;
  var SB_URL = 'https://jqwjzvucwvlwbcgxhath.supabase.co', SB_KEY = 'sb_publishable_hI0g6zHtG2aWOkmMCm8d5g_t1wspsgv';
  var PHAM_VI = window.BCH_APP_CHAT, GOC = new URL('../', PHAM_VI).href, lan = 0;
  function the(){ try{ return (JSON.parse(localStorage.getItem('bch_nv_login_v2') || '{}') || {}).token || ''; }catch(e){ return ''; } }
  function thuLai(){ if(++lan < 12) setTimeout(thu, 5000); }
  function thu(){
    if(Notification.permission !== 'granted') return thuLai();
    navigator.serviceWorker.getRegistration(PHAM_VI).then(function(reg){
      if(!reg || reg.scope !== PHAM_VI) return thuLai();
      return reg.pushManager.getSubscription().then(function(moi){
        if(!moi) return thuLai(); // trang chat chưa đăng ký xong → chờ thêm
        var t = the(); if(!t) return thuLai();
        // Chắc chắn server đã ghi máy này (app Tin nhắn) rồi mới gỡ đăng ký của app chính → không bao giờ mất thông báo
        var j = moi.toJSON();
        return fetch(SB_URL + '/rest/v1/rpc/ht_dang_ky_push', { method:'POST', headers:{ 'Content-Type':'application/json', apikey:SB_KEY },
          body: JSON.stringify({ p_token:t, p_endpoint:j.endpoint, p_p256dh:j.keys.p256dh, p_auth:j.keys.auth, p_thiet_bi:('(app Tin nhắn) ' + navigator.userAgent).slice(0,180) }) })
        .then(function(r){ if(!r.ok) throw new Error('dang_ky'); })
        .then(function(){
        try{ localStorage.setItem('bch_tb_app_chat', '1'); }catch(e){}
        return navigator.serviceWorker.getRegistration(GOC).then(function(goc){
          if(!goc || goc.scope !== GOC) return;
          return goc.pushManager.getSubscription().then(function(cu){
            if(!cu || cu.endpoint === moi.endpoint) return;
            var xoa = t ? fetch(SB_URL + '/rest/v1/rpc/ht_huy_push', { method:'POST', headers:{ 'Content-Type':'application/json', apikey:SB_KEY },
              body: JSON.stringify({ p_token:t, p_endpoint:cu.endpoint }) }) : Promise.resolve();
            return xoa.catch(function(){}).then(function(){ return cu.unsubscribe(); });
          });
        });
        });
      });
    }).catch(thuLai);
  }
  setTimeout(thu, 3000);
})();
