import 'package:flutter_dotenv/flutter_dotenv.dart';

class AppConfig {
  const AppConfig({
    required this.telegramApiId,
    required this.telegramApiHash,
    required this.useDemoTelegramGateway,
  });

  factory AppConfig.fromEnvironment() {
    final String apiIdSource =
        dotenv.env['TELEGRAM_API_ID'] ??
        const String.fromEnvironment('TELEGRAM_API_ID', defaultValue: '0');

    final String apiHashSource =
        dotenv.env['TELEGRAM_API_HASH'] ??
        const String.fromEnvironment('TELEGRAM_API_HASH', defaultValue: '');

    final bool useDemoFromEnv = _parseBool(dotenv.env['USE_DEMO_TELEGRAM']);

    return AppConfig(
      telegramApiId: int.tryParse(apiIdSource) ?? 0,
      telegramApiHash: apiHashSource,
      useDemoTelegramGateway:
          useDemoFromEnv ||
          const bool.fromEnvironment('USE_DEMO_TELEGRAM', defaultValue: false),
    );
  }

  final int telegramApiId;
  final String telegramApiHash;
  final bool useDemoTelegramGateway;

  bool get hasTelegramCredentials =>
      telegramApiId > 0 && telegramApiHash.trim().isNotEmpty;
}

bool _parseBool(String? value) {
  if (value == null) {
    return false;
  }
  final String normalized = value.trim().toLowerCase();
  return normalized == '1' || normalized == 'true' || normalized == 'yes';
}
