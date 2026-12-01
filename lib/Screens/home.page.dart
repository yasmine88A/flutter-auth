
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  // Déconnexion Firebase
  Future<void> logout(BuildContext context) async {
    final navigator = Navigator.of(context);

    try {
      await FirebaseAuth.instance.signOut();

      if (!navigator.mounted) return;

      navigator.pushNamedAndRemoveUntil(
        '/login',
        (route) => false,
      );
    } catch (e) {
      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Logout failed. Please try again.'),
        ),
      );

      debugPrint('Logout error: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        backgroundColor: Colors.purple,
        title: const Text(
          "Home Page",
          style: TextStyle(
            color: Colors.white,
            fontSize: 30,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),

      drawer: Drawer(
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            const DrawerHeader(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Color.fromARGB(255, 110, 39, 176),
                    Color.fromARGB(255, 164, 81, 195),
                  ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CircleAvatar(
                    radius: 30,
                    backgroundImage: AssetImage(
                      'images/profile.jpg',
                    ),
                  ),
                  Text(
                    "Shruti Anwar",
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    "shruti.anwar@example.com",
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                    ),
                  ),
                ],
              ),
            ),

            ListTile(
              leading: const Icon(
                Icons.home,
                color: Color.fromARGB(255, 39, 139, 176),
              ),
              title: const Text("Covid tracker"),
              onTap: () {
                Navigator.pop(context);
              },
            ),

            const Divider(
              height: 12,
              color: Colors.purple,
            ),

            ListTile(
              leading: const Icon(
                Icons.chat,
                color: Color.fromARGB(255, 39, 139, 176),
              ),
              title: const Text("Chat"),
              onTap: () {
                Navigator.pop(context);
              },
            ),

            const Divider(
              height: 12,
              color: Colors.purple,
            ),

            ListTile(
              leading: const Icon(
                Icons.account_circle,
                color: Color.fromARGB(255, 39, 139, 176),
              ),
              title: const Text("Profile"),
              onTap: () {
                Navigator.pop(context);
              },
            ),

            const Divider(
              height: 12,
              color: Colors.purple,
            ),

            ListTile(
              leading: const Icon(
                Icons.settings,
                color: Color.fromARGB(255, 39, 139, 176),
              ),
              title: const Text("Settings"),
              onTap: () {
                Navigator.pop(context);
              },
            ),

            const Divider(
              height: 12,
              color: Colors.purple,
            ),

            // Déconnexion Firebase
            ListTile(
              leading: const Icon(
                Icons.logout,
                color: Color.fromARGB(255, 39, 139, 176),
              ),
              title: const Text("Logout"),
              onTap: () async {
                Navigator.pop(context);
                await logout(context);
              },
            ),

            const Divider(
              height: 12,
              color: Colors.purple,
            ),
          ],
        ),
      ),

      body: const Center(
        child: Text(
          "Welcome to the Home Page!",
          style: TextStyle(
            color: Colors.purple,
            fontSize: 30,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }
}
