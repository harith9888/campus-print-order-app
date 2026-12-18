import 'package:flutter/material.dart';

import 'admin_orders_page.dart';
import 'database_helper.dart';
import 'print_order_page.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _database = DatabaseHelper();

  bool _checking = false;

  Future<void> login() async {
    if (_checking) return;

    final username = _usernameController.text.trim();
    final password = _passwordController.text;

    if (username.isEmpty || password.isEmpty) {
      showMessage('Please enter your username and password.');
      return;
    }

    setState(() => _checking = true);

    try {
      final db = await _database.openDB();
      final users = await db.rawQuery(
        'SELECT id FROM users WHERE username = ? AND password = ?',
        [username, password],
      );

      if (!mounted) return;

      if (users.isNotEmpty) {
        _passwordController.clear();
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (context) => PrintOrderPage(username: username),
          ),
        );
      } else {
        showMessage('Invalid username or password.');
      }
    } catch (_) {
      if (!mounted) return;
      showMessage('Could not check the account. Please try again.');
    } finally {
      if (mounted) {
        setState(() => _checking = false);
      }
    }
  }

  void showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Campus Print Order App')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text('Login', style: TextStyle(fontSize: 26)),
          const SizedBox(height: 20),
          TextField(
            controller: _usernameController,
            decoration: const InputDecoration(
              labelText: 'Username',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _passwordController,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Password',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: _checking ? null : login,
            child: Text(_checking ? 'Checking...' : 'Login'),
          ),
          TextButton(
            onPressed: () => Navigator.pushNamed(context, '/register'),
            child: const Text('Create Account'),
          ),
          TextButton(
            onPressed: _checking
                ? null
                : () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (context) => const AdminOrdersPage(),
                      ),
                    );
                  },
            child: const Text('Admin Login'),
          ),
        ],
      ),
    );
  }
}
