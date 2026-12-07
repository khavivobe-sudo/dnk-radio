{{flutter_js}}
{{flutter_build_config}}

// Boot DNK Radio Web Studio using our frozen same-origin CanvasKit config from
// `boot-config.js` so CanvasKit WASM loads strictly from `/canvaskit/` with
// zero third-party CDN fetch and zero deprecated serviceWorkerSettings warnings.
_flutter.loader.load({
  config: window.flutterConfiguration || { canvasKitBaseUrl: 'canvaskit/' },
});
