import 'package:flutter/material.dart';
import 'package:disaster_management/service/translation_service.dart';

class TranslatedTextFormField extends StatefulWidget {
  final TextEditingController controller;
  final String labelText;
  final Widget? prefixIcon;
  final Widget? suffixIcon;
  final bool obscureText;
  final TextInputType? keyboardType;
  final TextCapitalization textCapitalization;
  final String? Function(String?)? validator;

  const TranslatedTextFormField({
    super.key,
    required this.controller,
    required this.labelText,
    this.prefixIcon,
    this.suffixIcon,
    this.obscureText = false,
    this.keyboardType,
    this.textCapitalization = TextCapitalization.none,
    this.validator,
  });

  @override
  State<TranslatedTextFormField> createState() => _TranslatedTextFormFieldState();
}

class _TranslatedTextFormFieldState extends State<TranslatedTextFormField> {
  final _translationService = TranslationService();
  String _translatedLabel = '';
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadTranslation();
  }

  @override
  void didUpdateWidget(TranslatedTextFormField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.labelText != widget.labelText) {
      _loadTranslation();
    }
  }

  Future<void> _loadTranslation() async {
    setState(() => _isLoading = true);

    final translated = await _translationService.translate(widget.labelText);

    if (mounted) {
      setState(() {
        _translatedLabel = translated;
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: widget.controller,
      obscureText: widget.obscureText,
      keyboardType: widget.keyboardType,
      textCapitalization: widget.textCapitalization,
      decoration: InputDecoration(
        labelText: _isLoading ? widget.labelText : _translatedLabel,
        prefixIcon: widget.prefixIcon,
        suffixIcon: widget.suffixIcon,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.grey.shade300),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Colors.redAccent, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Colors.red, width: 1),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Colors.red, width: 2),
        ),
      ),
      validator: widget.validator,
    );
  }
}
