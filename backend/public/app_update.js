(() => {
  const current = '7542c56be60c2d8eee35b03463f3c824455b7da6ef20b0865cf95e4b219a7331';
  // Replaced only by tool/build_web.sh; IDE builds use reload-on-save.
  if (current.startsWith('__APP_')) return;
  let checking = false;
  let reloading = false;
  async function check() {
    if (checking || reloading || document.hidden) return;
    checking = true;
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), 10000);
    try {
      const response = await fetch(new URL('app_version.json?t=' + Date.now(), document.baseURI), {
        cache: 'no-store', signal: controller.signal,
      });
      if (!response.ok) return;
      const {build} = await response.json();
      if (typeof build !== 'string' || !/^[a-f0-9]{64}$/.test(build) || build === current) return;
      // Stop old Flutter offline caches from serving the previous application.
      // Cache APIs can be unavailable in restricted browsing modes. A cleanup
      // failure must not prevent the application from updating.
      try {
        const registrations = await navigator.serviceWorker?.getRegistrations() || [];
        for (const registration of registrations) {
          if (registration.scope === new URL('.', document.baseURI).href) await registration.unregister();
        }
      } catch (_) {}
      try {
        if ('caches' in window) for (const name of await caches.keys()) {
          if (['flutter-app-cache', 'flutter-temp-cache', 'flutter-app-manifest'].includes(name)) await caches.delete(name);
        }
      } catch (_) {}
      reloading = true;
      location.reload();
    } catch (_) {
      // Keep the current application usable while offline or during deployment.
    } finally {
      clearTimeout(timeout);
      checking = false;
    }
  }
  setInterval(check, 20000);
  window.addEventListener('focus', check);
  window.addEventListener('online', check);
  document.addEventListener('visibilitychange', check);
  check();
})();
