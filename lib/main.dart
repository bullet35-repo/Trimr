import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'features/home/presentation/home_page.dart';

void main() {
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['RNNoise speech model'],
        await rootBundle.loadString('assets/audio/NOTICE.txt'));
    yield LicenseEntryWithLineBreaks([
      'GL Transitions'
    ], '${await rootBundle.loadString('assets/gl_transitions/LICENSE')}\n\n${await rootBundle.loadString('assets/gl_transitions/NOTICE.txt')}');
  });
  runApp(const TrimrApp());
}

class TrimrApp extends StatelessWidget {
  const TrimrApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Trimr',
        theme: ThemeData(
          useMaterial3: true,
          brightness: Brightness.dark,
          scaffoldBackgroundColor: const Color(0xff101114),
          colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xff66e2d5), brightness: Brightness.dark),
          appBarTheme: const AppBarTheme(
              backgroundColor: Color(0xff101114),
              surfaceTintColor: Colors.transparent),
          dividerColor: Colors.white12,
        ),
        home: const HomePage(),
      );
}
