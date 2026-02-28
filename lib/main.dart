import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

import 'src/app.dart';
import 'src/bootstrap.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await dotenv.load(fileName: '.env');
  } catch (_) {
    // Keep app startup working when .env isn't bundled (e.g. CI/demo builds).
  }
  final AppServices services = await AppServices.create();
  runApp(BackupApp(services: services));
}
