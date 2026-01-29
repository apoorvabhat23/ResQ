class MLPrediction {
  final String disasterType;
  final String description;
  final String location;
  final int severityLevel;
  final String severityLabel;
  final double confidence;
  final double priorityScore;
  final String colorCode;
  final String timestamp;

  MLPrediction({
    required this.disasterType,
    required this.description,
    required this.location,
    required this.severityLevel,
    required this.severityLabel,
    required this.confidence,
    required this.priorityScore,
    required this.colorCode,
    required this.timestamp,
  });

  Map<String, dynamic> toMap() {
    return {
      'disaster_type': disasterType,
      'description': description,
      'location': location,
      'severity_level': severityLevel,
      'severity_label': severityLabel,
      'confidence': confidence,
      'priority_score': priorityScore,
      'color_code': colorCode,
      'timestamp': timestamp,
    };
  }

  @override
  String toString() {
    return 'MLPrediction(severity: $severityLevel, priority: $priorityScore, confidence: ${(confidence * 100).toStringAsFixed(1)}%)';
  }
}

class MLPredictionException implements Exception {
  final String message;
  final int? statusCode;
  final String? responseBody;

  MLPredictionException(
      this.message, {
        this.statusCode,
        this.responseBody,
      });

  @override
  String toString() {
    if (statusCode != null) {
      return 'MLPredictionException: $message (Status: $statusCode)\nResponse: $responseBody';
    }
    return 'MLPredictionException: $message';
  }
}
