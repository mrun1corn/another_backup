import 'package:flutter/foundation.dart';

import '../../domain/models.dart';
import 'auth_repository.dart';

class AuthController extends ChangeNotifier {
  AuthController(this._repository);

  final AuthRepository _repository;

  AuthState _state = const AuthState(stage: AuthStage.loggedOut);

  AuthState get state => _state;

  Future<void> refresh() async {
    _state = await _repository.state();
    notifyListeners();
  }
}
