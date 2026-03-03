import 'package:flutter/foundation.dart';

import '../../domain/models.dart';
import 'auth_repository.dart';

class AuthController extends ChangeNotifier {
  AuthController(this._repository);

  final AuthRepository _repository;

  AuthState _state = const AuthState(stage: AuthStage.loggedOut);
  bool _loading = false;

  AuthState get state => _state;
  bool get loading => _loading;

  Future<void> refresh() async {
    _loading = true;
    try {
      _state = await _repository.state();
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<AuthState> startLogin(String phone) async {
    _loading = true;
    try {
      _state = await _repository.startLogin(phone);
      return _state;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<AuthState> submitCode(String code) async {
    _loading = true;
    try {
      await _repository.submitCode(code);
      _state = await _repository.state();
      return _state;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<AuthState> submitPassword(String password) async {
    _loading = true;
    try {
      await _repository.submitPassword(password);
      _state = await _repository.state();
      return _state;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<AuthState> logout() async {
    _loading = true;
    try {
      await _repository.logout();
      _state = await _repository.state();
      return _state;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }
}
