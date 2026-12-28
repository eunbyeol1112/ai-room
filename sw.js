// 앱처럼 설치하기 위한 최소 파일. 화면은 항상 새로 받는다
self.addEventListener('install', () => self.skipWaiting())
self.addEventListener('activate', e => e.waitUntil(clients.claim()))
self.addEventListener('fetch', () => {})
