
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'firebase_options.dart';
import 'Screens/home.page.dart';
import 'Screens/login.page.dart';
import 'Screens/register.page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  // Récupérer la session Firebase au démarrage
  final user =
      await FirebaseAuth.instance.authStateChanges().first;

  runApp(MyApp(isLoggedIn: user != null));
}

class MyApp extends StatelessWidget {
  final bool isLoggedIn;

  const MyApp({
    super.key,
    required this.isLoggedIn,
  });

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,

      initialRoute: isLoggedIn ? '/home' : '/login',

      routes: {
        '/login': (context) => LoginPage(),
        '/register': (context) => Registerpage(),
        '/home': (context) => const AuthGuard(
          child: HomePage(),
        ),
      },
    );
  }
}

// Protection des pages privées
class AuthGuard extends StatelessWidget {
  final Widget child;

  const AuthGuard({
    super.key,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      initialData: FirebaseAuth.instance.currentUser,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return LoginPage();
        }

        if (snapshot.data == null) {
          return LoginPage();
        }

        return child;
      },
    );
  }
}
