import 'package:flutter/material.dart';
import '../services/api_service.dart';
import '../utils/app_feedback.dart';
import '../widgets/brand_header.dart';
import '../widgets/feedback_widgets.dart';
import '../config/brand.dart';
import 'password_reset_confirm_screen.dart';

class PasswordResetScreen extends StatefulWidget {
  const PasswordResetScreen({super.key});
  @override
  State<PasswordResetScreen> createState() => _PasswordResetScreenState();
}

class _PasswordResetScreenState extends State<PasswordResetScreen> {
  final _formKey = GlobalKey<FormState>();
  final emailCtrl = TextEditingController();
  bool _loading = false;
  String? _errorMessage;

  @override
  void dispose() {
    emailCtrl.dispose();
    super.dispose();
  }

  void _clearError() {
    if (_errorMessage != null) {
      setState(() => _errorMessage = null);
    }
  }

  Future<void> _resetPassword() async {
    _clearError();
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final email = emailCtrl.text.trim();
    setState(() => _loading = true);
    try {
      final infoMessage = await ApiService.requestPasswordReset(email);
      if (mounted) {
        AppFeedback.showSuccess(context, infoMessage);
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => PasswordResetConfirmScreen(email: email)),
        );
      }
    } catch (e, st) {
      if (mounted) {
        setState(() {
          _errorMessage = AppFeedback.formatError(
            e,
            stackTrace: st,
            contextLabel: 'PasswordReset',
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
                        const Text(
                          'Geben Sie hier die E-Mail Adresse ein, die Sie zur Anmeldung verwendet haben. \n\nSie erhalten einen 6-stelligen Sicherheitscode per E-Mail.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 16),
                        ),
                        const SizedBox(height: 16),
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
                                  onPressed: _resetPassword,
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Brand.primary,
                                    foregroundColor: Colors.white,
                                    minimumSize: const Size.fromHeight(44),
                                  ),
                                  child: const Text('Sicherheitscode anfordern'),
                                ),
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: () => Navigator.pop(context),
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
