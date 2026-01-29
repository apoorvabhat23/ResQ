import 'dart:convert';
import 'package:http/http.dart' as http;

import '../model/ml _model.dart';

class MLPredictionService {
  // Singleton pattern
  static final MLPredictionService _instance = MLPredictionService._internal();
  factory MLPredictionService() => _instance;
  MLPredictionService._internal();

  // ✅ Use correct base URL depending on environment
  static const String _baseUrl = "http://0.0.0.0:8000"; // Android emulator
  static const Duration _timeout = Duration(seconds: 30); // allow longer ML time

  /// Predict incident severity using the /predict/batch endpoint
  Future<Map<String, dynamic>> predictSeverity({
    required String description,
    required String disasterType,
    required String location,
  }) async {
    try {
      final url = Uri.parse('$_baseUrl/predict/batch');

      print('🔄 ML API Call (Batch): $url');
      print('📤 Request Body: {description: "$description", disaster_type: "$disasterType", location: "$location"}');

      // The FastAPI /predict/batch endpoint expects a "requests" list
      final requestBody = jsonEncode({
        "requests": [
          {
            "description": description,
            "disaster_type": disasterType,
            "location": location,
          }
        ]
      });

      final response = await http
          .post(
        url,
        headers: {
          'Content-Type': 'application/json',
          'accept': 'application/json',
        },
        body: requestBody,
      )
          .timeout(_timeout);

      print('📥 Response Status: ${response.statusCode}');

      if (response.statusCode != 200) {
        throw MLPredictionException(
          'API returned status ${response.statusCode}',
          statusCode: response.statusCode,
          responseBody: response.body,
        );
      }

      print('📥 Response Body: ${response.body}');
      final Map<String, dynamic> jsonResponse = jsonDecode(response.body);

      if (!jsonResponse.containsKey('results') ||
          jsonResponse['results'] == null ||
          (jsonResponse['results'] as List).isEmpty) {
        throw MLPredictionException('Invalid response structure: missing results[]');
      }

      // Extract the first result (your FastAPI returns a list under results)
      final result =
      Map<String, dynamic>.from(jsonResponse['results'][0] as Map);

      // Parse and validate
      final prediction = _parseAndValidate(result);

      print('✅ ML Prediction Success (Batch):');
      print('   Severity Level: ${prediction.severityLevel}');
      print('   Severity Label: ${prediction.severityLabel}');
      print('   Priority Score: ${prediction.priorityScore}');
      print('   Confidence: ${(prediction.confidence * 100).toStringAsFixed(1)}%');
      print('   Color Code: ${prediction.colorCode}');

      return prediction.toMap();
    } on MLPredictionException {
      rethrow;
    } catch (e) {
      print('❌ ML API Error: $e');
      throw MLPredictionException(
        'Failed to connect or parse ML service: ${e.toString()}',
      );
    }
  }

  /// Parse and validate ML API response
  MLPrediction _parseAndValidate(Map<String, dynamic> data) {
    return MLPrediction(
      disasterType: data['disaster_type']?.toString() ?? 'unknown',
      description: data['description']?.toString() ?? '',
      location: data['location']?.toString() ?? '',
      severityLevel: _parseInt(data['severity_level']),
      severityLabel: data['severity_label']?.toString() ?? 'Unknown',
      confidence: _parseDouble(data['confidence']),
      priorityScore: _parseDouble(data['priority_score']),
      colorCode: data['color_code']?.toString() ?? _getDefaultColor(0),
      timestamp: data['timestamp']?.toString() ?? DateTime.now().toIso8601String(),
    );
  }

  /// Safely parse integer
  int _parseInt(dynamic value) {
    if (value is int) return value;
    if (value is double) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }

  /// Safely parse double
  double _parseDouble(dynamic value) {
    if (value is double) return value;
    if (value is int) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? 0.0;
    return 0.0;
  }

  /// Get default color based on severity level
  String _getDefaultColor(int severityLevel) {
    switch (severityLevel) {
      case 4:
        return "#D32F2F"; // Critical - Red
      case 3:
        return "#F57C00"; // High - Orange
      case 2:
        return "#FBC02D"; // Moderate - Yellow
      case 1:
        return "#388E3C"; // Low - Green
      default:
        return "#0288D1"; // Unknown - Blue
    }
  }
}
