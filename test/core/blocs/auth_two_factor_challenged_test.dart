import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/blocs/auth_bloc.dart';
import 'package:hinata/core/repositories/auth_repository.dart';
import 'package:hinata/core/storage/app_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A sign-in with Apple or Google into an account with two-factor (HP-25)
/// ends in the same second step as a password sign-in.
void main() {
  late AppStorage storage;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    storage = AppStorage(
      await SharedPreferences.getInstance(),
      const FlutterSecureStorage(),
    );
  });

  blocTest<AuthBloc, AuthState>(
    'a challenge waits for the code with the token the server gave',
    build: () => AuthBloc(repository: _NoAuthRepository(), storage: storage),
    act: (bloc) => bloc.add(const TwoFactorChallenged('mfa-1')),
    expect: () => [
      const AuthState(status: AuthStatus.twoFactorRequired, mfaToken: 'mfa-1'),
    ],
  );
}

class _NoAuthRepository implements AuthRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not faked');
}
