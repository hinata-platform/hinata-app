import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/router/app_router.dart';

void main() {
  test('an old requests link keeps the request it names', () {
    final target = Uri.parse(
      legacyAbsencesRedirect(
        Uri.parse('/absences/requests?request=r-1'),
        'requests',
      ),
    );

    expect(target.path, '/time/absences');
    expect(target.queryParameters, {'request': 'r-1', 'scope': 'requests'});
  });

  test('an old inbox link without a query opens the inbox', () {
    expect(
      legacyAbsencesRedirect(Uri.parse('/absences/inbox'), 'inbox'),
      '/time/absences?scope=inbox',
    );
  });
}
