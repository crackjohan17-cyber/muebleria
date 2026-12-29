import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'config.dart';
import 'screens.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: supabaseUrl, anonKey: supabaseKey);
  runApp(const App());
}

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Mueblería',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: wood)
              .copyWith(primary: wood, onPrimary: Colors.white, surface: beige, onSurface: ink),
          scaffoldBackgroundColor: beige,
          textTheme: const TextTheme(
              bodyLarge: TextStyle(fontSize: 20), bodyMedium: TextStyle(fontSize: 18)),
          inputDecorationTheme: const InputDecorationTheme(
              filled: true, fillColor: Colors.white, border: OutlineInputBorder()),
          filledButtonTheme: FilledButtonThemeData(
              style: FilledButton.styleFrom(
                  minimumSize: const Size(120, 64),
                  textStyle: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold))),
        ),
        home: StreamBuilder<AuthState>(
          stream: db.auth.onAuthStateChange,
          builder: (context, _) =>
              db.auth.currentSession == null ? const Login() : const Shell(),
        ),
      );
}
