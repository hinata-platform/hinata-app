import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../config/runtime_config.dart';
import '../platform/native_social_client.dart' show HinataSocialClients;
import '../repositories/meta_repository.dart';
import '../models/core_models.dart';
import '../models/server_profile.dart';
import '../storage/app_storage.dart';

/// Connection lifecycle: pick server -> verify -> (setup) -> ready.
/// Also enforces the server's minimum app version on every start, except on
/// web: a browser loads the newest build on every reload, so there is nothing
/// to update and a stale cached build must never lock colleagues out.
sealed class AppConfigEvent extends Equatable {
  const AppConfigEvent();

  @override
  List<Object?> get props => [];
}

class AppConfigStarted extends AppConfigEvent {
  const AppConfigStarted();
}

class ServerUrlSubmitted extends AppConfigEvent {
  const ServerUrlSubmitted(this.url);

  final String url;

  @override
  List<Object?> get props => [url];
}

class SetupFinished extends AppConfigEvent {
  const SetupFinished();
}

/// Re-read `/api/v1/meta` on a running app, because what it says can change
/// under us: an admin flips a platform flag and the nav entry, the routes and
/// the endpoints behind it change with it.
///
/// Fired on app resume, right after an admin saves the settings, and whenever
/// the server answers `error.feature.disabled` — that last one means our idea
/// of a flag is stale, so the honest reaction is to ask again rather than to
/// show "not found".
class MetaRefreshRequested extends AppConfigEvent {
  const MetaRefreshRequested({this.force = false});

  /// Skip the rate limit, because this caller *knows* the answer changed.
  ///
  /// The three senders are not equally informed. A window regaining focus and a
  /// request that came back "feature disabled" are guesses — worth acting on,
  /// worth throttling. An administrator who just saved the settings is not
  /// guessing: they changed the thing, and the whole point of this event is
  /// that the nav entry appears behind them rather than after the next restart.
  /// A cooldown that swallowed that save would recreate the exact failure this
  /// event exists to prevent, on the one path with certain knowledge.
  final bool force;
}

enum AppConfigStatus {
  initial,
  connecting,
  needsServerUrl,
  needsSetup,
  updateRequired,
  ready,
}

class AppConfigState extends Equatable {
  const AppConfigState({
    this.status = AppConfigStatus.initial,
    this.meta,
    this.appVersion = '1.0.0',
    this.errorKey,
    this.officialBuild = false,
  });

  final AppConfigStatus status;
  final ServerMeta? meta;
  final String appVersion;
  final String? errorKey;

  /// Whether this is the official build, the only one Apple's and Google's
  /// native sheets are registered for (HP-25, SPEC 6.7 point 9).
  final bool officialBuild;

  AppConfigState copyWith({
    AppConfigStatus? status,
    ServerMeta? meta,
    String? appVersion,
    String? errorKey,
    bool? officialBuild,
  }) => AppConfigState(
    status: status ?? this.status,
    meta: meta ?? this.meta,
    appVersion: appVersion ?? this.appVersion,
    errorKey: errorKey,
    officialBuild: officialBuild ?? this.officialBuild,
  );

  @override
  List<Object?> get props => [
    status,
    meta,
    appVersion,
    errorKey,
    officialBuild,
  ];
}

class AppConfigBloc extends Bloc<AppConfigEvent, AppConfigState> {
  AppConfigBloc({
    required this.repository,
    required this.storage,
    this.enforceMinAppVersion = !kIsWeb,
  }) : super(const AppConfigState()) {
    on<AppConfigStarted>(_onStarted, transformer: restartable());
    on<ServerUrlSubmitted>(_onServerUrlSubmitted, transformer: droppable());
    on<SetupFinished>(_onSetupFinished);
    // Droppable: resume, admin-save and a feature-disabled response can all
    // land within the same second, and one fresh /meta answers all three.
    on<MetaRefreshRequested>(_onMetaRefresh, transformer: droppable());
  }

  final MetaRepository repository;
  final AppStorage storage;

  /// Whether `minAppVersion` from `/meta` can lock this client out. Only store
  /// apps have a version to update; the web app fetches the current build on
  /// reload, so it never shows the update screen.
  final bool enforceMinAppVersion;

  bool _mustUpdate(ServerMeta meta) =>
      enforceMinAppVersion &&
      isVersionBelow(state.appVersion, meta.minAppVersion);

  /// How long a successful `/meta` read stands before another is worth making.
  /// See [_onMetaRefresh]; also the ceiling on how stale a flag can be, so it
  /// is a minute rather than an hour.
  static const Duration _metaRefreshCooldown = Duration(seconds: 60);

  /// When the last refresh actually reached the server. Null until one does, so
  /// the first request after start is never held back.
  DateTime? _lastMetaRefresh;

  /// The default server URL that actually applies on this platform.
  ///
  /// No-baked-backend rule: the shipped image/app bakes **no** backend. The hosted
  /// web build resolves its default at *runtime* from `window.hinataDefaultServer`
  /// (injected by `config.js`, which the Docker entrypoint regenerates from the
  /// `HINATA_DEFAULT_SERVER` container env) — so the operator sets the backend
  /// purely at deployment, not at build time. Empty ⇒ show /connect.
  ///
  /// The native store apps (iOS/Android/macOS) must **never** pin a backend, so
  /// we additionally gate to the web build here as defense-in-depth: even if a
  /// native platform ever exposed a value, a fresh install still asks for the
  /// server URL on first launch.
  static String get _effectiveDefaultServer =>
      kIsWeb ? runtimeDefaultServer : '';

  Future<void> _onStarted(
    AppConfigStarted event,
    Emitter<AppConfigState> emit,
  ) async {
    final info = await PackageInfo.fromPlatform();
    final version = info.version;
    final official =
        !kIsWeb && info.packageName == HinataSocialClients.officialAppId;
    if (storage.serverUrl == null) {
      if (_effectiveDefaultServer.isEmpty) {
        emit(
          state.copyWith(
            status: AppConfigStatus.needsServerUrl,
            appVersion: version,
            officialBuild: official,
          ),
        );
        return;
      }
      await storage.setServerUrl(_effectiveDefaultServer);
    }
    emit(
      state.copyWith(
        status: AppConfigStatus.connecting,
        appVersion: version,
        officialBuild: official,
      ),
    );
    await _verify(emit);
  }

  Future<void> _onServerUrlSubmitted(
    ServerUrlSubmitted event,
    Emitter<AppConfigState> emit,
  ) async {
    var url = event.url.trim();
    if (url.endsWith('/')) url = url.substring(0, url.length - 1);
    final uri = Uri.tryParse(url);
    if (uri == null ||
        !(uri.isScheme('https') || uri.isScheme('http')) ||
        uri.host.isEmpty) {
      emit(state.copyWith(errorKey: 'connect.invalidUrl'));
      return;
    }
    emit(state.copyWith(status: AppConfigStatus.connecting));
    await storage.setServerUrl(url);
    await _verify(emit);
  }

  Future<void> _onSetupFinished(
    SetupFinished event,
    Emitter<AppConfigState> emit,
  ) async {
    await _verify(emit);
  }

  /// Refreshes the server metadata in place, without disturbing the connection
  /// state machine. Only meaningful once the app is up: before that, `_verify`
  /// owns the flow and would fight this.
  ///
  /// A failed read keeps the metadata we already have. Losing the network for a
  /// moment must not throw a working session back to the connect screen —
  /// unlike boot, there is a perfectly good previous answer to keep using.
  ///
  /// Rate-limited, because the *guessing* triggers are cheaper than the call
  /// ([MetaRefreshRequested.force] is the exception, and the reason it exists). On desktop
  /// and web `resumed` fires on every window focus, so alt-tabbing would be a
  /// round trip each time; and a screen that keeps calling a switched-off route
  /// would ask once per failed request. `/meta` shares the per-IP API budget
  /// with everything else, and behind an office NAT that budget is shared with
  /// everyone. A platform flag that changes about once a month does not need
  /// checking more often than this.
  Future<void> _onMetaRefresh(
    MetaRefreshRequested event,
    Emitter<AppConfigState> emit,
  ) async {
    if (state.status != AppConfigStatus.ready) return;
    final last = _lastMetaRefresh;
    if (!event.force &&
        last != null &&
        DateTime.now().difference(last) < _metaRefreshCooldown) {
      return;
    }
    try {
      final meta = await repository.meta();
      _lastMetaRefresh = DateTime.now();
      // The server can also raise its minimum version while we run; honour it
      // here exactly as the boot path does rather than letting a too-old client
      // keep talking to it.
      if (_mustUpdate(meta)) {
        emit(
          state.copyWith(status: AppConfigStatus.updateRequired, meta: meta),
        );
        return;
      }
      emit(state.copyWith(meta: meta));
    } catch (_) {
      // Keep the last known metadata.
    }
  }

  Future<void> _verify(Emitter<AppConfigState> emit) async {
    try {
      final meta = await repository.meta();
      // Remember a friendly label for this server (its organization name) so the
      // multi-server switcher can show "Acme" rather than a bare host.
      final url = storage.serverUrl;
      if (url != null) {
        await storage.upsertServer(
          ServerProfile(url: url, label: meta.organizationName),
        );
      }
      if (_mustUpdate(meta)) {
        emit(
          state.copyWith(status: AppConfigStatus.updateRequired, meta: meta),
        );
      } else if (!meta.setupCompleted) {
        emit(state.copyWith(status: AppConfigStatus.needsSetup, meta: meta));
      } else {
        emit(state.copyWith(status: AppConfigStatus.ready, meta: meta));
      }
    } catch (_) {
      emit(
        state.copyWith(
          status: AppConfigStatus.needsServerUrl,
          errorKey: 'connect.failed',
        ),
      );
    }
  }
}
