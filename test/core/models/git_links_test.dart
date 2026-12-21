import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/models/git_connection.dart';
import 'package:hinata/core/models/git_dev_info.dart';

void main() {
  test('links of a repo on a self-hosted server open that server', () {
    const host = 'git.example.org:8443';

    expect(
      gitBranchUrl(GitProvider.gitlab, 'team/app', 'feat/x', host: host),
      'https://git.example.org:8443/team/app/-/tree/feat/x',
    );
    expect(
      gitCommitUrl(GitProvider.github, 'acme/api', 'abc123', host: host),
      'https://git.example.org:8443/acme/api/commit/abc123',
    );
    expect(
      gitPrUrl(GitProvider.gitlab, 'team/app', 7, host: host),
      'https://git.example.org:8443/team/app/-/merge_requests/7',
    );
  });

  test('without a host the links open the public site', () {
    expect(
      gitPrUrl(GitProvider.github, 'acme/api', 7),
      'https://github.com/acme/api/pull/7',
    );
  });

  test('a connection reads the host of its server', () {
    final git = GitConnection.fromJson({
      'provider': 'gitlab',
      'owner': 'team',
      'repo': 'app',
      'apiHost': 'git.example.org',
    });

    expect(git!.apiHost, 'git.example.org');
    expect(
      GitConnection.fromJson({
        'provider': 'github',
        'owner': 'a',
        'repo': 'b',
      })!.apiHost,
      isNull,
    );
  });
}
