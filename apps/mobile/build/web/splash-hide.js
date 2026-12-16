(function initSplashController() {
  'use strict';

  var stageEl = document.getElementById('boot-stage');
  var dotsEl = document.getElementById('boot-dots');
  var slowEl = document.getElementById('boot-slow');
  var reloadBtn = document.getElementById('boot-reload-btn');
  var done = false;

  var stages = [
    'Đang thắp đèn ô cửa vòm…',
    'Đang nạp lõi đồ họa CanvasKit 60 FPS cùng nguồn…',
    'Đang kết nối phòng nghe & nhịp sóng thời gian thực…',
  ];
  var stageIdx = 0;

  function syncDots(idx) {
    if (!dotsEl) return;
    var dots = dotsEl.getElementsByTagName('span');
    for (var i = 0; i < dots.length; i++) {
      if (i <= idx) {
        dots[i].classList.add('active');
      } else {
        dots[i].classList.remove('active');
      }
    }
  }

  var stageTimer = window.setInterval(function () {
    if (done) {
      window.clearInterval(stageTimer);
      return;
    }
    stageIdx = Math.min(stages.length - 1, stageIdx + 1);
    if (stageEl) stageEl.textContent = stages[stageIdx];
    syncDots(stageIdx);
  }, 2200);

  var slowTimer = window.setTimeout(function () {
    if (!done && slowEl) {
      slowEl.classList.add('visible');
    }
  }, 14000);

  if (reloadBtn) {
    reloadBtn.addEventListener('click', function () {
      try {
        if (window.__dnkWebBridge && typeof window.__dnkWebBridge.recoverFromStaleBundle === 'function') {
          window.__dnkWebBridge.recoverFromStaleBundle(true);
          return;
        }
      } catch (_e) {}
      window.location.reload();
    });
  }

  window.addEventListener(
    'flutter-first-frame',
    function () {
      if (done) return;
      done = true;
      window.clearInterval(stageTimer);
      window.clearTimeout(slowTimer);
      syncDots(stages.length - 1);
      var el = document.getElementById('loading');
      if (el) {
        el.classList.add('hidden');
        window.setTimeout(function () {
          try {
            if (el.parentNode) {
              el.parentNode.removeChild(el);
            } else if (typeof el.remove === 'function') {
              el.remove();
            }
          } catch (_e) {
            // ignore detached node
          }
        }, 650);
      }
    },
    { once: true },
  );
})();
