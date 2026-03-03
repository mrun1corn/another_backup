import '../../domain/models.dart';
import '../../telegram/telegram_gateway.dart';

class AuthRepository {
  const AuthRepository(this._gateway);

  final TelegramClientGateway _gateway;

  Future<AuthState> state() => _gateway.getAuthState();
  Future<AuthState> startLogin(String phone) => _gateway.startLogin(phone);
  Future<void> submitCode(String code) => _gateway.submitCode(code);
  Future<void> submitPassword(String password) => _gateway.submitPassword(password);
  Future<void> logout() => _gateway.logout();
}
