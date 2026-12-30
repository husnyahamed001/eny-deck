import 'package:flutter/material.dart';

import 'screens/deck_shell.dart';
import 'services/deck_connection.dart';
import 'theme/deck_themes.dart';
import 'widgets/deck_splash_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final conn = DeckConnectionService();
  await conn.init();
  runApp(EnyDeckApp(conn: conn));
}

class EnyDeckApp extends StatelessWidget {
  final DeckConnectionService conn;

  const EnyDeckApp({super.key, required this.conn});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: conn,
      builder: (context, _) {
        final palette = DeckPalette.of(conn.themeId);
        return MaterialApp(
          title: 'eNY Deck',
          debugShowCheckedModeBanner: false,
          theme: palette.toThemeData(),
          home: DeckSplashOverlay(
            conn: conn,
            child: DeckShell(conn: conn),
          ),
        );
      },
    );
  }
}
