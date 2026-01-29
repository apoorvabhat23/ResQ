import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:disaster_management/widgets/translated_text.dart';
import 'package:url_launcher/url_launcher.dart';

class IncidentDetailScreen extends StatefulWidget {
  final Map<String, dynamic> incident;

  const IncidentDetailScreen({
    super.key,
    required this.incident,
  });

  @override
  State<IncidentDetailScreen> createState() => _IncidentDetailScreenState();
}

class _IncidentDetailScreenState extends State<IncidentDetailScreen> {
  Map<String, dynamic>? _userData;
  Map<String, dynamic>? _liveIncidentData;
  bool _isLoadingUser = true;

  @override
  void initState() {
    super.initState();
    _startListeningToIncident();
    _loadUserData();
  }

  void _startListeningToIncident() {
    final docId = widget.incident['id'];

    FirebaseFirestore.instance
        .collection('new_incidents')
        .doc(docId)
        .snapshots()
        .listen((snapshot) {
      if (snapshot.exists && mounted) {
        setState(() {
          _liveIncidentData = snapshot.data();
        });

        // Reload user data if userId changes
        if (_liveIncidentData?['userId'] != widget.incident['userId']) {
          _loadUserData();
        }
      }
    });
  }

  Future<void> _loadUserData() async {
    try {
      // Get userId from live data or initial data
      final userId = _liveIncidentData?['userId'] ?? widget.incident['userId'];

      print('📤 Loading user data for userId: $userId');

      if (userId != null && userId.toString().isNotEmpty) {
        final userDoc = await FirebaseFirestore.instance
            .collection('users')
            .doc(userId.toString())
            .get();

        if (userDoc.exists) {
          setState(() {
            _userData = userDoc.data();
            _isLoadingUser = false;
          });
          print('✅ User data loaded: ${_userData?['fullName']}');
        } else {
          print('⚠️ User document not found for userId: $userId');
          setState(() => _isLoadingUser = false);
        }
      } else {
        print('⚠️ No userId found in incident data');
        setState(() => _isLoadingUser = false);
      }
    } catch (e) {
      print('❌ Error loading user data: $e');
      setState(() => _isLoadingUser = false);
    }
  }

  Map<String, dynamic> get _currentIncident =>
      _liveIncidentData ?? widget.incident;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final incident = _currentIncident;

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF1A1D2E) : Colors.grey.shade50,
      appBar: AppBar(
        title: const TranslatedText(
          'Incident Details',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: Colors.red.shade700,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () {
              _loadUserData();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: TranslatedText('Refreshing data...'),
                  duration: Duration(seconds: 1),
                ),
              );
            },
          ),
        ],
      ),
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildStatusHeader(incident, isDark),
            _buildSeverityCard(incident, isDark),
            _buildDescriptionCard(incident, isDark),
            _buildLocationCard(incident, isDark),
            _buildReporterCard(incident, isDark),
            _buildTimelineCard(incident, isDark),
            _buildRawDataCard(incident, isDark), // Debug card
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusHeader(Map<String, dynamic> incident, bool isDark) {
    final status = incident['status'] ?? 'pending';
    final colorCode = incident['color_code'] ?? '#0288D1';

    Color statusColor;
    switch (status.toLowerCase()) {
      case 'resolved':
      case 'closed':
        statusColor = Colors.green;
        break;
      case 'responding':
      case 'in_progress':
        statusColor = Colors.amber;
        break;
      default:
        statusColor = Colors.blue;
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            _hexToColor(colorCode).withOpacity(0.8),
            _hexToColor(colorCode),
          ],
        ),
      ),
      child: Column(
        children: [
          Icon(
            _getDisasterIcon(incident['category'] ?? incident['disaster_type'] ?? ''),
            size: 60,
            color: Colors.white,
          ),
          const SizedBox(height: 12),
          TranslatedText(
            (incident['category'] ?? incident['disaster_type'] ?? 'UNKNOWN').toString().toUpperCase(),
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: statusColor,
              borderRadius: BorderRadius.circular(20),
            ),
            child: TranslatedText(
              status.toUpperCase(),
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSeverityCard(Map<String, dynamic> incident, bool isDark) {
    final userSeverity = incident['user_severity'] ?? 'Unknown';
    final mlSeverityLabel = incident['severity_label'] ?? 'Unknown';
    final priorityScore = incident['priority_score'] ?? 0.0;
    final confidence = incident['confidence'] ?? 0.0;

    return _buildCard(
      isDark: isDark,
      title: 'Severity Assessment',
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: _buildInfoBox(
                  icon: Icons.person,
                  label: 'User Assessment',
                  value: userSeverity.toString().toUpperCase(),
                  color: _getUserSeverityColor(userSeverity.toString()),
                  isDark: isDark,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildInfoBox(
                  icon: Icons.auto_awesome,
                  label: 'AI Assessment',
                  value: _getShortSeverityLabel(mlSeverityLabel.toString()),
                  color: _hexToColor(incident['color_code']?.toString() ?? '#0288D1'),
                  isDark: isDark,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _buildInfoBox(
                  icon: Icons.priority_high,
                  label: 'Priority Score',
                  value: (priorityScore is num ? priorityScore.toDouble() : 0.0).toStringAsFixed(1),
                  color: Colors.orange,
                  isDark: isDark,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildInfoBox(
                  icon: Icons.psychology,
                  label: 'AI Confidence',
                  value: '${((confidence is num ? confidence.toDouble() : 0.0) * 100).toStringAsFixed(0)}%',
                  color: Colors.purple,
                  isDark: isDark,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDescriptionCard(Map<String, dynamic> incident, bool isDark) {
    return _buildCard(
      isDark: isDark,
      title: 'Description',
      child: TranslatedText(
        incident['description']?.toString() ?? 'No description available',
        style: TextStyle(
          fontSize: 15,
          height: 1.5,
          color: isDark ? Colors.grey.shade300 : Colors.grey.shade800,
        ),
      ),
    );
  }

  Widget _buildLocationCard(Map<String, dynamic> incident, bool isDark) {
    final location = incident['location']?.toString() ?? 'Unknown location';
    final latitude = incident['latitude'];
    final longitude = incident['longitude'];
    final contact = incident['contact'];

    return _buildCard(
      isDark: isDark,
      title: 'Location Details',
      child: Column(
        children: [
          _buildDetailRow(
            icon: Icons.location_on,
            label: 'Address',
            value: location,
            isDark: isDark,
          ),
          if (latitude != null && longitude != null) ...[
            const SizedBox(height: 12),
            _buildDetailRow(
              icon: Icons.my_location,
              label: 'GPS Coordinates',
              value: '${(latitude is num ? latitude.toDouble() : 0.0).toStringAsFixed(6)}, ${(longitude is num ? longitude.toDouble() : 0.0).toStringAsFixed(6)}',
              isDark: isDark,
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () => _openMap(
                  latitude is num ? latitude.toDouble() : 0.0,
                  longitude is num ? longitude.toDouble() : 0.0,
                ),
                icon: const Icon(Icons.map, size: 18),
                label: const TranslatedText('Open in Google Maps'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.blue,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
          ],
          if (contact != null && contact.toString().isNotEmpty) ...[
            const SizedBox(height: 12),
            _buildDetailRow(
              icon: Icons.phone,
              label: 'Contact Number',
              value: contact.toString(),
              isDark: isDark,
              onTap: () => _makeCall(contact.toString()),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildReporterCard(Map<String, dynamic> incident, bool isDark) {
    if (_isLoadingUser) {
      return _buildCard(
        isDark: isDark,
        title: 'Reporter Information',
        child: const Center(
          child: Padding(
            padding: EdgeInsets.all(20.0),
            child: Column(
              children: [
                CircularProgressIndicator(),
                SizedBox(height: 12),
                Text('Loading reporter information...'),
              ],
            ),
          ),
        ),
      );
    }

    if (_userData == null) {
      return _buildCard(
        isDark: isDark,
        title: 'Reporter Information',
        child: Column(
          children: [
            Icon(
              Icons.person_off,
              size: 48,
              color: Colors.grey.shade400,
            ),
            const SizedBox(height: 12),
            Text(
              'Reporter information not available',
              style: TextStyle(
                color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'UserId: ${incident['userId'] ?? 'Not provided'}',
              style: TextStyle(
                fontSize: 12,
                color: isDark ? Colors.grey.shade500 : Colors.grey.shade600,
              ),
            ),
          ],
        ),
      );
    }

    return _buildCard(
      isDark: isDark,
      title: 'Reporter Information',
      child: Column(
        children: [
          CircleAvatar(
            radius: 40,
            backgroundColor: Colors.red.shade100,
            child: Text(
              (_userData?['fullName']?.toString() ?? 'U')[0].toUpperCase(),
              style: TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.bold,
                color: Colors.red.shade700,
              ),
            ),
          ),
          const SizedBox(height: 16),
          _buildDetailRow(
            icon: Icons.person_outline,
            label: 'Full Name',
            value: _userData?['fullName']?.toString() ?? 'Unknown',
            isDark: isDark,
          ),
          const SizedBox(height: 12),
          _buildDetailRow(
            icon: Icons.email_outlined,
            label: 'Email',
            value: _userData?['email']?.toString() ?? 'Not provided',
            isDark: isDark,
          ),
          if (_userData?['phone'] != null && _userData!['phone'].toString().isNotEmpty) ...[
            const SizedBox(height: 12),
            _buildDetailRow(
              icon: Icons.phone_outlined,
              label: 'Phone',
              value: _userData?['phone'].toString() ?? '',
              isDark: isDark,
              onTap: () => _makeCall(_userData?['phone'].toString() ?? ''),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTimelineCard(Map<String, dynamic> incident, bool isDark) {
    return _buildCard(
      isDark: isDark,
      title: 'Timeline',
      child: Column(
        children: [
          _buildDetailRow(
            icon: Icons.access_time,
            label: 'Reported At',
            value: _formatFullTimestamp(incident['timestamp']),
            isDark: isDark,
          ),
          const SizedBox(height: 12),
          _buildDetailRow(
            icon: Icons.category,
            label: 'Category',
            value: incident['category']?.toString() ?? 'Unknown',
            isDark: isDark,
          ),
        ],
      ),
    );
  }

  // Debug card to show all raw data
  Widget _buildRawDataCard(Map<String, dynamic> incident, bool isDark) {
    return _buildCard(
      isDark: isDark,
      title: 'All Incident Data (Debug)',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: incident.entries.map((entry) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 8.0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 2,
                  child: TranslatedText(
                    '${entry.key}:',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                      color: isDark ? Colors.grey.shade400 : Colors.grey.shade700,
                    ),
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: TranslatedText(
                    entry.value?.toString() ?? 'null',
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? Colors.white : Colors.black87,
                    ),
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildCard({
    required bool isDark,
    required String title,
    required Widget child,
  }) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF252B42) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: isDark
                ? Colors.black.withOpacity(0.3)
                : Colors.grey.withOpacity(0.1),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TranslatedText(
            title,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: isDark ? Colors.white : Colors.black87,
            ),
          ),
          const SizedBox(height: 16),
          child,
        ],
      ),
    );
  }

  Widget _buildInfoBox({
    required IconData icon,
    required String label,
    required String value,
    required Color color,
    required bool isDark,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color, width: 1),
      ),
      child: Column(
        children: [
          Icon(icon, color: color, size: 24),
          const SizedBox(height: 8),
          TranslatedText(
            label,
            style: TextStyle(
              fontSize: 11,
              color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          TranslatedText(
            value,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: color,
            ),
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildDetailRow({
    required IconData icon,
    required String label,
    required String value,
    required bool isDark,
    VoidCallback? onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isDark ? Colors.grey.shade800.withOpacity(0.3) : Colors.grey.shade50,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              icon,
              size: 20,
              color: Colors.red.shade700,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TranslatedText(
                    label,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    value,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: isDark ? Colors.white : Colors.black87,
                      decoration: onTap != null ? TextDecoration.underline : null,
                    ),
                  ),
                ],
              ),
            ),
            if (onTap != null)
              Icon(
                Icons.arrow_forward_ios,
                size: 16,
                color: Colors.red.shade700,
              ),
          ],
        ),
      ),
    );
  }

  IconData _getDisasterIcon(String type) {
    switch (type.toLowerCase()) {
      case 'fire':
        return Icons.local_fire_department;
      case 'medical':
        return Icons.medical_services;
      case 'flood':
        return Icons.water_damage;
      case 'earthquake':
        return Icons.landscape;
      case 'accident':
        return Icons.car_crash;
      default:
        return Icons.warning_amber_rounded;
    }
  }

  Color _getUserSeverityColor(String severity) {
    switch (severity.toLowerCase()) {
      case 'critical':
      case 'high':
        return Colors.red;
      case 'medium':
      case 'moderate':
        return Colors.orange;
      case 'low':
        return Colors.green;
      default:
        return Colors.grey;
    }
  }

  String _getShortSeverityLabel(String label) {
    if (label.contains('CRITICAL')) return 'CRITICAL';
    if (label.contains('HIGH')) return 'HIGH';
    if (label.contains('MODERATE')) return 'MODERATE';
    if (label.contains('LOW')) return 'LOW';
    return 'UNKNOWN';
  }

  String _formatFullTimestamp(dynamic timestamp) {
    try {
      if (timestamp == null) return 'Unknown';

      DateTime dateTime;
      if (timestamp is Timestamp) {
        dateTime = timestamp.toDate();
      } else if (timestamp is String) {
        dateTime = DateTime.parse(timestamp);
      } else {
        return 'Unknown';
      }

      return '${dateTime.day}/${dateTime.month}/${dateTime.year} at ${dateTime.hour}:${dateTime.minute.toString().padLeft(2, '0')}';
    } catch (e) {
      return 'Unknown';
    }
  }

  Color _hexToColor(String hex) {
    try {
      final sanitized = hex.replaceAll('#', '');
      final value = int.parse(sanitized, radix: 16);
      return Color(0xFF000000 | value);
    } catch (e) {
      return Colors.grey;
    }
  }

  Future<void> _openMap(double lat, double lng) async {
    final url = Uri.parse(
        'https://www.google.com/maps/search/?api=1&query=$lat,$lng');
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _makeCall(String phone) async {
    final url = Uri.parse('tel:$phone');
    if (await canLaunchUrl(url)) {
      await launchUrl(url);
    }
  }
}
