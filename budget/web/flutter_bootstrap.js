{{flutter_js}}
{{flutter_build_config}}

(function () {
  var loading = document.querySelector('#loading');
  _flutter.loader.load({
    onEntrypointLoaded: async function (engineInitializer) {
      if (loading) loading.classList.add('main_done');
      const appRunner = await engineInitializer.initializeEngine({
        useColorEmoji: true,
      });
      if (loading) loading.classList.add('init_done');
      await appRunner.runApp();
      if (loading) {
        window.setTimeout(function () {
          loading.remove();
        }, 200);
      }

      const flutterRoot = document.getElementsByTagName('flt-glass-pane').item(0);
      if (flutterRoot) {
        flutterRoot.addEventListener('touchstart', function (e) {
          if (e.pageX > 24 && e.pageX < window.innerWidth - 24) return;
          e.preventDefault();
        });
      }
    },
  });
})();
