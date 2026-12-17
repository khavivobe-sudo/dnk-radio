// DNK Radio Web Broadcast Studio — Same-Origin Platform Bridge
//
// Strictly external (zero inline JS, strict CSP compliant) and frozen on
// `window.__dnkWebBridge` so F12 tampering cannot hijack external URLs or
// MediaSession state.
(function initDnkWebPlatformBridge() {
  'use strict';

  var ROOM_ID_RE = /^[a-zA-Z0-9_-]{4,64}$/;
  var CONTROL_AND_BIDI_RE = /[\u0000-\u001F\u007F\u200E\u200F\u202A-\u202E\u2066-\u2069]/g;
  var RAW_CONTROL_RE = /[\u0000-\u001F\u007F]/;
  var MAX_COPY_LENGTH = 4096;
  var MAX_ARTWORK_URL_LENGTH = 1024;
  var TRUSTED_EXTERNAL_PREFIXES = Object.freeze([
    'https://dunukha.store',
    'https://www.dunukha.store',
    'https://app.dunukha.store',
    'https://github.com/khavivobe-sudo/dnk-radio',
  ]);
  var ALLOWED_MEDIA_ACTIONS = Object.freeze({ play: true, pause: true, stop: true });
  var TURNSTILE_SITEKEY_RE = /^[0-9a-zA-Z_-]{8,128}$/;
  var TURNSTILE_ACTION_RE = /^[a-z0-9_-]{2,32}$/;
  var TURNSTILE_SCRIPT_SRC = 'https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit';

  var deferredInstallPrompt = null;
  var initialRoomId = null;
  var turnstileScriptPromise = null;
  var turnstileWidgetId = null;
  var turnstileToken = '';
  var turnstileHostEl = null;
  var turnstileRenderSeq = 0;

  function sanitizeDisplayText(raw, fallback, maxLen) {
    var clean = String(raw === null || raw === undefined ? '' : raw)
      .replace(CONTROL_AND_BIDI_RE, '')
      .trim();
    if (!clean) clean = fallback;
    return clean.slice(0, maxLen);
  }

  function hasEncodedTraversal(pathname) {
    var current = String(pathname || '');
    for (var pass = 0; pass < 3; pass++) {
      if (
        current.indexOf('..') !== -1 ||
        current.indexOf('\\') !== -1 ||
        current.indexOf('\0') !== -1 ||
        RAW_CONTROL_RE.test(current)
      ) {
        return true;
      }
      var lower = current.toLowerCase();
      if (lower.indexOf('%2e') !== -1 || lower.indexOf('%5c') !== -1 || lower.indexOf('%00') !== -1) {
        return true;
      }
      var decoded;
      try {
        decoded = decodeURIComponent(current);
      } catch (_e) {
        return true;
      }
      if (decoded === current) break;
      current = decoded;
    }
    return (
      current.indexOf('..') !== -1 ||
      current.indexOf('\\') !== -1 ||
      current.indexOf('\0') !== -1 ||
      RAW_CONTROL_RE.test(current)
    );
  }

  function isPrivateOrLocalHost(hostname) {
    var host = String(hostname || '').toLowerCase();
    if (!host) return true;
    if (host.charAt(0) === '[' && host.charAt(host.length - 1) === ']') {
      host = host.slice(1, -1);
    }
    if (
      host === 'localhost' ||
      host === '0.0.0.0' ||
      host === '::1' ||
      host === '::' ||
      host.slice(-6) === '.local' ||
      host.slice(-9) === '.internal' ||
      host.slice(-10) === '.localhost'
    ) {
      return true;
    }
    // IPv6 ULA / link-local / IPv4-mapped loopback or private ranges
    if (host.indexOf(':') !== -1) {
      if (
        host.indexOf('fe80:') === 0 ||
        host.indexOf('fc') === 0 ||
        host.indexOf('fd') === 0 ||
        host.indexOf('::ffff:') === 0
      ) {
        return true;
      }
    }
    // Numeric IPv4 dotted quad or integer/hex shorthand
    if (/^\d+$/.test(host) || /^0x[0-9a-f]+$/i.test(host)) {
      return true;
    }
    var ipv4 = /^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$/.exec(host);
    if (ipv4) {
      var a = Number(ipv4[1]);
      var b = Number(ipv4[2]);
      if (a === 0 || a === 10 || a === 127) return true;
      if (a === 169 && b === 254) return true;
      if (a === 192 && b === 168) return true;
      if (a === 172 && b >= 16 && b <= 31) return true;
      if (a === 100 && b >= 64 && b <= 127) return true;
    }
    return false;
  }

  function sanitizeArtworkUrl(raw) {
    var fallback = (window.location && window.location.origin ? window.location.origin : '') + '/icons/Icon-512.png';
    if (typeof raw !== 'string') return fallback;
    var trimmed = raw.trim();
    if (
      !trimmed ||
      trimmed.length > MAX_ARTWORK_URL_LENGTH ||
      RAW_CONTROL_RE.test(trimmed) ||
      trimmed.indexOf('\\') !== -1
    ) {
      return fallback;
    }
    try {
      var baseOrigin = window.location && window.location.origin ? window.location.origin : '';
      var parsed = new URL(trimmed, baseOrigin || undefined);
      if (parsed.username || parsed.password) return fallback;
      if (hasEncodedTraversal(parsed.pathname)) return fallback;
      // Same-origin artwork is trusted regardless of local dev HTTP vs prod HTTPS
      if (baseOrigin && parsed.origin === baseOrigin && (parsed.protocol === 'https:' || parsed.protocol === 'http:')) {
        return parsed.href;
      }
      // Cross-origin artwork MUST be HTTPS on a public, non-private host
      if (parsed.protocol !== 'https:') return fallback;
      if (isPrivateOrLocalHost(parsed.hostname)) return fallback;
      return parsed.href;
    } catch (_e) {
      return fallback;
    }
  }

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
    if (!ALLOWED_MEDIA_ACTIONS[action]) return;
    try {
      window.dispatchEvent(new CustomEvent('dnk:media-action', { detail: { action: action } }));
    } catch (_e) {
      // ignore
    }
  }

  function normalizeTrustedExternal(raw) {
    if (typeof raw !== 'string') return null;
    var trimmed = raw.trim();
    if (
      !trimmed ||
      trimmed.length > 1024 ||
      RAW_CONTROL_RE.test(trimmed) ||
      trimmed.indexOf('..') !== -1 ||
      trimmed.indexOf('\\') !== -1
    ) {
      return null;
    }
    try {
      var parsed = new URL(trimmed);
      if (parsed.protocol !== 'https:') return null;
      if (parsed.username || parsed.password) return null;
      if (hasEncodedTraversal(parsed.pathname)) return null;
      var normalized = parsed.href;
      for (var i = 0; i < TRUSTED_EXTERNAL_PREFIXES.length; i++) {
        var prefix = TRUSTED_EXTERNAL_PREFIXES[i];
        if (normalized === prefix || normalized.indexOf(prefix + '/') === 0) {
          return normalized;
        }
      }
    } catch (_e) {
      return null;
    }
    return null;
  }

  function dispatchTurnstileEvent(token, status) {
    try {
      window.dispatchEvent(
        new CustomEvent('dnk:turnstile-state', {
          detail: { token: String(token || ''), status: String(status || 'idle') },
        }),
      );
    } catch (_e) {
      // ignore
    }
  }

  function loadTurnstileScriptOnce() {
    if (window.turnstile && typeof window.turnstile.render === 'function') {
      return Promise.resolve(true);
    }
    if (turnstileScriptPromise) return turnstileScriptPromise;
    turnstileScriptPromise = new Promise(function (resolve) {
      var settled = false;
      var timerId = null;
      function finish(ok, scriptNode) {
        if (settled) return;
        settled = true;
        if (timerId !== null) {
          clearTimeout(timerId);
          timerId = null;
        }
        if (!ok) {
          turnstileScriptPromise = null;
          if (scriptNode && scriptNode.parentNode) {
            try {
              scriptNode.parentNode.removeChild(scriptNode);
            } catch (_remErr) {
              // ignore
            }
          }
        }
        resolve(ok);
      }
      try {
        if (!document || typeof document.createElement !== 'function' || !document.head) {
          finish(false, null);
          return;
        }
        var existing = document.querySelector('script[data-dnk-turnstile="1"]');
        if (existing) {
          // Remove stale/failed script tags so retries never hang waiting for an already-settled load event.
          if (existing.parentNode) {
            try {
              existing.parentNode.removeChild(existing);
            } catch (_rmExistingErr) {
              // ignore
            }
          }
        }
        var s = document.createElement('script');
        s.src = TURNSTILE_SCRIPT_SRC;
        s.async = true;
        s.defer = true;
        s.setAttribute('data-dnk-turnstile', '1');
        s.onload = function () {
          finish(Boolean(window.turnstile && typeof window.turnstile.render === 'function'), s);
        };
        s.onerror = function () {
          finish(false, s);
        };
        if (typeof setTimeout === 'function') {
          timerId = setTimeout(function () {
            finish(Boolean(window.turnstile && typeof window.turnstile.render === 'function'), s);
          }, 12000);
        }
        document.head.appendChild(s);
      } catch (_e) {
        finish(false, null);
      }
    });
    return turnstileScriptPromise;
  }

  function destroyTurnstileHost() {
    turnstileRenderSeq += 1;
    turnstileToken = '';
    try {
      if (turnstileWidgetId !== null && window.turnstile && typeof window.turnstile.remove === 'function') {
        window.turnstile.remove(turnstileWidgetId);
      }
    } catch (_e) {
      // ignore
    }
    turnstileWidgetId = null;
    try {
      if (turnstileHostEl && turnstileHostEl.parentNode) {
        turnstileHostEl.parentNode.removeChild(turnstileHostEl);
      }
    } catch (_e) {
      // ignore
    }
    turnstileHostEl = null;
    dispatchTurnstileEvent('', 'destroyed');
  }

  function ensureTurnstileHost() {
    if (turnstileHostEl && turnstileHostEl.parentNode) return turnstileHostEl;
    if (!document || typeof document.createElement !== 'function' || !document.body) return null;
    var wrap = document.createElement('div');
    wrap.id = 'dnk-turnstile-host';
    wrap.style.position = 'fixed';
    wrap.style.left = '50%';
    wrap.style.bottom = '16px';
    wrap.style.transform = 'translateX(-50%)';
    wrap.style.zIndex = '9500';
    wrap.style.padding = '8px 10px';
    wrap.style.borderRadius = '14px';
    wrap.style.background = 'rgba(13, 11, 20, 0.94)';
    wrap.style.border = '1px solid rgba(212, 162, 76, 0.42)';
    wrap.style.boxShadow = '0 10px 30px rgba(0, 0, 0, 0.55)';
    document.body.appendChild(wrap);
    turnstileHostEl = wrap;
    return wrap;
  }

  var bridge = Object.freeze({
    setDocumentMeta: function (title, themeColorHex) {
      try {
        if (typeof title === 'string') {
          var cleanTitle = sanitizeDisplayText(title, '', 120);
          if (cleanTitle.length > 0) {
            document.title = cleanTitle;
          }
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
        var safeArt = sanitizeArtworkUrl(artworkUrl);
        navigator.mediaSession.metadata = new window.MediaMetadata({
          title: sanitizeDisplayText(title, 'DNK Radio Live', 100),
          artist: sanitizeDisplayText(artist, 'DNK Radio', 80),
          album: sanitizeDisplayText(album, 'DNK Radio · Ngôi nhà âm nhạc', 80),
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
        var str = String(text === null || text === undefined ? '' : text).slice(0, MAX_COPY_LENGTH);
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
      var safeUrl = normalizeTrustedExternal(url);
      if (!safeUrl) return false;
      try {
        var opened = window.open(safeUrl, '_blank', 'noopener,noreferrer');
        if (opened) {
          try {
            opened.opener = null;
          } catch (_openerErr) {
            // ignore cross-origin window handle restriction
          }
        }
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

    recoverFromStaleBundle: function (force) {
      var isForce = Boolean(force);
      try {
        var now = Date.now();
        var rawState = '';
        try {
          rawState = window.sessionStorage ? window.sessionStorage.getItem('dnk_chunk_heal') || '' : '';
        } catch (_ssErr) {
          rawState = '';
        }
        var prevTs = 0;
        var prevCount = 0;
        if (rawState) {
          try {
            var parsed = JSON.parse(rawState);
            prevTs = Number(parsed && parsed.ts) || 0;
            prevCount = Number(parsed && parsed.count) || 0;
          } catch (_parseErr) {
            prevTs = 0;
            prevCount = 0;
          }
        }
        var withinWindow = prevTs > 0 && now - prevTs < 60000;
        var nextCount = withinWindow ? prevCount + 1 : 1;
        if (!isForce && withinWindow && prevCount >= 2) {
          return Promise.resolve(false);
        }
        try {
          if (window.sessionStorage) {
            window.sessionStorage.setItem(
              'dnk_chunk_heal',
              JSON.stringify({ ts: now, count: nextCount }),
            );
          }
        } catch (_ssWriteErr) {
          // ignore private mode storage failure
        }
        return purgeStaleServiceWorkersAndCaches(true).then(function () {
          try {
            var nextUrl = new URL(window.location.href);
            nextUrl.searchParams.set('_dnk_r', String(now));
            window.location.replace(nextUrl.toString());
          } catch (_locErr) {
            window.location.reload();
          }
          return true;
        });
      } catch (_e) {
        try {
          window.location.reload();
        } catch (_reloadErr) {}
        return Promise.resolve(true);
      }
    },

    unlockLiveKitAudio: function () {
      try {
        var nodes = document.querySelectorAll('#livekit_audio_container audio, audio[id^="livekit_audio_"]');
        var seen = [];
        var tasks = [];
        var blocked = false;
        for (var i = 0; i < nodes.length; i++) {
          var el = nodes[i];
          if (!el || seen.indexOf(el) !== -1) continue;
          seen.push(el);
          try {
            el.playsInline = true;
            el.autoplay = true;
          } catch (_attrErr) {}
          if (typeof el.play === 'function') {
            try {
              var p = el.play();
              if (p && typeof p.then === 'function') {
                tasks.push(
                  p.catch(function (err) {
                    var name = err && err.name ? String(err.name) : '';
                    var msg = err && err.message ? String(err.message) : '';
                    if (name === 'NotAllowedError' || msg.indexOf('NotAllowedError') !== -1) {
                      blocked = true;
                    }
                  }),
                );
              }
            } catch (syncErr) {
              var sName = syncErr && syncErr.name ? String(syncErr.name) : '';
              var sMsg = syncErr && syncErr.message ? String(syncErr.message) : '';
              if (sName === 'NotAllowedError' || sMsg.indexOf('NotAllowedError') !== -1) {
                blocked = true;
              }
            }
          }
        }
        return Promise.all(tasks).then(function () {
          return !blocked;
        });
      } catch (_e) {
        return Promise.resolve(false);
      }
    },

    setLiveKitAudioOutput: function (cid, volume, muted) {
      try {
        var idStr = String(cid || '').trim();
        if (!idStr) return false;
        var el = document.getElementById('livekit_audio_' + idStr);
        if (!el || typeof el.volume !== 'number') return false;
        var v = Number(volume);
        if (!Number.isFinite(v)) v = 1;
        el.volume = Math.max(0, Math.min(1, v));
        el.muted = Boolean(muted);
        return true;
      } catch (_e) {
        return false;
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

    renderTurnstile: function (siteKey, action) {
      var cleanKey = typeof siteKey === 'string' ? siteKey.trim() : '';
      var cleanAction = typeof action === 'string' ? action.trim().toLowerCase() : 'login';
      if (!TURNSTILE_SITEKEY_RE.test(cleanKey)) return Promise.resolve(false);
      if (!TURNSTILE_ACTION_RE.test(cleanAction)) cleanAction = 'login';
      var seq = ++turnstileRenderSeq;
      return loadTurnstileScriptOnce().then(function (ok) {
        // Abort if destroyTurnstile() or a newer renderTurnstile() superseded this call while loading.
        if (seq !== turnstileRenderSeq) {
          return false;
        }
        if (!ok || !window.turnstile || typeof window.turnstile.render !== 'function') {
          dispatchTurnstileEvent('', 'error');
          return false;
        }
        try {
          destroyTurnstileHost();
          turnstileRenderSeq = seq;
          var host = ensureTurnstileHost();
          if (!host) return false;
          turnstileWidgetId = window.turnstile.render(host, {
            sitekey: cleanKey,
            action: cleanAction,
            theme: 'dark',
            callback: function (tok) {
              if (seq !== turnstileRenderSeq) return;
              turnstileToken = typeof tok === 'string' ? tok : '';
              dispatchTurnstileEvent(turnstileToken, turnstileToken ? 'verified' : 'idle');
            },
            'expired-callback': function () {
              if (seq !== turnstileRenderSeq) return;
              turnstileToken = '';
              dispatchTurnstileEvent('', 'expired');
            },
            'error-callback': function () {
              if (seq !== turnstileRenderSeq) return;
              turnstileToken = '';
              dispatchTurnstileEvent('', 'error');
            },
          });
          return true;
        } catch (_e) {
          dispatchTurnstileEvent('', 'error');
          return false;
        }
      });
    },

    getTurnstileToken: function () {
      return turnstileToken || '';
    },

    resetTurnstile: function () {
      turnstileToken = '';
      try {
        if (turnstileWidgetId !== null && window.turnstile && typeof window.turnstile.reset === 'function') {
          window.turnstile.reset(turnstileWidgetId);
        }
      } catch (_e) {
        // ignore
      }
      dispatchTurnstileEvent('', 'reset');
    },

    destroyTurnstile: function () {
      destroyTurnstileHost();
    },

    // Client-side Canvas image normalization for Flutter Web uploads:
    // `image_picker_for_web` ignores maxWidth/imageQuality, so huge 10-15 MB
    // phone photos, HEIC (Safari), AVIF, BMP, or raw PNGs fail upload limits or
    // MIME checks. This decodes via createImageBitmap (fallback FileReader+Image),
    // downscales cleanly to <= maxDimension, and exports a crisp JPEG < 1.5 MB.
    normalizeImageBytes: function (rawBytes, mimeType, maxDimension, quality, forceJpeg) {
      try {
        if (!rawBytes || typeof rawBytes.byteLength !== 'number' || rawBytes.byteLength === 0) {
          return Promise.resolve(null);
        }
        var wantJpeg = !!forceJpeg;
        var inMime = typeof mimeType === 'string' && mimeType.trim() ? mimeType.trim().toLowerCase() : 'image/jpeg';
        var maxDim = typeof maxDimension === 'number' && maxDimension >= 128 && maxDimension <= 4096
          ? Math.floor(maxDimension)
          : 1600;
        var q = typeof quality === 'number' && quality >= 0.3 && quality <= 0.96 ? quality : 0.86;
        // Preserve small animated GIFs untouched unless JPEG transcoding was requested.
        if (!wantJpeg && inMime === 'image/gif' && rawBytes.byteLength <= 4 * 1024 * 1024) {
          return Promise.resolve({ bytes: new Uint8Array(rawBytes), mimeType: 'image/gif' });
        }
        if (typeof Blob !== 'function' || !document || typeof document.createElement !== 'function') {
          return Promise.resolve(null);
        }
        var blob = new Blob([rawBytes], { type: inMime });

        function decodeViaImageElement() {
          return decodeViaFileReader();
        }

        function decodeViaFileReader() {
          return new Promise(function (resolve, reject) {
            if (typeof FileReader !== 'function' || typeof Image !== 'function') {
              reject(new Error('no_decoder'));
              return;
            }
            var reader = new FileReader();
            reader.onerror = function () { reject(new Error('read_failed')); };
            reader.onload = function () {
              var img = new Image();
              img.onerror = function () { reject(new Error('decode_failed')); };
              img.onload = function () {
                resolve({
                  source: img,
                  width: img.naturalWidth || img.width,
                  height: img.naturalHeight || img.height,
                  release: function () {},
                });
              };
              img.src = String(reader.result || '');
            };
            reader.readAsDataURL(blob);
          });
        }

        function decodeSource() {
          if (typeof window.createImageBitmap === 'function') {
            return window.createImageBitmap(blob).then(
              function (bmp) {
                return {
                  source: bmp,
                  width: bmp.width,
                  height: bmp.height,
                  release: function () {
                    try {
                      if (typeof bmp.close === 'function') bmp.close();
                    } catch (_e) {}
                  },
                };
              },
              function () {
                // Fallback to <img> decoder when createImageBitmap rejects exotic EXIF/HEIC/ICC blobs.
                return decodeViaImageElement();
              },
            );
          }
          return decodeViaImageElement();
        }

        function encodeCanvas(decoded, targetMax, targetQ, outMime) {
          var targetMime = outMime === 'image/png' ? 'image/png' : 'image/jpeg';
          var w = decoded.width || 1;
          var h = decoded.height || 1;
          var scale = Math.min(1, targetMax / Math.max(w, h));
          var outW = Math.max(1, Math.round(w * scale));
          var outH = Math.max(1, Math.round(h * scale));
          var canvas = document.createElement('canvas');
          canvas.width = outW;
          canvas.height = outH;
          var ctx = canvas.getContext('2d');
          if (!ctx) return Promise.resolve(null);
          if (targetMime === 'image/jpeg') {
            ctx.fillStyle = '#0D0B14';
            ctx.fillRect(0, 0, outW, outH);
          }
          ctx.drawImage(decoded.source, 0, 0, outW, outH);
          return new Promise(function (resolve) {
            if (typeof canvas.toBlob === 'function') {
              canvas.toBlob(
                function (outBlob) {
                  if (!outBlob) {
                    resolve(null);
                    return;
                  }
                  outBlob.arrayBuffer().then(
                    function (ab) { resolve({ bytes: new Uint8Array(ab), mimeType: targetMime }); },
                    function () { resolve(null); },
                  );
                },
                targetMime,
                targetMime === 'image/jpeg' ? targetQ : undefined,
              );
              return;
            }
            try {
              var dataUrl = targetMime === 'image/jpeg'
                ? canvas.toDataURL('image/jpeg', targetQ)
                : canvas.toDataURL('image/png');
              var b64 = dataUrl.split(',')[1] || '';
              var bin = window.atob(b64);
              var arr = new Uint8Array(bin.length);
              for (var i = 0; i < bin.length; i++) arr[i] = bin.charCodeAt(i);
              resolve({ bytes: arr, mimeType: targetMime });
            } catch (_e) {
              resolve(null);
            }
          });
        }

        return decodeSource()
          .then(function (decoded) {
            // Preserve transparency for reasonably sized PNG avatars/stickers/screenshots;
            // fall back to JPEG when forceJpeg is set or PNG re-encoding exceeds 3 MB.
            var preferPng = !wantJpeg && inMime === 'image/png' && rawBytes.byteLength <= 3 * 1024 * 1024;
            return encodeCanvas(decoded, maxDim, q, preferPng ? 'image/png' : 'image/jpeg')
              .then(function (encoded) {
                if (encoded && encoded.mimeType === 'image/png' && encoded.bytes.byteLength > 3 * 1024 * 1024) {
                  return encodeCanvas(decoded, maxDim, q, 'image/jpeg');
                }
                return encoded;
              })
              .then(function (encoded) {
                if (encoded && encoded.bytes.byteLength > 4.5 * 1024 * 1024) {
                  return encodeCanvas(decoded, Math.min(maxDim, 1280), 0.72, 'image/jpeg');
                }
                return encoded;
              })
              .then(function (encoded) {
                if (encoded && encoded.bytes.byteLength > 4.5 * 1024 * 1024) {
                  return encodeCanvas(decoded, Math.min(maxDim, 1024), 0.65, 'image/jpeg');
                }
                return encoded;
              })
              .finally(function () {
                decoded.release();
              });
          })
          .catch(function () {
            return null;
          });
      } catch (_e) {
        return Promise.resolve(null);
      }
    },

    pickImageBytes: function (accept, maxDimension, quality) {
      return pickImageFiles(accept, maxDimension, quality, false, 1).then(function (list) {
        return list && list.length > 0 ? list[0] : null;
      });
    },

    pickMultiImageBytes: function (accept, maxDimension, quality, maxCount) {
      var limit = typeof maxCount === 'number' && maxCount >= 1 && maxCount <= 20 ? Math.floor(maxCount) : 9;
      return pickImageFiles(accept, maxDimension, quality, true, limit).then(function (list) {
        return { items: list || [] };
      });
    },
  });

  function sniffMimeFromBytes(u8, fallbackMime, name) {
    if (u8 && u8.length >= 3 && u8[0] === 0xff && u8[1] === 0xd8 && u8[2] === 0xff) return 'image/jpeg';
    if (
      u8 &&
      u8.length >= 8 &&
      u8[0] === 0x89 &&
      u8[1] === 0x50 &&
      u8[2] === 0x4e &&
      u8[3] === 0x47
    ) {
      return 'image/png';
    }
    if (
      u8 &&
      u8.length >= 12 &&
      u8[0] === 0x52 &&
      u8[1] === 0x49 &&
      u8[2] === 0x46 &&
      u8[3] === 0x46 &&
      u8[8] === 0x57 &&
      u8[9] === 0x45 &&
      u8[10] === 0x42 &&
      u8[11] === 0x50
    ) {
      return 'image/webp';
    }
    if (u8 && u8.length >= 6 && u8[0] === 0x47 && u8[1] === 0x49 && u8[2] === 0x46 && u8[3] === 0x38) {
      return 'image/gif';
    }
    var m = typeof fallbackMime === 'string' ? fallbackMime.trim().toLowerCase() : '';
    if (m && m.indexOf('image/') === 0) return m;
    var n = typeof name === 'string' ? name.toLowerCase() : '';
    if (n.endsWith('.png')) return 'image/png';
    if (n.endsWith('.webp')) return 'image/webp';
    if (n.endsWith('.gif')) return 'image/gif';
    return 'image/jpeg';
  }

  function pickImageFiles(accept, maxDimension, quality, multiple, limit) {
    if (!document || typeof document.createElement !== 'function') {
      return Promise.resolve([]);
    }
    var acceptAttr = typeof accept === 'string' && accept.trim() ? accept.trim() : 'image/*';
    var maxDim = typeof maxDimension === 'number' && maxDimension >= 128 && maxDimension <= 4096
      ? Math.floor(maxDimension)
      : 1600;
    var q = typeof quality === 'number' && quality >= 0.3 && quality <= 0.96 ? quality : 0.88;
    return new Promise(function (resolve) {
      var input = document.createElement('input');
      input.type = 'file';
      input.accept = acceptAttr;
      input.multiple = Boolean(multiple);
      input.style.position = 'fixed';
      input.style.left = '-9999px';
      input.style.top = '-9999px';
      input.style.opacity = '0';
      input.style.pointerEvents = 'none';

      var settled = false;
      var focusTimer = null;

      function cleanup() {
        if (focusTimer !== null) {
          clearTimeout(focusTimer);
          focusTimer = null;
        }
        window.removeEventListener('focus', onWindowFocus, true);
        input.removeEventListener('change', onChange);
        input.removeEventListener('cancel', onCancel);
        try {
          if (input.parentNode) input.parentNode.removeChild(input);
        } catch (_rmErr) {}
      }

      function finish(list) {
        if (settled) return;
        settled = true;
        cleanup();
        resolve(list || []);
      }

      function onCancel() {
        finish([]);
      }

      function onWindowFocus() {
        if (settled) return;
        if (focusTimer !== null) clearTimeout(focusTimer);
        focusTimer = setTimeout(function () {
          if (!settled) finish([]);
        }, 650);
      }

      function readOneFile(file) {
        return file.arrayBuffer().then(function (ab) {
          var rawBytes = new Uint8Array(ab);
          var rawName = typeof file.name === 'string' && file.name.trim() ? file.name.trim() : 'image.jpg';
          var inMime = sniffMimeFromBytes(rawBytes, file.type, rawName);
          return bridge.normalizeImageBytes(rawBytes, inMime, maxDim, q, false).then(
            function (norm) {
              if (norm && norm.bytes && norm.bytes.byteLength > 0) {
                return {
                  bytes: norm.bytes,
                  mimeType: norm.mimeType || inMime,
                  name: rawName,
                };
              }
              return { bytes: rawBytes, mimeType: inMime, name: rawName };
            },
            function () {
              return { bytes: rawBytes, mimeType: inMime, name: rawName };
            },
          );
        });
      }

      function onChange() {
        if (settled) return;
        if (focusTimer !== null) {
          clearTimeout(focusTimer);
          focusTimer = null;
        }
        // Read File.arrayBuffer() synchronously in onchange (ZERO blob object URLs).
        var selected = input.files ? Array.prototype.slice.call(input.files, 0, limit) : [];
        if (selected.length === 0) {
          finish([]);
          return;
        }
        Promise.all(selected.map(readOneFile)).then(
          function (results) {
            finish(results.filter(function (r) { return r && r.bytes && r.bytes.byteLength > 0; }));
          },
          function () {
            finish([]);
          },
        );
      }

      input.addEventListener('change', onChange);
      input.addEventListener('cancel', onCancel);
      window.addEventListener('focus', onWindowFocus, true);

      try {
        (document.body || document.documentElement).appendChild(input);
        input.click();
      } catch (_clickErr) {
        finish([]);
      }
    });
  }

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

  function purgeStaleServiceWorkersAndCaches(clearAllCaches) {
    var tasks = [];
    try {
      if (navigator && navigator.serviceWorker && typeof navigator.serviceWorker.getRegistrations === 'function') {
        tasks.push(
          navigator.serviceWorker
            .getRegistrations()
            .then(function (regs) {
              if (!regs || !regs.length) return;
              var unregs = [];
              for (var i = 0; i < regs.length; i++) {
                var reg = regs[i];
                if (reg && typeof reg.unregister === 'function') {
                  unregs.push(reg.unregister().catch(function () {}));
                }
              }
              return Promise.all(unregs);
            })
            .catch(function () {}),
        );
      }
    } catch (_swErr) {}
    try {
      if (window.caches && typeof window.caches.keys === 'function') {
        tasks.push(
          window.caches
            .keys()
            .then(function (keys) {
              if (!keys || !keys.length) return;
              var deletes = [];
              for (var i = 0; i < keys.length; i++) {
                var key = String(keys[i] || '');
                if (clearAllCaches || key.indexOf('flutter') !== -1 || key.indexOf('workbox') !== -1) {
                  deletes.push(window.caches.delete(key).catch(function () {}));
                }
              }
              return Promise.all(deletes);
            })
            .catch(function () {}),
        );
      }
    } catch (_cacheErr) {}
    if (tasks.length === 0) return Promise.resolve();
    return new Promise(function (resolve) {
      var settled = false;
      var done = function () {
        if (settled) return;
        settled = true;
        resolve();
      };
      var timer = typeof setTimeout === 'function' ? setTimeout(done, 1500) : null;
      Promise.all(tasks).then(
        function () {
          if (timer !== null) clearTimeout(timer);
          done();
        },
        function () {
          if (timer !== null) clearTimeout(timer);
          done();
        },
      );
    });
  }

  // Proactively retire any legacy flutter_service_worker.js on boot so old SW
  // caches can never serve mismatched .part.js chunks across deploys.
  purgeStaleServiceWorkersAndCaches(false);

  // Unlock WebAudio on first user gesture for iPhone/iPad Safari & mobile Chrome.
  (function installSafariAudioUnlock() {
    var unlocked = false;
    function unlock() {
      if (unlocked) return;
      unlocked = true;
      try {
        var Ctx = window.AudioContext || window.webkitAudioContext;
        if (Ctx) {
          var ctx = new Ctx();
          if (ctx.state === 'suspended') {
            ctx.resume().catch(function () {});
          }
          var osc = ctx.createOscillator();
          var gain = ctx.createGain();
          gain.gain.value = 0;
          osc.connect(gain);
          gain.connect(ctx.destination);
          osc.start(0);
          osc.stop(ctx.currentTime + 0.01);
        }
      } catch (_e) {}
      try {
        bridge.unlockLiveKitAudio();
      } catch (_lkErr) {}
      window.removeEventListener('touchend', unlock, true);
      window.removeEventListener('pointerdown', unlock, true);
    }
    window.addEventListener('touchend', unlock, true);
    window.addEventListener('pointerdown', unlock, true);
  })();
})();
