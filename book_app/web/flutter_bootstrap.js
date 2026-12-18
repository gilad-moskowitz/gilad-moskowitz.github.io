{{flutter_js}}
{{flutter_build_config}}

// Mount the book inside the host page's [data-book-host] element instead of
// taking over the whole page. Paths are relative to the host page, so the
// same build works wherever the page serves it from (data-book-base).
(function () {
  const host = document.querySelector('[data-book-host]');
  if (!host) return;
  const base = host.dataset.bookBase || 'book/';

  // Draw at no more than 2 device pixels per CSS pixel. Phones with 3x
  // screens would otherwise draw over twice as many pixels for every frame
  // of a turn, for a difference in sharpness that is hard to see. Flutter
  // reads the ratio from window.devicePixelRatio; nothing else on the page
  // does.
  const own = Object.getOwnPropertyDescriptor(window, 'devicePixelRatio') ||
    Object.getOwnPropertyDescriptor(Window.prototype, 'devicePixelRatio');
  if (own && own.get && own.configurable !== false) {
    Object.defineProperty(window, 'devicePixelRatio', {
      configurable: true,
      get: () => Math.min(2, own.get.call(window)),
    });
  }

  _flutter.loader.load({
    config: {
      hostElement: host,
      entrypointBaseUrl: base,
      assetBase: base,
      canvasKitBaseUrl: base + 'canvaskit/',
    },
  });
})();
