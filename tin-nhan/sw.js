// App "Tin nhắn" riêng đã bỏ (gộp lại vào app chính). Bản này chỉ để tự gỡ service worker cũ trên các máy đã cài.
self.addEventListener('install', function(){ self.skipWaiting(); });
self.addEventListener('activate', function(e){ e.waitUntil(self.registration.unregister()); });
