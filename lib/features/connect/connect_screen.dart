import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/widgets/hive_loader.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/blocs/app_config_bloc.dart';
import '../../core/i18n/i18n.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/hex_mark.dart';
import '../auth/auth_shell.dart';
import '../legal/legal_links.dart';
import 'hinata_cloud.dart';
import 'server_switcher.dart';
import '../../core/widgets/hive_widgets.dart' show forwardChevron;
import '../../core/theme/app_type.dart';

/// First screen: the app cannot run without a server, so we ask for its URL
/// and only continue once /api/v1/meta answers.
///
/// Uses the same frame as sign-in and registration ([AuthShell] with an
/// [AuthGlassCard]), so the way into the app looks the same from the first
/// screen on. Official store builds also offer "Try hinata", which connects
/// to the public test instance ([HinataCloud]) for people without a server.
class ConnectScreen extends StatefulWidget {
  const ConnectScreen({super.key});

  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  final _controller = TextEditingController(text: 'https://');
  final _formKey = GlobalKey<FormState>();

  /// Whether the running connection attempt came from "Try hinata", so the
  /// spinner shows on the button that was pressed.
  bool _tryingCloud = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AuthShell(
      maxContentWidth: 440,
      child: BlocConsumer<AppConfigBloc, AppConfigState>(
        listenWhen: (previous, current) =>
            current.status != AppConfigStatus.connecting,
        listener: (context, state) {
          if (_tryingCloud) setState(() => _tryingCloud = false);
        },
        builder: (context, state) {
          final connecting = state.status == AppConfigStatus.connecting;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AuthGlassCard(
                child: Form(
                  key: _formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Center(child: HivBrandLockup(hexSize: 56)),
                      const SizedBox(height: 20),
                      Semantics(
                        header: true,
                        child: Text(
                          context.t('connect.title'),
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        context.t('connect.subtitle'),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppColors.textSecondary),
                      ),
                      const SizedBox(height: 20),
                      TextFormField(
                        controller: _controller,
                        enabled: !connecting,
                        keyboardType: TextInputType.url,
                        autofillHints: const [AutofillHints.url],
                        autocorrect: false,
                        textInputAction: TextInputAction.go,
                        decoration: InputDecoration(
                          hintText: 'https://hinata.example.org',
                          prefixIcon: const Icon(LucideIcons.server, size: 18),
                          labelText: context.t('connect.serverUrl'),
                        ),
                        validator: (value) {
                          final uri = Uri.tryParse(value?.trim() ?? '');
                          if (uri == null ||
                              uri.host.isEmpty ||
                              !(uri.isScheme('http') ||
                                  uri.isScheme('https'))) {
                            return context.t('connect.invalidUrl');
                          }
                          return null;
                        },
                        onFieldSubmitted: (_) => _submit(),
                      ),
                      if (state.errorKey != null) ...[
                        const SizedBox(height: 12),
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            context.t(state.errorKey!),
                            textAlign: TextAlign.center,
                            style: TextStyle(color: AppColors.dangerInk),
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: connecting ? null : _submit,
                        child: connecting && !_tryingCloud
                            ? SizedBox(
                                width: 22,
                                height: 22,
                                child: HiveLoader(
                                  strokeWidth: 2,
                                  color: AppColors.primary,
                                ),
                              )
                            : Text(context.t('connect.action')),
                      ),
                      if (state.officialBuild)
                        ..._tryHinataCloud(context, connecting),
                      ..._savedServers(context, connecting),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const LegalLinks(),
            ],
          );
        },
      ),
    );
  }

  void _submit() {
    if (_formKey.currentState?.validate() ?? false) {
      context.read<AppConfigBloc>().add(
        ServerUrlSubmitted(_controller.text.trim()),
      );
    }
  }

  void _tryCloud() {
    setState(() => _tryingCloud = true);
    context.read<AppConfigBloc>().add(
      const ServerUrlSubmitted(HinataCloud.serverUrl),
    );
  }

  /// "Try hinata": connects to the public test instance, for people who
  /// installed the app from a store and have no server of their own yet.
  /// Official builds only (see [HinataCloud]).
  List<Widget> _tryHinataCloud(BuildContext context, bool connecting) {
    return [
      const SizedBox(height: 18),
      _LabelledDivider(label: context.t('auth.or')),
      const SizedBox(height: 18),
      OutlinedButton.icon(
        onPressed: connecting ? null : _tryCloud,
        icon: connecting && _tryingCloud
            ? const SizedBox(
                width: 18,
                height: 18,
                child: HiveLoader(size: 18, strokeWidth: 2),
              )
            : const Icon(LucideIcons.sparkles, size: 18),
        label: Text(context.t('connect.tryAction')),
      ),
      const SizedBox(height: 10),
      Text(
        context.t('connect.tryHint'),
        textAlign: TextAlign.center,
        style: TextStyle(
          color: AppColors.textSecondary,
          fontSize: AppType.caption,
        ),
      ),
      Center(
        child: TextButton(
          style: const ButtonStyle(
            minimumSize: WidgetStatePropertyAll(Size(44, 44)),
          ),
          onPressed: () => launchUrl(
            legalUrl(context, HinataCloud.privacyPolicySlug),
            mode: LaunchMode.externalApplication,
          ),
          child: Text(context.t('connect.tryPrivacy')),
        ),
      ),
    ];
  }

  /// Previously connected servers, offered as one-tap shortcuts below the URL
  /// field, handy when re-connecting (e.g. after a server was unreachable) or
  /// hopping between several backends. Empty on a truly first launch.
  List<Widget> _savedServers(BuildContext context, bool connecting) {
    final servers = context.read<AppStorage>().servers;
    if (servers.isEmpty) return const [];
    return [
      const SizedBox(height: 18),
      _LabelledDivider(label: context.t('server.saved')),
      const SizedBox(height: 6),
      for (final server in servers)
        ListTile(
          enabled: !connecting,
          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          minTileHeight: 48,
          leading: Icon(
            LucideIcons.server,
            size: 18,
            color: AppColors.accentInk,
          ),
          title: Text(
            server.displayName,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            server.host,
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: AppType.caption,
            ),
          ),
          trailing: Icon(forwardChevron(context), size: 18),
          onTap: connecting
              ? null
              : () => switchToServer(context, server.url, retry: true),
        ),
    ];
  }
}

/// A hairline with a short label in the middle, as between the ways in on the
/// sign-in screen.
class _LabelledDivider extends StatelessWidget {
  const _LabelledDivider({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Expanded(child: Divider()),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            label,
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: AppType.label,
            ),
          ),
        ),
        const Expanded(child: Divider()),
      ],
    );
  }
}
