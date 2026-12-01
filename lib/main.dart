import 'package:flutter/material.dart';

import 'api/api_client.dart';
import 'app.dart';
import 'auth/session.dart';
import 'config/app_config.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final session = Session(ApiClient(AppConfig.adminApiBaseUrl));
  await session.restore();
  runApp(OfficeApp(session: session));
}
