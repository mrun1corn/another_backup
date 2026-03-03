import 'dart:typed_data';

import '../../domain/models.dart';
import '../../telegram/telegram_gateway.dart';
import 'cloud_preview_cache.dart';

class CloudRepository {
  CloudRepository(this._gateway, {CloudPreviewCache? cache})
    : _cache = cache ?? CloudPreviewCache();

  final TelegramClientGateway _gateway;
  final CloudPreviewCache _cache;

  Future<List<TelegramSavedMessageDocument>> listItems({
    int limit = 1000,
    bool includeLegacy = true,
  }) {
    return _gateway.listSavedMessageDocuments(
      limit: limit,
      includeLegacy: includeLegacy,
    );
  }

  Future<Uint8List?> fetchPreview(TelegramSavedMessageDocument doc) async {
    final cached = await _cache.get(doc);
    if (cached != null) {
      return cached.readAsBytes();
    }

    final String path = await _gateway.downloadSavedMessageDocument(
      chatId: doc.remoteChatId,
      messageId: doc.remoteMessageId,
      fileNameHint: doc.fileName,
    );
    final cachedFile = await _cache.put(doc, path);
    return cachedFile.readAsBytes();
  }

  Future<void> deleteItem(TelegramSavedMessageDocument doc) {
    return _gateway.deleteSavedMessageDocument(
      chatId: doc.remoteChatId,
      messageId: doc.remoteMessageId,
    );
  }
}
