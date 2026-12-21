import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/i18n/i18n.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_type.dart';

/// The app's legal documents are hosted centrally on the project website so
/// they are reachable independently of any server instance (store listings
/// reference the same URLs). `/privacy-policy` and `/terms-of-service` are
/// language-neutral entry points; the language-specific pages live under
/// `/{lang}/{slug}`.
const String _legalBaseUrl = 'https://hinata.ahmadre.com';

/// Who provides the app, as section 1 of the terms of service names them.
/// Only the app: every server is run by its own operator.
const String appProviderName = 'Rebar Ahmad';
const String appProviderEmail = 'hinata@ahmadre.com';

/// The languages the hosted legal pages are actually published in.
///
/// Deliberately narrower than the languages the app itself speaks: a privacy
/// policy and terms of service are legal instruments, not UI copy, and a
/// machine translation of one is not a translation anybody should be asked to
/// agree to. Until a reviewed translation is published, those readers are sent
/// to the English text — the document that is actually binding — rather than to
/// a 404 or to a version nobody has checked.
const Set<String> _publishedLegalLanguages = {'en', 'de'};

/// Public URL of a hosted legal page, in the reader's language where one has
/// been published and in English otherwise.
Uri legalUrl(BuildContext context, String slug) {
  final code = Localizations.localeOf(context).languageCode;
  final lang = _publishedLegalLanguages.contains(code) ? code : 'en';
  return Uri.parse('$_legalBaseUrl/$lang/$slug');
}

/// Opens the hosted privacy policy in the external browser.
Future<void> openPrivacyPolicy(BuildContext context) => launchUrl(
  legalUrl(context, 'privacy-policy'),
  mode: LaunchMode.externalApplication,
);

/// Opens the hosted terms of service in the external browser.
Future<void> openTermsOfService(BuildContext context) => launchUrl(
  legalUrl(context, 'terms-of-service'),
  mode: LaunchMode.externalApplication,
);

/// Opens the app provider's hosted imprint in the external browser (HIN-178).
Future<void> openImprint(BuildContext context) => launchUrl(
  legalUrl(context, 'impressum'),
  mode: LaunchMode.externalApplication,
);

/// A centred pair of links to the hosted legal pages (terms of service +
/// privacy policy), used as a footer in the auth area (login / register).
///
/// With [contactEmail], a third link reaches whoever runs the server, for
/// questions about its content before anybody has an account (HIN-175).
class LegalLinks extends StatelessWidget {
  const LegalLinks({super.key, this.contactEmail});

  final String? contactEmail;

  @override
  Widget build(BuildContext context) {
    final linkStyle = TextStyle(
      color: AppColors.textSecondary,
      fontSize: AppType.label,
      decoration: TextDecoration.underline,
      decorationColor: AppColors.textSecondary,
    );
    // A visual separator only; a screen reader would read "middle dot".
    Widget dot() => ExcludeSemantics(
      child: Text('·', style: TextStyle(color: AppColors.textSecondary)),
    );
    final contact = contactEmail;
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 10,
      children: [
        Semantics(
          link: true,
          child: InkWell(
            onTap: () => openTermsOfService(context),
            child: Text(context.t('auth.termsOfService'), style: linkStyle),
          ),
        ),
        dot(),
        Semantics(
          link: true,
          child: InkWell(
            onTap: () => openPrivacyPolicy(context),
            child: Text(context.t('auth.privacyPolicy'), style: linkStyle),
          ),
        ),
        if (contact != null) ...[
          dot(),
          Semantics(
            link: true,
            child: InkWell(
              onTap: () => launchUrl(
                Uri(scheme: 'mailto', path: contact),
                mode: LaunchMode.externalApplication,
              ),
              child: Text(context.t('auth.contact'), style: linkStyle),
            ),
          ),
        ],
      ],
    );
  }
}
