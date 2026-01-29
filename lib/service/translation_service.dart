import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter/material.dart';

class TranslationService extends ChangeNotifier {
  static final TranslationService _instance = TranslationService._internal();
  factory TranslationService() => _instance;
  TranslationService._internal();

  static const String _apiKey = "36146e9ab652cdf6012d";
  String _currentLanguage = 'en';

  // Cache to avoid repeated API calls
  final Map<String, Map<String, String>> _cache = {};

  String get currentLanguage => _currentLanguage;

  // Initialize and load saved languagea
  Future<void> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    _currentLanguage = prefs.getString('languageCode') ?? 'en';
    notifyListeners();
  }

  // Change language
  Future<void> setLanguage(String languageCode) async {
    _currentLanguage = languageCode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('languageCode', languageCode);
    notifyListeners(); // This triggers all listeners to rebuild
  }

  // Translate any text dynamically
  Future<String> translate(String text) async {
    // If English, return as-is
    if (_currentLanguage == 'en') {
      return text;
    }

    // Check cache first
    if (_cache.containsKey(_currentLanguage) &&
        _cache[_currentLanguage]!.containsKey(text)) {
      return _cache[_currentLanguage]![text]!;
    }

    // Translate using API
    try {
      String targetLang = _getMyMemoryLanguageCode(_currentLanguage);
      final url = Uri.parse(
          "https://api.mymemory.translated.net/get?q=${Uri.encodeComponent(text)}&langpair=en-US|$targetLang&key=$_apiKey"
      );

      final response = await http.get(url);

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        String translatedText = data["responseData"]["translatedText"] ?? text;

        // Store in cache
        _cache.putIfAbsent(_currentLanguage, () => {});
        _cache[_currentLanguage]![text] = translatedText;

        return translatedText;
      }
    } catch (e) {
      print('Translation error: $e');
    }

    return text; // Return original if translation fails
  }

  // Translate synchronously (returns cached or original)
  String translateSync(String text) {
    if (_currentLanguage == 'en') return text;

    if (_cache.containsKey(_currentLanguage) &&
        _cache[_currentLanguage]!.containsKey(text)) {
      return _cache[_currentLanguage]![text]!;
    }

    return text;
  }

  // Convert language codes
  String _getMyMemoryLanguageCode(String languageCode) {
    switch (languageCode) {
      case 'hi':
        return 'hi-IN';
      case 'kn':
        return 'kn-IN';
      default:
        return 'en-US';
    }
  }

  // Clear cache
  void clearCache() {
    _cache.clear();
  }
}
