import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:disaster_management/widgets/translated_text.dart';
import 'package:disaster_management/service/translation_service.dart';
import '../../model/ml _model.dart';
import '../../service/ml_service.dart' hide MLPredictionException;

class NewIncidentReportScreen extends StatefulWidget {
  const NewIncidentReportScreen({super.key});

  @override
  State<NewIncidentReportScreen> createState() =>
      _NewIncidentReportScreenState();
}

class _NewIncidentReportScreenState extends State<NewIncidentReportScreen> {
  final _formKey = GlobalKey<FormState>();
  final _descriptionController = TextEditingController();
  final _locationController = TextEditingController();
  final _contactController = TextEditingController();
  final _translationService = TranslationService();
  final _mlService = MLPredictionService();

  String _selectedCategory = 'Fire';
  String _selectedSeverity = 'Medium';
  Position? _currentPosition;
  bool _isLoadingLocation = false;
  bool _isSubmitting = false;

  final List<Map<String, dynamic>> _categories = [
    {'name': 'Fire', 'icon': Icons.local_fire_department, 'color': Colors.red},
    {'name': 'Flood', 'icon': Icons.water_damage, 'color': Colors.blue},
    {'name': 'Medical', 'icon': Icons.favorite, 'color': Colors.green},
    {'name': 'Earthquake', 'icon': Icons.landscape, 'color': Colors.brown},
    {'name': 'Accident', 'icon': Icons.car_crash, 'color': Colors.orange},
    {'name': 'Other', 'icon': Icons.more_horiz, 'color': Colors.grey},
  ];

  final List<String> _severityLevels = ['Low', 'Medium', 'High'];

  @override
  void dispose() {
    _descriptionController.dispose();
    _locationController.dispose();
    _contactController.dispose();
    super.dispose();
  }

  /// Get Current GPS Location
  Future<void> _getCurrentLocation() async {
    setState(() => _isLoadingLocation = true);
    try {
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Location permission is required'),
              backgroundColor: Colors.orange,
            ),
          );
        }
        setState(() => _isLoadingLocation = false);
        return;
      }

      Position position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );

      setState(() {
        _currentPosition = position;
        _locationController.text =
        '${position.latitude.toStringAsFixed(6)}, ${position.longitude.toStringAsFixed(6)}';
        _isLoadingLocation = false;
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: TranslatedText('Location acquired successfully!'),
            backgroundColor: Colors.green,
            duration: Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      setState(() => _isLoadingLocation = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: TranslatedText('Error: ${e.toString()}'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  /// Submit new incident report + call ML + update Firestore
  Future<void> _submitReport() async {
    if (!_formKey.currentState!.validate()) return;
    if (_locationController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: TranslatedText('Please provide location information'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      final description = _descriptionController.text.trim();
      final category = _selectedCategory;
      final userSeverity = _selectedSeverity;
      final location = _locationController.text.trim();
      final contact = _contactController.text.trim();
      final latitude = _currentPosition?.latitude;
      final longitude = _currentPosition?.longitude;

      print('🚀 Submitting incident report...');
      print('📝 Description: $description');
      print('🔥 Category: $category');
      print('⚠️ User Severity: $userSeverity');
      print('📍 Location: $location');
      print('📞 Contact: ${contact.isNotEmpty ? contact : 'Not provided'}');
      print('🌍 GPS: ${latitude != null ? '$latitude, $longitude' : 'Not available'}');

      // STEP 1: Save basic data first
      print('\n💾 Step 1: Saving user data to Firebase...');
      final docRef = await FirebaseFirestore.instance
          .collection('new_incidents')
          .add({
        'user_severity': userSeverity,
        'contact': contact.isEmpty ? null : contact,
        'latitude': latitude,
        'longitude': longitude,
        'timestamp': FieldValue.serverTimestamp(),
        'status': 'pending',
        'description': description,
        'category': category,
        'location': location,
        'severity_level': null,
        'severity_label': 'Processing...',
        'confidence': null,
        'priority_score': null,
        'color_code': null,
      });

      print('✅ User data saved with ID: ${docRef.id}');

      // STEP 2: Call ML model
      print('\n🤖 Step 2: Calling ML model...');
      Map<String, dynamic>? mlPrediction;
      try {
        mlPrediction = await _mlService.predictSeverity(
          description: description,
          disasterType: category.toLowerCase(),
          location: location,
        );

        print('✅ ML prediction successful!');
        print('   Severity Level: ${mlPrediction['severity_level']}');
        print('   Severity Label: ${mlPrediction['severity_label']}');
        print('   Priority Score: ${mlPrediction['priority_score']}');
        print('   Confidence: ${mlPrediction['confidence']}');
        print('   Color Code: ${mlPrediction['color_code']}');
      } on MLPredictionException catch (e) {
        print('⚠️ ML prediction failed: $e');
        mlPrediction = null;
      }

      // STEP 3: Update Firestore with ML results
      print('\n🔄 Step 3: Updating Firestore with ML results...');
      if (mlPrediction != null) {
        await docRef.update({
          'severity_level': mlPrediction['severity_level'] ?? 0,
          'severity_label': mlPrediction['severity_label'] ?? 'Unknown',
          'confidence': mlPrediction['confidence'] ?? 0.0,
          'priority_score': mlPrediction['priority_score'] ?? 0.0,
          'color_code': mlPrediction['color_code'] ?? '#0288D1',
        });
        print('✅ ML data merged successfully');
      } else {
        await docRef.update({
          'severity_level': 0,
          'severity_label': 'Pending ML Analysis',
          'confidence': 0.0,
          'priority_score': 0.0,
          'color_code': '#0288D1',
        });
        print('⚠️ ML failed — saved default values');
      }

      // STEP 4: Show user feedback
      if (mounted) {
        setState(() => _isSubmitting = false);

        final successMessage = mlPrediction != null
            ? '✅ Report Submitted & Analyzed!\nSeverity: ${mlPrediction['severity_label']}'
            : '✅ Report Submitted!\n⚠️ ML Analysis Pending';

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(successMessage),
            backgroundColor: mlPrediction != null ? Colors.green : Colors.orange,
            duration: const Duration(seconds: 3),
          ),
        );

        print('✅ Incident Report Complete — ID: ${docRef.id}');
        Navigator.pop(context, true);
      }
    } catch (e) {
      print('❌ Error submitting report: $e');
      setState(() => _isSubmitting = false);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: TranslatedText('Error: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  // ---------- UI BUILD ----------
  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF1A1D2E) : Colors.grey.shade50,
      appBar: AppBar(
        title: const TranslatedText(
          'New Incident Report',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: Colors.red.shade700,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: _isSubmitting ? null : () => Navigator.pop(context),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildLabel('1. Select Category', required: true),
              const SizedBox(height: 12),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  childAspectRatio: 1.5,
                ),
                itemCount: _categories.length,
                itemBuilder: (context, index) {
                  final category = _categories[index];
                  final isSelected = _selectedCategory == category['name'];

                  return GestureDetector(
                    onTap: _isSubmitting
                        ? null
                        : () => setState(() => _selectedCategory = category['name']),
                    child: Container(
                      decoration: BoxDecoration(
                        color: isSelected
                            ? (category['color'] as Color).withOpacity(0.1)
                            : (isDark
                            ? const Color(0xFF252B42)
                            : Colors.white),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: isSelected
                              ? (category['color'] as Color)
                              : (isDark
                              ? Colors.grey.shade800
                              : Colors.grey.shade300),
                          width: isSelected ? 2 : 1,
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            category['icon'],
                            size: 40,
                            color: isSelected
                                ? (category['color'] as Color)
                                : (isDark
                                ? Colors.grey.shade500
                                : Colors.grey.shade600),
                          ),
                          const SizedBox(height: 8),
                          TranslatedText(
                            category['name'],
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: isSelected
                                  ? (category['color'] as Color)
                                  : (isDark ? Colors.white : Colors.black87),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 24),

              _buildLabel('2. Set Severity', required: true),
              const SizedBox(height: 12),
              Row(
                children: _severityLevels.map((severity) {
                  final isSelected = _selectedSeverity == severity;
                  Color color = severity == 'Low'
                      ? Colors.green
                      : severity == 'Medium'
                      ? Colors.orange
                      : Colors.red;

                  return Expanded(
                    child: GestureDetector(
                      onTap: _isSubmitting
                          ? null
                          : () => setState(() => _selectedSeverity = severity),
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? color
                              : (isDark
                              ? const Color(0xFF252B42)
                              : Colors.white),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isSelected
                                ? color
                                : (isDark
                                ? Colors.grey.shade800
                                : Colors.grey.shade300),
                          ),
                        ),
                        child: Center(
                          child: TranslatedText(
                            severity,
                            style: TextStyle(
                              color: isSelected
                                  ? Colors.white
                                  : (isDark
                                  ? Colors.white
                                  : Colors.black87),
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 24),

              _buildLabel('3. Description', required: true),
              const SizedBox(height: 8),
              TextFormField(
                controller: _descriptionController,
                enabled: !_isSubmitting,
                maxLines: 4,
                validator: (v) =>
                v == null || v.trim().length < 10
                    ? 'Please provide a longer description'
                    : null,
                decoration: _inputDecoration(
                    'Describe the situation in detail...', isDark),
              ),
              const SizedBox(height: 20),

              _buildLabel('4. Location', required: true),
              const SizedBox(height: 8),
              ElevatedButton.icon(
                onPressed:
                _isLoadingLocation || _isSubmitting ? null : _getCurrentLocation,
                icon: _isLoadingLocation
                    ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 2,
                    ))
                    : const Icon(Icons.my_location),
                label: TranslatedText(
                    _isLoadingLocation ? 'Getting Location...' : 'Get Current Location'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.red.shade700,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _locationController,
                validator: (v) =>
                v == null || v.trim().isEmpty ? 'Please enter location' : null,
                decoration: _inputDecoration(
                    'Enter address or coordinates', isDark),
              ),
              const SizedBox(height: 20),

              _buildLabel('5. Contact (Optional)'),
              const SizedBox(height: 8),
              TextFormField(
                controller: _contactController,
                keyboardType: TextInputType.phone,
                decoration:
                _inputDecoration('Enter phone number', isDark),
              ),
              const SizedBox(height: 30),

              SizedBox(
                width: double.infinity,
                height: 56,
                child: ElevatedButton(
                  onPressed: _isSubmitting ? null : _submitReport,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.red.shade700,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: _isSubmitting
                      ? const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      ),
                      SizedBox(width: 12),
                      TranslatedText('Analyzing & Submitting...')
                    ],
                  )
                      : const TranslatedText('Submit Report',
                      style: TextStyle(
                          fontSize: 18, fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  InputDecoration _inputDecoration(String hint, bool isDark) {
    return InputDecoration(
      hintText: hint,
      filled: true,
      fillColor: isDark ? const Color(0xFF252B42) : Colors.white,
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
    );
  }

  Widget _buildLabel(String text, {bool required = false}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Row(
      children: [
        TranslatedText(
          text,
          style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.white : Colors.black87),
        ),
        if (required)
          const TranslatedText(' *', style: TextStyle(color: Colors.red, fontSize: 16)),
      ],
    );
  }
}
