import 'package:flutter/material.dart';
import '../services/api_service.dart';
import '../utils/app_feedback.dart';
import '../config/brand.dart';
import '../widgets/brand_header.dart';
import '../widgets/feedback_widgets.dart';
import 'login_screen.dart';

class PasswordResetConfirmScreen extends StatefulWidget {
  final String email;
  const PasswordResetConfirmScreen({super.key, required this.email});

  @override
  State<PasswordResetConfirmScreen> createState() => _PasswordResetConfirmScreenState();
}

class _PasswordResetConfirmScreenState extends State<PasswordResetConfirmScreen> {
  final _formKey = GlobalKey<FormState>();
  final _codeCtrl = TextEditingController();
  final _pwCtrl = TextEditingController();
  late final TextEditingController emailCtrl;
  bool _loading = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    emailCtrl = TextEditingController(text: widget.email);
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    _pwCtrl.dispose();
    emailCtrl.dispose();
    super.dispose();
  }

  void _clearError() {
    if (_errorMessage != null) {
      setState(() => _errorMessage = null);
    }
  }

  Future<void> _submit() async {
    _clearError();
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() => _loading = true);
    try {
      await ApiService.confirmPasswordReset(
        emailCtrl.text.trim(),
        _codeCtrl.text.trim(),
        _pwCtrl.text,
      );
      if (mounted) {
        AppFeedback.showSuccess(context, 'Passwort erfolgreich geändert.');
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (_) => const LoginScreen()),
          (route) => false,
        );
      }
    } catch (e, st) {
      if (mounted) {
        setState(() {
          _errorMessage = AppFeedback.formatError(
            e,
            stackTrace: st,
            contextLabel: 'PasswordResetConfirm',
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
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 40),
              child: Card(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      children: [
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: emailCtrl,
                          keyboardType: TextInputType.emailAddress,
                          onChanged: (_) => _clearError(),
                          decoration: const InputDecoration(labelText: "Aktuelle E-Mail Adresse"),
                          validator: (v) {
                            final trimmed = v?.trim() ?? '';
                            if (trimmed.isEmpty) return 'Bitte E-Mail eingeben.';
                            if (!trimmed.contains('@')) return 'Ungültige E-Mail-Adresse.';
                            return null;
                          },
                        ),
                        const SizedBox(height: 10),
                        TextFormField(
                          controller: _codeCtrl,
                          keyboardType: TextInputType.number,
                          maxLength: 6,
                          onChanged: (_) => _clearError(),
                          decoration: const InputDecoration(
                            labelText: "6-stelliger Sicherheitscode (aus E-Mail)",
                            counterText: "",
                          ),
                          validator: (v) {
                            final trimmed = v?.trim() ?? '';
                            if (trimmed.length != 6) {
                              return 'Bitte den 6-stelligen Code eingeben.';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 10),
                        TextFormField(
                          controller: _pwCtrl,
                          onChanged: (_) => _clearError(),
                          decoration: const InputDecoration(labelText: "Neues Passwort"),
                          obscureText: true,
                          validator: (v) {
                            if (v == null || v.isEmpty) return 'Bitte neues Passwort eingeben.';
                            if (v.length < 6) return 'Mindestens 6 Zeichen erforderlich.';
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
                        const SizedBox(height: 20),
                        SizedBox(
                          width: double.infinity,
                          child: _loading
                              ? const Center(child: CircularProgressIndicator())
                              : ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Brand.primary,
                                    foregroundColor: Colors.white,
                                    minimumSize: const Size.fromHeight(44),
                                  ),
                                  onPressed: _submit,
                                  child: const Text("Passwort ändern"),
                                ),
                        ),
                        TextButton(
                          onPressed: () => Navigator.pushAndRemoveUntil(
                            context,
                            MaterialPageRoute(builder: (_) => const LoginScreen()),
                            (route) => false,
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
