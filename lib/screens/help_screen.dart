import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../services/api_service.dart';
import '../utils/app_feedback.dart';
import '../config/brand.dart';
import '../widgets/app_drawer.dart';
import '../widgets/feedback_widgets.dart';
import 'login_screen.dart';

class HelpScreen extends StatefulWidget {
  const HelpScreen({super.key});

  @override
  State<HelpScreen> createState() => _HelpScreenState();
}

class _HelpScreenState extends State<HelpScreen> {
  final _controller = TextEditingController();
  String? _selectedOs;
  File? _selectedImage;
  bool _sending = false;
  String? _errorMessage;

  final ImagePicker _picker = ImagePicker();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _clearError() {
    if (_errorMessage != null) {
      setState(() => _errorMessage = null);
    }
  }

  // Pick image function (constrained to stay within Backend v2's 5 MB upload limit)
  Future<void> _pickImage() async {
    final XFile? pickedFile = await _picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1920,
      maxHeight: 1920,
      imageQuality: 85,
    );
    if (pickedFile != null) {
      setState(() {
        _selectedImage = File(pickedFile.path);
        _errorMessage = null;
      });
    }
  }

  Future<void> _sendFeedback() async {
    final text = _controller.text.trim();
    final os = _selectedOs ?? 'Other';
    if (text.isEmpty) {
      setState(() {
        _errorMessage = 'Bitte beschreiben Sie das Problem oder Feedback kurz.';
      });
      return;
    }

    setState(() {
      _sending = true;
      _errorMessage = null;
    });

    try {
      await ApiService.postFeedback(os: os, message: text, imageFile: _selectedImage);
      if (mounted) {
        AppFeedback.showSuccess(context, 'Feedback gesendet – vielen Dank!');
        _controller.clear();
        setState(() {
          _selectedOs = null;
          _selectedImage = null;
        });
      }
    } on AuthException {
      if (mounted) {
        AppFeedback.showWarning(context, 'Sitzung abgelaufen. Bitte erneut anmelden.');
        Navigator.of(context).pushAndRemoveUntil(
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
            contextLabel: 'Feedback',
          );
        });
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      drawer: const AppDrawer(),
      appBar: AppBar(title: const Text('Hilfe & Feedback')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Melden Sie ein technisches Problem oder senden Sie uns Feedback. Alternativ können Sie uns auch eine E-Mail unter technik@aktivstall-hochbuch.de zukommen lassen.',
              style: TextStyle(color: Brand.primary, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: ValueKey(_selectedOs),
              initialValue: _selectedOs,
              decoration: const InputDecoration(border: OutlineInputBorder(), labelText: 'Betriebssystem'),
              items: const [
                DropdownMenuItem(value: 'Android', child: Text('Android')),
                DropdownMenuItem(value: 'iOS', child: Text('iOS')),
                DropdownMenuItem(value: 'Other', child: Text('Andere')),
              ],
              onChanged: (v) => setState(() => _selectedOs = v),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _controller,
              maxLines: 6,
              onChanged: (_) => _clearError(),
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                hintText: 'Bitte beschreiben Sie das Problem oder Feedback genauer.',
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                OutlinedButton.icon(
                  onPressed: _pickImage,
                  icon: const Icon(Icons.photo_library),
                  label: const Text('Screenshot anhängen'),
                ),
              ],
            ),
            if (_selectedImage != null) ...[
              const SizedBox(height: 8),
              Stack(
                alignment: Alignment.topRight,
                children: [
                  Container(
                    height: 100,
                    width: 100,
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.grey),
                      borderRadius: BorderRadius.circular(8),
                      image: DecorationImage(
                        image: FileImage(_selectedImage!),
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.cancel, color: Colors.red),
                    onPressed: () => setState(() => _selectedImage = null),
                  ),
                ],
              ),
            ],
            if (_errorMessage != null) ...[
              const SizedBox(height: 16),
              InlineErrorBanner(
                message: _errorMessage!,
                onDismiss: _clearError,
              ),
            ],
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Brand.primary,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(46),
                    ),
                    onPressed: _sending ? null : _sendFeedback,
                    icon: _sending
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.send),
                    label: const Text('Senden'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
