import 'package:material_ui/material_ui.dart';

import 'screens/home_screen.dart';
import 'screens/style.dart';

void main() => runApp(const Sightway());

class Sightway extends StatelessWidget {
  const Sightway({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Sightway',
    debugShowCheckedModeBanner: false,
    locale: const Locale('en', 'US'),
    supportedLocales: const [Locale('en', 'US')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: sightwayTheme(),
    home: const Home(),
  );
}
