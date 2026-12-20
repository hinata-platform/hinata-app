{{flutter_js}}
{{flutter_build_config}}

// The engine loads its fallback fonts (Roboto, Noto for scripts the bundled
// fonts lack, emoji) from fonts.gstatic.com by default. The release image
// mirrors them under /font-fallback/ at build time
// (deploy/mirror-font-fallbacks.sh), so a visitor's browser never contacts a
// third party just to render text.
_flutter.loader.load({
  config: {
    fontFallbackBaseUrl: "/font-fallback/",
  },
  serviceWorkerSettings: {
    serviceWorkerVersion: {{flutter_service_worker_version}},
  },
});
