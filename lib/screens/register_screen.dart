import 'package:flutter/material.dart';
import '../services/api_service.dart';
import '../utils/app_feedback.dart';
import '../widgets/brand_header.dart';
import '../widgets/feedback_widgets.dart';
import '../config/brand.dart';
import 'login_screen.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});
  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final emailCtrl = TextEditingController();
  final passwordCtrl = TextEditingController();
  final codeCtrl = TextEditingController();
  bool _loading = false;
  String? _errorMessage;

  @override
  void dispose() {
    emailCtrl.dispose();
    passwordCtrl.dispose();
    codeCtrl.dispose();
    super.dispose();
  }

  void _clearError() {
    if (_errorMessage != null) {
      setState(() => _errorMessage = null);
    }
  }

  Future<void> _register() async {
    _clearError();
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() => _loading = true);
    try {
      await ApiService.register(emailCtrl.text, passwordCtrl.text, codeCtrl.text);
      if (mounted) {
        AppFeedback.showSuccess(context, 'Registrierung erfolgreich.');
        Navigator.pop(context);
      }
    } catch (e, st) {
      if (mounted) {
        setState(() {
          _errorMessage = AppFeedback.formatError(
            e,
            stackTrace: st,
            contextLabel: 'Register',
          );
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SingleChildScrollView(
        child: Column(
          children: [
            const BrandHeader(title: "", showSubtitle: false),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Card(
                elevation: 3,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      children: [
                        TextFormField(
                          controller: emailCtrl,
                          keyboardType: TextInputType.emailAddress,
                          onChanged: (_) => _clearError(),
                          decoration: const InputDecoration(labelText: "Email"),
                          validator: (v) {
                            final trimmed = v?.trim() ?? '';
                            if (trimmed.isEmpty) return 'Bitte E-Mail eingeben.';
                            if (!trimmed.contains('@')) return 'Ungültige E-Mail-Adresse.';
                            return null;
                          },
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: passwordCtrl,
                          onChanged: (_) => _clearError(),
                          decoration: const InputDecoration(labelText: "Passwort"),
                          obscureText: true,
                          validator: (v) {
                            if (v == null || v.isEmpty) return 'Bitte Passwort eingeben.';
                            if (v.length < 6) return 'Mindestens 6 Zeichen erforderlich.';
                            return null;
                          },
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: codeCtrl,
                          onChanged: (_) => _clearError(),
                          decoration: const InputDecoration(labelText: "Registrierungs-Code"),
                          validator: (v) {
                            if (v == null || v.trim().isEmpty) {
                              return 'Bitte Registrierungs-Code eingeben.';
                            }
                            return null;
                          },
                        ),
                        if (_errorMessage != null) ...[
                          const SizedBox(height: 14),
                          InlineErrorBanner(
                            message: _errorMessage!,
                            onDismiss: _clearError,
                          ),
                        ],
                        const SizedBox(height: 18),
                        SizedBox(
                          width: double.infinity,
                          child: _loading
                              ? const Center(child: CircularProgressIndicator())
                              : ElevatedButton(
                                  onPressed: _register,
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Brand.primary,
                                    foregroundColor: Colors.white,
                                    minimumSize: const Size.fromHeight(44),
                                  ),
                                  child: const Text('Registrieren'),
                                ),
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: () => Navigator.pushReplacement(
                            context,
                            MaterialPageRoute(builder: (_) => const LoginScreen()),
                          ),
                          child: const Text(
                            'Zurück zum Login',
                            style: TextStyle(color: Colors.black87),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
