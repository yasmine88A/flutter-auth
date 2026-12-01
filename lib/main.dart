
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'Screens/ai_chat.page.dart';
import 'Screens/home.page.dart';
import 'Screens/login.page.dart';
import 'Screens/register.page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Supabase.initialize(
    url: 'https://fihdfjxjshawdvmntrxj.supabase.co',
    publishableKey: 'sb_publishable_DgHY3RLOYon5I6jXhkYmzg_vlv_dpcL',
  );

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    // Récupérer la session actuelle
    final session =
        Supabase.instance.client.auth.currentSession;

    return MaterialApp(
      debugShowCheckedModeBanner: false,

      // Choisir la page selon la session
      initialRoute: session != null ? '/home' : '/login',

      routes: {
        '/login': (context) => LoginPage(),

        '/register': (context) => Registerpage(),

        '/home': (context) => const AuthGuard(
          child: HomePage(),
        ),

        '/ai-chat': (context) => const AuthGuard(
          child: AIChatPage(),
        ),
      },
    );
  }
}

// Protection des pages nécessitant une authentification
class AuthGuard extends StatelessWidget {
  final Widget child;

  const AuthGuard({
    super.key,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final auth = Supabase.instance.client.auth;

    return StreamBuilder<AuthState>(
      stream: auth.onAuthStateChange,
      builder: (context, snapshot) {
        final session = auth.currentSession;

        // Vérifier que la session existe et n'est pas expirée
        if (session == null || session.isExpired) {
          return LoginPage();
        }

        return child;
      },
    );
  }
}
