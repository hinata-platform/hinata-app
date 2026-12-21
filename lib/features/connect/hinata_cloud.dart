/// hinata Cloud, the publisher's public test instance.
///
/// Only the official store builds offer it on the connect screen, so a fork
/// or someone else's web deployment never points people at a server they do
/// not run.
abstract final class HinataCloud {
  /// The server the "Try hinata" button connects to.
  static const serverUrl = 'https://api.hinata.ahmadre.com';

  /// Slug of the instance's privacy policy on the project website.
  static const privacyPolicySlug = 'cloud-privacy';
}
