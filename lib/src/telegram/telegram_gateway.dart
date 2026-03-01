import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:libtdjson/libtdjson.dart' as td;
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import '../config.dart';
import '../domain/models.dart';
import '../storage/secure_store.dart';

const String _backupCaptionPrefix = 'backup_v=2;meta=';
const String _backupCompactPrefix = 'ab2|';

String encodeBackupCaption(MediaFingerprint fingerprint) {
  final String media = fingerprint.mediaType == MediaType.photo ? 'p' : 'v';
  return '$_backupCompactPrefix'
      '${fingerprint.sha256}|'
      '${fingerprint.sizeBytes}|'
      '$media|'
      '${fingerprint.createdAtMs}';
}

MediaFingerprint? parseBackupCaption(String? caption) {
  if (caption == null || caption.trim().isEmpty) {
    return null;
  }

  final String trimmed = caption.trim();

  if (trimmed.startsWith(_backupCompactPrefix)) {
    final List<String> parts = trimmed.split('|');
    if (parts.length != 5) {
      return null;
    }
    final String sha256 = parts[1].trim();
    final int? sizeBytes = int.tryParse(parts[2]);
    final String media = parts[3].trim();
    final int? createdAtMs = int.tryParse(parts[4]);
    if (sha256.isEmpty || sizeBytes == null || sizeBytes <= 0 || createdAtMs == null) {
      return null;
    }
    final MediaType mediaType = media == 'v' ? MediaType.video : MediaType.photo;
    return MediaFingerprint(
      localId: '',
      sha256: sha256,
      sizeBytes: sizeBytes,
      createdAtMs: createdAtMs,
      mediaType: mediaType,
    );
  }

  // Backward compatibility: parse older JSON/base64 caption format.
  if (!trimmed.startsWith(_backupCaptionPrefix)) {
    return null;
  }

  final String encoded = trimmed.substring(_backupCaptionPrefix.length).trim();
  if (encoded.isEmpty) {
    return null;
  }

  try {
    final String normalized = base64Url.normalize(encoded);
    final String jsonPayload = utf8.decode(base64Url.decode(normalized));
    final Object? raw = json.decode(jsonPayload);
    if (raw is! Map<String, dynamic>) {
      return null;
    }
    return MediaFingerprint.fromJsonMap(raw);
  } catch (_) {
    return null;
  }
}

class TelegramGatewayException implements Exception {
  TelegramGatewayException(this.code, this.message, {this.retryable = false});

  final String code;
  final String message;
  final bool retryable;

  @override
  String toString() => 'TelegramGatewayException($code, $message)';
}

abstract class TelegramAuthGateway {
  Future<AuthState> startLogin(String phoneNumber);
  Future<void> submitCode(String code);
  Future<void> submitPassword(String password);
  Future<void> logout();
}

abstract class TelegramClientGateway implements TelegramAuthGateway {
  Future<AuthState> getAuthState();
  Future<bool?> isPremium();
  Future<List<TelegramSavedMessageDocument>> listSavedMessageDocuments({
    int limit = 1000,
    bool includeLegacy = true,
  });

  Future<TelegramUploadResult> uploadToSavedMessages({
    required String localPath,
    required MediaType mediaType,
    MediaFingerprint? fingerprint,
  });
}

class TdlibTelegramGateway implements TelegramClientGateway {
  TdlibTelegramGateway(this._config, this._secureStore);

  final AppConfig _config;
  final SecureStore _secureStore;

  static const String _phoneKey = 'tdlib_last_phone_number';
  static const String _dbKey = 'tdlib_database_key';

  td.Service? _service;
  Future<void>? _initializing;

  AuthState _authState = const AuthState(stage: AuthStage.loggedOut);
  String? _cachedPhoneNumber;
  int? _savedMessagesChatId;
  bool? _isPremium;

  @override
  Future<AuthState> startLogin(String phoneNumber) async {
    final String normalizedPhone = phoneNumber.trim();
    if (normalizedPhone.isEmpty) {
      throw TelegramGatewayException(
        'invalid_phone',
        'Phone number is required.',
      );
    }

    await _ensureStarted();

    _cachedPhoneNumber = normalizedPhone;
    await _secureStore.write(_phoneKey, normalizedPhone);

    await _sendSync(<String, dynamic>{
      '@type': 'setAuthenticationPhoneNumber',
      'phone_number': normalizedPhone,
      'settings': <String, dynamic>{
        '@type': 'phoneNumberAuthenticationSettings',
        'allow_flash_call': false,
        'is_current_phone_number': false,
        'allow_sms_retriever_api': false,
      },
    });

    await _refreshAuthState();
    return _authState;
  }

  @override
  Future<void> submitCode(String code) async {
    final String normalizedCode = code.trim();
    if (normalizedCode.isEmpty) {
      throw TelegramGatewayException(
        'invalid_code',
        'Verification code is required.',
      );
    }

    await _sendSync(<String, dynamic>{
      '@type': 'checkAuthenticationCode',
      'code': normalizedCode,
    });

    await _refreshAuthState();
  }

  @override
  Future<void> submitPassword(String password) async {
    if (password.isEmpty) {
      throw TelegramGatewayException(
        'invalid_password',
        'Password is required.',
      );
    }

    await _sendSync(<String, dynamic>{
      '@type': 'checkAuthenticationPassword',
      'password': password,
    });

    await _refreshAuthState();
  }

  @override
  Future<void> logout() async {
    await _ensureStarted();

    try {
      await _sendSync(<String, dynamic>{'@type': 'logOut'});
    } catch (_) {
      // Preserve logout best-effort behavior even if the native client is already closing.
    }

    _authState = const AuthState(stage: AuthStage.loggedOut);
    _savedMessagesChatId = null;
    _isPremium = null;
    _cachedPhoneNumber = null;

    await _secureStore.delete(_phoneKey);

    final td.Service? running = _service;
    if (running != null && running.isRunning) {
      await running.stop();
    }
    _service = null;
  }

  @override
  Future<AuthState> getAuthState() async {
    await _ensureStarted();
    await _refreshAuthState();
    return _authState;
  }

  @override
  Future<bool?> isPremium() async {
    await _ensureStarted();
    if (!_authState.isAuthorized) {
      return null;
    }

    await _refreshAccountCache();
    return _isPremium;
  }

  @override
  Future<List<TelegramSavedMessageDocument>> listSavedMessageDocuments({
    int limit = 1000,
    bool includeLegacy = true,
  }) async {
    await _ensureStarted();
    await _refreshAuthState();

    if (!_authState.isAuthorized || limit <= 0) {
      return <TelegramSavedMessageDocument>[];
    }

    final int chatId = await _resolveSavedMessagesChatId();
    final List<TelegramSavedMessageDocument> results =
        <TelegramSavedMessageDocument>[];
    final Set<String> seen = <String>{};

    int fromMessageId = 0;
    while (results.length < limit) {
      final int remaining = limit - results.length;
      final int batchSize = remaining > 100 ? 100 : remaining;

      final Map<String, dynamic> response = await _sendSync(<String, dynamic>{
        '@type': 'getChatHistory',
        'chat_id': chatId,
        'from_message_id': fromMessageId,
        'offset': 0,
        'limit': batchSize,
        'only_local': false,
      });

      final Object? rawMessages = response['messages'];
      if (rawMessages is! List || rawMessages.isEmpty) {
        break;
      }

      int nextFromMessageId = fromMessageId;
      for (final Object? rawMessage in rawMessages) {
        if (rawMessage is! Map<String, dynamic>) {
          continue;
        }
        final int messageId = _asInt(rawMessage['id']);
        if (messageId > 0) {
          nextFromMessageId = messageId;
        }
        final String dedupeKey = '$chatId:$messageId';
        if (seen.contains(dedupeKey)) {
          continue;
        }
        final TelegramSavedMessageDocument? doc = _extractDocument(
          chatId: chatId,
          message: rawMessage,
          includeLegacy: includeLegacy,
        );
        if (doc != null) {
          seen.add(dedupeKey);
          results.add(doc);
          if (results.length >= limit) {
            break;
          }
        }
      }

      if (nextFromMessageId == fromMessageId) {
        break;
      }
      fromMessageId = nextFromMessageId;
    }

    return results;
  }

  @override
  Future<TelegramUploadResult> uploadToSavedMessages({
    required String localPath,
    required MediaType mediaType,
    MediaFingerprint? fingerprint,
  }) async {
    await _ensureStarted();
    await _refreshAuthState();

    if (!_authState.isAuthorized) {
      throw TelegramGatewayException(
        'unauthorized',
        'Login required before uploading.',
      );
    }

    if (localPath.trim().isEmpty) {
      throw TelegramGatewayException('invalid_path', 'Local path is required.');
    }

    final File file = File(localPath);
    if (!file.existsSync()) {
      throw TelegramGatewayException('file_missing', 'Local file not found.');
    }

    final int chatId = await _resolveSavedMessagesChatId();
    final String caption = fingerprint == null
        ? 'Backup ${mediaType.value} ${DateTime.now().toUtc().toIso8601String()}'
        : encodeBackupCaption(fingerprint);

    final Map<String, dynamic> message = await _sendSync(<String, dynamic>{
      '@type': 'sendMessage',
      'chat_id': chatId,
      'input_message_content': <String, dynamic>{
        '@type': 'inputMessageDocument',
        'document': <String, dynamic>{
          '@type': 'inputFileLocal',
          'path': localPath,
        },
        'caption': <String, dynamic>{'@type': 'formattedText', 'text': caption},
        'disable_content_type_detection': false,
      },
    });

    final int messageId = _asInt(message['id']);
    return TelegramUploadResult(
      remoteChatId: chatId,
      remoteMessageId: messageId,
      fileId: '$chatId:$messageId',
    );
  }

  Future<void> _ensureStarted() async {
    if (_service != null && _service!.isRunning) {
      return;
    }

    if (_initializing != null) {
      await _initializing;
      return;
    }

    _initializing = _startService();
    try {
      await _initializing;
    } finally {
      _initializing = null;
    }
  }

  Future<void> _startService() async {
    if (!_config.hasTelegramCredentials) {
      throw TelegramGatewayException(
        'missing_api_credentials',
        'Telegram API credentials are missing. Run with TELEGRAM_API_ID and TELEGRAM_API_HASH.',
      );
    }

    _cachedPhoneNumber ??= await _secureStore.read(_phoneKey);

    final Directory supportDir = await getApplicationSupportDirectory();
    final Directory dbDir = Directory(path.join(supportDir.path, 'tdlib-db'));
    if (!await dbDir.exists()) {
      await dbDir.create(recursive: true);
    }

    final Directory filesDir = await getTemporaryDirectory();
    final String encryptionKey = await _loadOrCreateDatabaseKey();

    final td.Service service = td.Service(
      start: false,
      timeout: 10,
      newVerbosityLevel: 0,
      tdlibParameters: <String, dynamic>{
        'api_id': _config.telegramApiId,
        'api_hash': _config.telegramApiHash,
        'device_model': 'Flutter-${Platform.operatingSystem}',
        'system_language_code': Platform.localeName,
        'application_version': '1.0.0',
        'database_directory': dbDir.path,
        'files_directory': filesDir.path,
        'database_encryption_key': encryptionKey,
        'use_file_database': true,
        'use_chat_info_database': true,
        'use_message_database': true,
        'enable_storage_optimizer': true,
      },
      afterReceive: _handleUpdate,
    );

    _service = service;
    await service.start();
    await _refreshAuthState();
  }

  Future<String> _loadOrCreateDatabaseKey() async {
    final String? existing = await _secureStore.read(_dbKey);
    if (existing != null && existing.isNotEmpty) {
      return existing;
    }

    const String alphabet =
        'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final Random random = Random.secure();
    final String key = List<String>.generate(
      32,
      (_) => alphabet[random.nextInt(alphabet.length)],
    ).join();

    await _secureStore.write(_dbKey, key);
    return key;
  }

  void _handleUpdate(Map<String, dynamic> event) {
    final String? type = event['@type'] as String?;
    if (type == 'updateAuthorizationState') {
      final Map<String, dynamic>? state =
          event['authorization_state'] as Map<String, dynamic>?;
      if (state != null) {
        _applyAuthorizationState(state);
      }
    }
  }

  Future<void> _refreshAuthState() async {
    final Map<String, dynamic> state = await _sendSync(<String, dynamic>{
      '@type': 'getAuthorizationState',
    });
    _applyAuthorizationState(state);
  }

  void _applyAuthorizationState(Map<String, dynamic> state) {
    final String type = state['@type'] as String? ?? '';

    switch (type) {
      case 'authorizationStateReady':
        _authState = AuthState(
          stage: AuthStage.authorized,
          phoneNumber: _cachedPhoneNumber,
        );
        unawaited(_refreshAccountCache());
        break;
      case 'authorizationStateWaitCode':
        _authState = AuthState(
          stage: AuthStage.awaitingCode,
          phoneNumber: _cachedPhoneNumber,
        );
        break;
      case 'authorizationStateWaitPassword':
        _authState = AuthState(
          stage: AuthStage.awaitingPassword,
          phoneNumber: _cachedPhoneNumber,
        );
        break;
      case 'authorizationStateWaitPhoneNumber':
      case 'authorizationStateClosed':
      case 'authorizationStateClosing':
      case 'authorizationStateLoggingOut':
        _authState = const AuthState(stage: AuthStage.loggedOut);
        break;
      default:
        _authState = AuthState(
          stage: AuthStage.loggedOut,
          phoneNumber: _cachedPhoneNumber,
        );
        break;
    }
  }

  Future<void> _refreshAccountCache() async {
    if (!_authState.isAuthorized) {
      _savedMessagesChatId = null;
      _isPremium = null;
      return;
    }

    final Map<String, dynamic> me = await _sendSync(<String, dynamic>{
      '@type': 'getMe',
    });

    _isPremium = me['is_premium'] as bool? ?? false;

    final int userId = _asInt(me['id']);
    final Map<String, dynamic> selfChat = await _sendSync(<String, dynamic>{
      '@type': 'createPrivateChat',
      'user_id': userId,
      'force': false,
    });

    _savedMessagesChatId = _asInt(selfChat['id']);
  }

  Future<int> _resolveSavedMessagesChatId() async {
    final int? existing = _savedMessagesChatId;
    if (existing != null && existing > 0) {
      return existing;
    }

    await _refreshAccountCache();

    final int? refreshed = _savedMessagesChatId;
    if (refreshed == null || refreshed <= 0) {
      throw TelegramGatewayException(
        'self_chat_not_found',
        'Unable to resolve Saved Messages chat.',
      );
    }

    return refreshed;
  }

  Future<Map<String, dynamic>> _sendSync(Map<String, dynamic> payload) async {
    final td.Service? service = _service;
    if (service == null) {
      throw TelegramGatewayException(
        'tdlib_not_started',
        'TDLib service is not initialized.',
      );
    }

    try {
      return await service.sendSync(payload);
    } catch (error) {
      throw _mapError(error);
    }
  }

  TelegramGatewayException _mapError(Object error) {
    if (error is td.Error) {
      final String normalizedCode = _normalizeTdCode(error.code, error.message);
      final bool retryable =
          error.code == 429 ||
          error.code >= 500 ||
          error.message.contains('Timeout');
      return TelegramGatewayException(
        normalizedCode,
        error.message,
        retryable: retryable,
      );
    }

    return TelegramGatewayException(
      'tdlib_unknown',
      'Unexpected TDLib error: $error',
    );
  }

  String _normalizeTdCode(int code, String message) {
    if (code == 429) {
      return 'rate_limited';
    }
    if (message.contains('PHONE_CODE_INVALID')) {
      return 'invalid_code';
    }
    if (message.contains('PHONE_CODE_EXPIRED')) {
      return 'code_expired';
    }
    if (message.contains('PASSWORD_HASH_INVALID')) {
      return 'invalid_password';
    }
    if (message.contains('NETWORK')) {
      return 'network';
    }
    return 'tdlib_$code';
  }

  int _asInt(Object? value) {
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.toInt();
    }
    if (value is String) {
      return int.tryParse(value) ?? 0;
    }
    return 0;
  }

  TelegramSavedMessageDocument? _extractDocument({
    required int chatId,
    required Map<String, dynamic> message,
    required bool includeLegacy,
  }) {
    final Map<String, dynamic>? content =
        message['content'] as Map<String, dynamic>?;
    if (content == null) {
      return null;
    }
    if (content['@type'] != 'messageDocument') {
      return null;
    }

    final Map<String, dynamic>? documentContent =
        content['document'] as Map<String, dynamic>?;
    if (documentContent == null) {
      return null;
    }

    final String? captionText = ((content['caption'] as Map<String, dynamic>?)?['text']
            as String?)
        ?.trim();
    final MediaFingerprint? fingerprint = parseBackupCaption(captionText);
    if (fingerprint == null && !includeLegacy) {
      return null;
    }

    final String fileName =
        (documentContent['file_name'] as String? ?? '').trim();
    if (fingerprint == null && fileName.isEmpty) {
      return null;
    }

    final String mimeType =
        (documentContent['mime_type'] as String? ?? '').toLowerCase();
    final MediaType mediaType = fingerprint?.mediaType ??
        (mimeType.startsWith('video/') ? MediaType.video : MediaType.photo);

    final Map<String, dynamic>? fileMeta =
        documentContent['document'] as Map<String, dynamic>?;
    final int sizeBytes = _asInt(fileMeta?['size']);
    final int fallbackSize = _asInt(documentContent['size']);
    final int parsedSizeBytes = sizeBytes > 0 ? sizeBytes : fallbackSize;
    if (fingerprint == null && parsedSizeBytes <= 0) {
      return null;
    }

    final int messageId = _asInt(message['id']);
    if (messageId <= 0) {
      return null;
    }

    return TelegramSavedMessageDocument(
      remoteChatId: chatId,
      remoteMessageId: messageId,
      fileName: fileName,
      sizeBytes: parsedSizeBytes > 0 ? parsedSizeBytes : fingerprint!.sizeBytes,
      mediaType: mediaType,
      fingerprint: fingerprint,
    );
  }
}

class InMemoryTelegramGateway implements TelegramClientGateway {
  InMemoryTelegramGateway();

  AuthState _state = const AuthState(stage: AuthStage.loggedOut);
  bool _isPremium = false;

  @override
  Future<AuthState> startLogin(String phoneNumber) async {
    _state = AuthState(stage: AuthStage.awaitingCode, phoneNumber: phoneNumber);
    return _state;
  }

  @override
  Future<void> submitCode(String code) async {
    if (_state.stage != AuthStage.awaitingCode) {
      throw TelegramGatewayException(
        'invalid_state',
        'Not waiting for a verification code.',
      );
    }

    if (code == '00000') {
      _state = AuthState(
        stage: AuthStage.awaitingPassword,
        phoneNumber: _state.phoneNumber,
      );
      return;
    }

    if (code.length < 4) {
      throw TelegramGatewayException('invalid_code', 'Code is too short.');
    }

    _state = AuthState(
      stage: AuthStage.authorized,
      phoneNumber: _state.phoneNumber,
    );
  }

  @override
  Future<void> submitPassword(String password) async {
    if (_state.stage != AuthStage.awaitingPassword) {
      throw TelegramGatewayException(
        'invalid_state',
        'Not waiting for account password.',
      );
    }
    if (password.isEmpty) {
      throw TelegramGatewayException(
        'invalid_password',
        'Password is required.',
      );
    }

    _state = AuthState(
      stage: AuthStage.authorized,
      phoneNumber: _state.phoneNumber,
    );
  }

  @override
  Future<void> logout() async {
    _state = const AuthState(stage: AuthStage.loggedOut);
  }

  @override
  Future<AuthState> getAuthState() async {
    return _state;
  }

  @override
  Future<bool?> isPremium() async {
    return _isPremium;
  }

  @override
  Future<List<TelegramSavedMessageDocument>> listSavedMessageDocuments({
    int limit = 1000,
    bool includeLegacy = true,
  }) async {
    return <TelegramSavedMessageDocument>[];
  }

  @override
  Future<TelegramUploadResult> uploadToSavedMessages({
    required String localPath,
    required MediaType mediaType,
    MediaFingerprint? fingerprint,
  }) async {
    if (!_state.isAuthorized) {
      throw TelegramGatewayException('unauthorized', 'Login required.');
    }

    await Future<void>.delayed(const Duration(milliseconds: 150));

    return TelegramUploadResult(
      remoteChatId: 1,
      remoteMessageId: DateTime.now().millisecondsSinceEpoch,
      fileId: '$mediaType:$localPath',
    );
  }

  set isPremiumValue(bool value) {
    _isPremium = value;
  }
}
