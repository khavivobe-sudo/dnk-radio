// Pin CanvasKit to this origin.
    //
    // By default a release build fetches the renderer from
    // https://www.gstatic.com/flutter-canvaskit/<engineRevision>/. That is a
    // third-party dependency on the critical path of every cold start:
    //   * it is blocked outright by a strict Content-Security-Policy,
    //   * it fails behind captive portals and on flaky mobile networks,
    //   * and `--no-web-resources-cdn` does NOT disable it — the bootstrap picks
    //     gstatic whenever `engineRevision && !useLocalCanvasKit`, and the engine
    //     revision is always present in a release build.
    //
    // The build already copies canvaskit/*.wasm next to index.html, so pointing
    // `canvasKitBaseUrl` at that folder removes the network hop entirely.
    window.flutterConfiguration = { canvasKitBaseUrl: 'canvaskit/' };
