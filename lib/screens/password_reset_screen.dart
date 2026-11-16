import 'package:flutter/material.dart';
import '../services/api_service.dart';
import '../widgets/brand_header.dart';
import '../config/brand.dart';
import 'password_reset_confirm_screen.dart';

class PasswordResetScreen extends StatefulWidget {
  const PasswordResetScreen({super.key});
  @override
  State<PasswordResetScreen> createState() => _PasswordResetScreenState();
}

class _PasswordResetScreenState extends State<PasswordResetScreen> {
  final emailCtrl = TextEditingController();
  bool _loading = false;

  @override
  void dispose() {
    emailCtrl.dispose();
    super.dispose();
  }

  void _resetPassword() async {
    final email = emailCtrl.text.trim();
    if (email.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Bitte geben Sie Ihre E-Mail-Adresse ein.')),
      );
      return;
    }

    setState(() => _loading = true);
    try {
      final infoMessage = await ApiService.requestPasswordReset(email);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(infoMessage)),
        );
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => PasswordResetConfirmScreen(email: email)),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e')),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SingleChildScrollView(
        child: Column(children: [
          const BrandHeader(title: "", showSubtitle: false),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Card(
              elevation: 3,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(children: [
                  const Text(
                    'Geben Sie hier die E-Mail Adresse ein, die Sie zur Anmeldung verwendet haben. Sie erhalten einen 6-stelligen Sicherheitscode per E-Mail.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 16),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(labelText: "Email"),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: _loading
                        ? const Center(child: CircularProgressIndicator())
                        : ElevatedButton(
                            onPressed: _resetPassword,
                            style: ElevatedButton.styleFrom(
                                backgroundColor: Brand.primary),
                            child: const Text(
                              'Sicherheitscode anfordern',
                              style: TextStyle(color: Colors.black87),
                            ),
                          ),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text(
                      'Zurück zum Login',
                      style: TextStyle(color: Colors.black87),
                    ),
                  )
                ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
