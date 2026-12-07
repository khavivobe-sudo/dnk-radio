// DNK Radio Web Broadcast Studio — Same-Origin Platform Bridge
//
// Strictly external (zero inline JS, strict CSP compliant) and frozen on
// `window.__dnkWebBridge` so F12 tampering cannot hijack external URLs or
// MediaSession state.
(function initDnkWebPlatformBridge() {
  'use strict';

  var ROOM_ID_RE = /^[a-zA-Z0-9_-]{4,64}$/;
  var TRUSTED_EXTERNAL_PREFIXES = [
    'https://dunukha.store',
    'https://www.dunukha.store',
    'https://github.com/khavivobe-sudo/dnk-radio',
  ];

  var deferredInstallPrompt = null;
  var initialRoomId = null;

  // Capture `?room=<id>` once at boot so deep links from dunukha.store land straight in the live room.
  try {
    var params = new URLSearchParams(window.location.search || '');
    var rawRoom = (params.get('room') || '').trim();
    if (ROOM_ID_RE.test(rawRoom)) {
      initialRoomId = rawRoom;
    }
  } catch (_e) {
    initialRoomId = null;
  }

  // Capture PWA beforeinstallprompt for 1-click install inside Web Studio bar.
  window.addEventListener('beforeinstallprompt', function (ev) {
    try {
      ev.preventDefault();
      deferredInstallPrompt = ev;
      window.dispatchEvent(new CustomEvent('dnk:pwa-ready', { detail: { available: true } }));
    } catch (_e) {
      // ignore
    }
  });

  window.addEventListener('appinstalled', function () {
    deferredInstallPrompt = null;
    try {
      window.dispatchEvent(new CustomEvent('dnk:pwa-ready', { detail: { available: false } }));
    } catch (_e) {
      // ignore
    }
  });

  document.addEventListener('fullscreenchange', function () {
    try {
      window.dispatchEvent(
        new CustomEvent('dnk:fullscreen-change', {
          detail: { fullscreen: Boolean(document.fullscreenElement) },
        }),
      );
    } catch (_e) {
      // ignore
    }
  });

  function dispatchMediaAction(action) {
    try {
      window.dispatchEvent(new CustomEvent('dnk:media-action', { detail: { action: action } }));
    } catch (_e) {
      // ignore
    }
  }

  function isTrustedExternal(raw) {
    if (typeof raw !== 'string') return false;
    var trimmed = raw.trim();
    if (!trimmed || trimmed.indexOf('..') !== -1 || trimmed.indexOf('\\') !== -1) {
      return false;
    }
    try {
      var parsed = new URL(trimmed);
      if (parsed.protocol !== 'https:') return false;
      if (parsed.pathname.indexOf('..') !== -1) return false;
      var normalized = parsed.href;
      for (var i = 0; i < TRUSTED_EXTERNAL_PREFIXES.length; i++) {
        var prefix = TRUSTED_EXTERNAL_PREFIXES[i];
        if (normalized === prefix || normalized.indexOf(prefix + '/') === 0) {
          return true;
        }
      }
    } catch (_e) {
      return false;
    }
    return false;
  }

  var bridge = Object.freeze({
    setDocumentMeta: function (title, themeColorHex) {
      try {
        if (typeof title === 'string' && title.trim().length > 0) {
          document.title = title.trim().slice(0, 120);
        }
        if (typeof themeColorHex === 'string' && /^#[0-9a-fA-F]{6}$/.test(themeColorHex)) {
          var meta = document.querySelector('meta[name="theme-color"]');
          if (meta) meta.setAttribute('content', themeColorHex);
        }
      } catch (_e) {
        // ignore
      }
    },

    setMediaSession: function (title, artist, album, artworkUrl, isPlaying) {
      try {
        if (!('mediaSession' in navigator) || typeof window.MediaMetadata !== 'function') return;
        var safeArt =
          typeof artworkUrl === 'string' && /^https?:\/\//i.test(artworkUrl)
            ? artworkUrl
            : window.location.origin + '/icons/Icon-512.png';
        navigator.mediaSession.metadata = new window.MediaMetadata({
          title: String(title || 'DNK Radio Live').slice(0, 100),
          artist: String(artist || 'DNK Radio').slice(0, 80),
          album: String(album || 'DNK Radio · Ngôi nhà âm nhạc').slice(0, 80),
          artwork: [
            { src: safeArt, sizes: '192x192', type: 'image/png' },
            { src: safeArt, sizes: '512x512', type: 'image/png' },
          ],
        });
        navigator.mediaSession.playbackState = isPlaying ? 'playing' : 'paused';
        navigator.mediaSession.setActionHandler('play', function () {
          dispatchMediaAction('play');
        });
        navigator.mediaSession.setActionHandler('pause', function () {
          dispatchMediaAction('pause');
        });
        navigator.mediaSession.setActionHandler('stop', function () {
          dispatchMediaAction('stop');
        });
      } catch (_e) {
        // ignore unsupported browser mediaSession fields
      }
    },

    clearMediaSession: function () {
      try {
        if (!('mediaSession' in navigator)) return;
        navigator.mediaSession.metadata = null;
        navigator.mediaSession.playbackState = 'none';
        navigator.mediaSession.setActionHandler('play', null);
        navigator.mediaSession.setActionHandler('pause', null);
        navigator.mediaSession.setActionHandler('stop', null);
      } catch (_e) {
        // ignore
      }
    },

    canInstallPwa: function () {
      return Boolean(deferredInstallPrompt);
    },

    promptInstallPwa: function () {
      try {
        if (!deferredInstallPrompt) return Promise.resolve('unavailable');
        var promptRef = deferredInstallPrompt;
        deferredInstallPrompt = null;
        window.dispatchEvent(new CustomEvent('dnk:pwa-ready', { detail: { available: false } }));
        return Promise.resolve(promptRef.prompt())
          .then(function () {
            return promptRef.userChoice;
          })
          .then(function (choice) {
            return choice && choice.outcome === 'accepted' ? 'accepted' : 'dismissed';
          })
          .catch(function () {
            return 'dismissed';
          });
      } catch (_e) {
        return Promise.resolve('unavailable');
      }
    },

    isFullscreen: function () {
      try {
        return Boolean(document.fullscreenElement);
      } catch (_e) {
        return false;
      }
    },

    toggleFullscreen: function () {
      try {
        if (document.fullscreenElement) {
          if (typeof document.exitFullscreen === 'function') {
            Promise.resolve(document.exitFullscreen()).catch(function () {});
          }
          return false;
        }
        var root = document.documentElement;
        if (root && typeof root.requestFullscreen === 'function') {
          Promise.resolve(root.requestFullscreen()).catch(function () {});
          return true;
        }
      } catch (_e) {
        // ignore
      }
      return false;
    },

    copyText: function (text) {
      try {
        var str = String(text || '');
        if (!str) return false;
        if (navigator.clipboard && typeof navigator.clipboard.writeText === 'function') {
          Promise.resolve(navigator.clipboard.writeText(str)).catch(function () {});
          return true;
        }
      } catch (_e) {
        // ignore
      }
      return false;
    },

    consumeInitialRoomId: function () {
      var found = initialRoomId;
      initialRoomId = null;
      if (found) {
        try {
          var url = new URL(window.location.href);
          url.searchParams.delete('room');
          window.history.replaceState({}, '', url.pathname + url.search + url.hash);
        } catch (_e) {
          // ignore
        }
      }
      return found || '';
    },

    openTrustedExternal: function (url) {
      if (!isTrustedExternal(url)) return false;
      try {
        window.open(url, '_blank', 'noopener,noreferrer');
        return true;
      } catch (_e) {
        return false;
      }
    },

    getOrigin: function () {
      try {
        return window.location.origin || '';
      } catch (_e) {
        return '';
      }
    },

    isStandalone: function () {
      try {
        if (typeof window.matchMedia === 'function') {
          if (
            window.matchMedia('(display-mode: standalone)').matches ||
            window.matchMedia('(display-mode: window-controls-overlay)').matches
          ) {
            return true;
          }
        }
        return Boolean(navigator && navigator.standalone === true);
      } catch (_e) {
        return false;
      }
    },
  });

  try {
    Object.defineProperty(window, '__dnkWebBridge', {
      value: bridge,
      writable: false,
      configurable: false,
      enumerable: false,
    });
  } catch (_e) {
    window.__dnkWebBridge = bridge;
  }
})();
