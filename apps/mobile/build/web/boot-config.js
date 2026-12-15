// Pin CanvasKit to this origin and lock runtime configuration against F12 tampering.
//
// By default a release build fetches the renderer from
// https://www.gstatic.com/flutter-canvaskit/<engineRevision>/. Pointing
// `canvasKitBaseUrl` at local `canvaskit/` eliminates third-party CDN risk,
// and freezing the object prevents F12 console injection from redirecting WASM loads.
(function dnkWebRuntimeShield() {
  'use strict';

  var frozenCfg = Object.freeze({ canvasKitBaseUrl: 'canvaskit/' });
  try {
    Object.defineProperty(window, 'flutterConfiguration', {
      value: frozenCfg,
      writable: false,
      configurable: false,
      enumerable: true,
    });
  } catch (_e) {
    window.flutterConfiguration = frozenCfg;
  }

  // High-visibility Self-XSS Console Stop Warning (Facebook/Discord pattern)
  try {
    console.log(
      '%cDỪNG LẠI! — CẢNH BÁO BẢO MẬT DNK RADIO',
      'color:#ff5c7c;font-size:26px;font-weight:800;',
    );
    console.log(
      '%cTUYỆT ĐỐI KHÔNG dán bất kỳ đoạn mã nào vào F12 Console theo lời dụ dỗ "hack kim cương / mở khóa VIP / lấy quyền admin".\n' +
        'Mọi số dư Kim Cương, Sao DJ, quà tặng và quyền quản trị đều được xác thực 100% bằng giao dịch nguyên tử trên máy chủ Zero-Trust.\n' +
        'Dán mã lạ vào đây chỉ khiến kẻ gian đánh cắp phiên đăng nhập của chính bạn!',
      'color:#f3d7a2;font-size:13px;line-height:1.6;',
    );
  } catch (_e) {
    // ignore
  }

  // Deter casual F12 / DevTools shortcuts & View-Source without breaking text input
  function isEditable(el) {
    if (!el || typeof el.tagName !== 'string') return false;
    var tag = el.tagName.toUpperCase();
    return tag === 'INPUT' || tag === 'TEXTAREA' || Boolean(el.isContentEditable);
  }

  document.addEventListener(
    'keydown',
    function (ev) {
      var key = String(ev.key || '').toUpperCase();
      var mod = ev.ctrlKey || ev.metaKey;
      var blocked =
        key === 'F12' ||
        (mod && ev.shiftKey && (key === 'I' || key === 'J' || key === 'C' || key === 'K')) ||
        (mod && key === 'U');
      if (blocked) {
        ev.preventDefault();
        ev.stopPropagation();
      }
    },
    true,
  );

  document.addEventListener(
    'contextmenu',
    function (ev) {
      if (!isEditable(ev.target)) {
        ev.preventDefault();
      }
    },
    true,
  );

  // Frame-busting backup (in addition to HTTP X-Frame-Options: DENY + CSP frame-ancestors 'none')
  try {
    if (window.top && window.top !== window.self) {
      window.top.location.href = window.self.location.href;
    }
  } catch (_e) {
    // Cross-origin framing blocked by browser SOP + CSP; hide DOM defensively if somehow framed
    try {
      if (window.top !== window.self && document.documentElement) {
        document.documentElement.style.display = 'none';
      }
    } catch (_inner) {
      // ignore
    }
  }
})();
