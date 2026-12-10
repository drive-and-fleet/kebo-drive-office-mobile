import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'auth/session.dart';
import 'config/app_config.dart';
import 'ui/screens/login_screen.dart';
import 'ui/screens/shell.dart';
import 'ui/theme.dart';

class OfficeApp extends StatelessWidget {
  const OfficeApp({super.key, required this.session});
  final Session session;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) => MaterialApp(
        title: 'FF Iroda',
        debugShowCheckedModeBanner: false,
        theme: buildAppTheme(),
        locale: const Locale('hu'),
        supportedLocales: const [Locale('hu')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        // A képernyőn látható szöveg (rendszám, megrendelés-azonosító, cím…) kijelölhető és
        // másolható. A teszt változatban a jobb felső sarokban „TESZT” szalag.
        builder: (context, child) {
          final selectable = SelectionArea(child: child ?? const SizedBox.shrink());
          return AppConfig.isTeszt ? Banner(message: 'TESZT', location: BannerLocation.topEnd, child: selectable) : selectable;
        },
        home: session.isSignedIn ? Shell(key: const ValueKey('shell'), session: session) : LoginScreen(session: session),
      ),
    );
  }
}
