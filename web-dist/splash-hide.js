window.addEventListener('flutter-first-frame', function () {
      var el = document.getElementById('loading');
      if (el) { el.classList.add('hidden'); setTimeout(function(){ el.remove(); }, 700); }
    });
