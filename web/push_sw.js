// Runs in the browser even when RoadPulse is closed, and shows the
// notification that the server sends (see supabase/functions).
self.addEventListener('install', () => self.skipWaiting());

self.addEventListener('push', (event) => {
  let data = {};
  try {
    data = event.data.json();
  } catch (_) {
    // Browsers require a notification for every push, so show a general one.
  }
  event.waitUntil(self.registration.showNotification(data.title || 'Traffic nearby', {
    body: data.body || 'Open RoadPulse for details',
    icon: 'icons/Icon-192.png',
  }));
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const home = new URL('./', self.location).href;
  event.waitUntil((async () => {
    const tabs = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    const open = tabs.find((tab) => tab.url.startsWith(home));
    return open ? open.focus() : self.clients.openWindow(home);
  })());
});
