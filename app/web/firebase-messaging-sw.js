self.addEventListener('push', (event) => {
  let message;
  try {
    message = event.data?.json();
  } catch {
    return;
  }
  if (message?.data?.kind !== 'exercise-draft' || !message.notification?.body) return;
  event.waitUntil(self.registration.showNotification('AI Tutor', {
    body: message.notification.body,
    icon: '/icons/Icon-192.png',
    tag: 'ai-tutor-exercise-draft',
  }));
});

self.addEventListener('notificationclick', (event) => {
  if (event.notification.tag !== 'ai-tutor-exercise-draft') return;
  event.notification.close();
  event.waitUntil((async () => {
    const windows = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    if (windows.length) return windows[0].focus();
    return self.clients.openWindow('/#/library');
  })());
});
