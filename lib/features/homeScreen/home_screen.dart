// home_screen.dart
import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:disaster_management/service/firebase_auth_service.dart';
import 'package:disaster_management/service/translation_service.dart';
import 'package:disaster_management/widgets/translated_text.dart';
import 'package:disaster_management/features/auth/login.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:gap/gap.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../model/ml _model.dart';
import '../../service/ml_service.dart';
import '../new_incident/incident_detail_screen.dart';
import '../new_incident/new_incident.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _authService = FirebaseAuthService();
  final _translationService = TranslationService();
  final _mlService = MLPredictionService();
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  User? _currentUser;
  String _userName = '';
  String _userEmail = '';

  final List<Map<String, dynamic>> _incidents = [];
  final Set<String> _incidentIds = {};

  StreamSubscription<QuerySnapshot>? _incidentsSub;

  final FlutterLocalNotificationsPlugin _localNotifications =
  FlutterLocalNotificationsPlugin();

  @override
  void initState() {
    super.initState();
    _initLocalNotifications();
    _loadUserData();
    _startListeningToIncidents();
    Future.delayed(const Duration(seconds: 1), () {
      if (mounted) {
        _testMLConnection();
      }
    });
  }

  @override
  void dispose() {
    _incidentsSub?.cancel();
    super.dispose();
  }

  // Initialize notifications
  Future<void> _initLocalNotifications() async {
    const AndroidInitializationSettings androidInit =
    AndroidInitializationSettings('@mipmap/ic_launcher');
    const DarwinInitializationSettings iosInit = DarwinInitializationSettings();
    const InitializationSettings initSettings =
    InitializationSettings(android: androidInit, iOS: iosInit);
    await _localNotifications.initialize(initSettings);
  }

  Future<void> _showLocalNotification({
    required String title,
    required String body,
  }) async {
    const AndroidNotificationDetails androidDetails =
    AndroidNotificationDetails(
      'resq_channel',
      'ResQ Alerts',
      channelDescription: 'Notifications for new incidents',
      importance: Importance.max,
      priority: Priority.high,
    );
    const NotificationDetails platformDetails =
    NotificationDetails(android: androidDetails);
    await _localNotifications.show(
      DateTime.now().millisecondsSinceEpoch ~/ 1000,
      title,
      body,
      platformDetails,
    );
  }

  // 🔧 Safe URL Launcher (fixes PlatformException)
  Future<void> _safeLaunchUrl(Uri url) async {
    try {
      await Future.delayed(const Duration(milliseconds: 200));
      if (!await canLaunchUrl(url)) {
        throw Exception('Cannot launch: $url');
      }
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('⚠️ Error launching: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _testMLConnection() async {
    try {
      print('🧪 Testing ML API connection...');
      await _mlService
          .predictSeverity(
        description: 'Connection test',
        disasterType: 'other',
        location: 'Test location',
      )
          .timeout(const Duration(seconds: 5),
          onTimeout: () => throw TimeoutException('Connection timeout'));
      print('✅ ML API is online');
    } catch (e) {
      print('⚠️ ML API issue: $e');
      _showMLOfflineWarning();
    }
  }

  void _showMLOfflineWarning() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('⚠️ ML Service offline. Using fallback values.'),
        backgroundColor: Colors.orange,
        duration: Duration(seconds: 3),
      ),
    );
  }

  Future<void> _loadUserData() async {
    _currentUser = _authService.currentUser;
    if (_currentUser != null) {
      final userData = await _authService.getUserData(_currentUser!.uid);
      setState(() {
        _userName = userData?['fullName'] ?? 'User';
        _userEmail = _currentUser?.email ?? '';
      });
    }
  }

  Future<void> _changeLanguage(String languageCode) async {
    await _translationService.setLanguage(languageCode);
    if (mounted) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Language changed successfully!'),
          backgroundColor: Colors.green,
        ),
      );
    }
  }

  Future<void> _logout() async {
    Navigator.pop(context);
    final shouldLogout = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const TranslatedText('Logout'),
        content: const TranslatedText('Are you sure you want to logout?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const TranslatedText('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const TranslatedText('Logout'),
          ),
        ],
      ),
    );
    if (shouldLogout == true) {
      await _authService.signOut();
      if (mounted) {
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (context) => const LoginScreen()),
              (route) => false,
        );
      }
    }
  }

  // 🔴 Firestore Listener
  void _startListeningToIncidents() {
    final coll = FirebaseFirestore.instance
        .collection('new_incidents')
        .orderBy('timestamp', descending: true);

    _incidentsSub = coll.snapshots().listen((snapshot) {
      for (final change in snapshot.docChanges) {
        final doc = change.doc;
        final data = doc.data();
        if (data == null) continue;

        if (change.type == DocumentChangeType.added) {
          _handleNewIncidentDoc(doc.id, data);
        } else if (change.type == DocumentChangeType.modified) {
          _handleModifiedIncidentDoc(doc.id, data);
        } else if (change.type == DocumentChangeType.removed) {
          _handleRemovedIncidentDoc(doc.id);
        }
      }
    }, onError: (e) {
      debugPrint('Firestore listen error: $e');
    });
  }

  Future<void> _handleNewIncidentDoc(
      String docId, Map<String, dynamic> data) async {
    if (_incidentIds.contains(docId)) return;

    final incidentItem = {
      'id': docId,
      'disaster_type': data['category'] ?? data['disaster_type'] ?? 'others',
      'description': data['description'] ?? '',
      'location': data['location'] ?? '',
      'user_severity': data['user_severity'] ?? 'Unknown',
      'timestamp': data['timestamp']?.toDate()?.toIso8601String() ??
          DateTime.now().toIso8601String(),
      'severity_level': data['severity_level'] ?? 0,
      'severity_label': data['severity_label'] ?? 'Processing...',
      'confidence': data['confidence'] ?? 0.0,
      'priority_score': data['priority_score'] ?? 0.0,
      'color_code': data['color_code'] ?? '#0288D1',
      'status': data['status'] ?? 'pending',
      'userId': data['userId'],
      'contact': data['contact'],
      'latitude': data['latitude'],
      'longitude': data['longitude'],
      'is_sos': data['is_sos'] ?? false,
    };

    setState(() {
      _incidentIds.add(docId);
      _incidents.add(incidentItem);
      _sortAndKeepTop20();
    });

    await _showLocalNotification(
      title: incidentItem['is_sos'] == true
          ? '🚨 SOS EMERGENCY'
          : incidentItem['severity_label'],
      body:
      '${incidentItem['disaster_type']}: ${_shorten(incidentItem['description'])}',
    );
  }

  Future<void> _handleModifiedIncidentDoc(
      String docId, Map<String, dynamic> data) async {
    final idx = _incidents.indexWhere((e) => e['id'] == docId);
    if (idx == -1) return;

    setState(() {
      _incidents[idx].addAll(data);
      _sortAndKeepTop20();
    });
  }

  Future<void> _handleRemovedIncidentDoc(String docId) async {
    _incidents.removeWhere((e) => e['id'] == docId);
    _incidentIds.remove(docId);
    if (mounted) setState(() => _sortAndKeepTop20());
  }

  void _sortAndKeepTop20() {
    _incidents.sort((a, b) {
      final sa = (a['severity_level'] ?? 0) as int;
      final sb = (b['severity_level'] ?? 0) as int;
      if (sb != sa) return sb.compareTo(sa);
      final pa = (a['priority_score'] ?? 0.0) as double;
      final pb = (b['priority_score'] ?? 0.0) as double;
      if (pb != pa) return pb.compareTo(pa);
      final ta = DateTime.tryParse(a['timestamp'] ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0);
      final tb = DateTime.tryParse(b['timestamp'] ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0);
      return tb.compareTo(ta);
    });

    if (_incidents.length > 20) {
      _incidents.removeRange(20, _incidents.length);
    }
  }

  String _shorten(String text, {int max = 80}) =>
      text.length <= max ? text : '${text.substring(0, max - 3)}...';

  void _navigateToDetail(Map<String, dynamic> incident) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => IncidentDetailScreen(incident: incident),
      ),
    );
  }

  // SOS Floating Button
  Widget _buildSOSButton() {
    return Container(
      height: 70,
      width: 70,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          colors: [Colors.red.shade700, Colors.red.shade900],
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.red.withOpacity(0.5),
            blurRadius: 15,
            spreadRadius: 2,
          ),
        ],
      ),
      child: FloatingActionButton(
        onPressed: _showSOSDialog,
        backgroundColor: Colors.transparent,
        elevation: 0,
        child: const Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.sos, size: 32, color: Colors.white),
            Text('SOS',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    );
  }

  Future<void> _showSOSDialog() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    HapticFeedback.vibrate();

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF252B42) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.red.shade100,
                shape: BoxShape.circle,
              ),
              child:
              Icon(Icons.sos, color: Colors.red.shade700, size: 32),
            ),
            const SizedBox(width: 12),
            Text('SOS Emergency',
                style: TextStyle(
                    color: isDark ? Colors.white : Colors.black87,
                    fontWeight: FontWeight.bold)),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _sosOption(Icons.phone, 'Call Emergency', '112', Colors.red,
                      () => _callEmergency('112'), isDark),
              const SizedBox(height: 12),
              _sosOption(Icons.local_police, 'Call Police', '100', Colors.blue,
                      () => _callEmergency('100'), isDark),
              const SizedBox(height: 12),
              _sosOption(Icons.local_fire_department, 'Call Fire', '101',
                  Colors.orange, () => _callEmergency('101'), isDark),
              const SizedBox(height: 12),
              _sosOption(Icons.local_hospital, 'Ambulance', '102', Colors.green,
                      () => _callEmergency('102'), isDark),
              const SizedBox(height: 12),
              _sosOption(Icons.share_location, 'Share Location',
                  'Send current location', Colors.purple, _shareLocation, isDark),
              const SizedBox(height: 12),
              _sosOption(Icons.report, 'Quick Report', 'Send SOS Report',
                  Colors.red.shade900, _quickEmergencyReport, isDark),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancel',
                style: TextStyle(
                    color: isDark
                        ? Colors.grey.shade400
                        : Colors.grey.shade700)),
          ),
        ],
      ),
    );
  }

  Widget _sosOption(IconData icon, String title, String subtitle, Color color,
      VoidCallback onTap, bool isDark) {
    return InkWell(
      onTap: () {
        Navigator.pop(context);
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withOpacity(0.1),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withOpacity(0.3)),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration:
              BoxDecoration(color: color, shape: BoxShape.circle),
              child: Icon(icon, color: Colors.white, size: 24),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color:
                            isDark ? Colors.white : Colors.black87)),
                    Text(subtitle,
                        style: TextStyle(
                            fontSize: 12,
                            color: isDark
                                ? Colors.grey.shade400
                                : Colors.grey.shade600))
                  ]),
            ),
            Icon(Icons.arrow_forward_ios, size: 16, color: color)
          ],
        ),
      ),
    );
  }

  // ✅ fixed _callEmergency and _shareLocation using safe launcher
  Future<void> _callEmergency(String number) async {
    HapticFeedback.heavyImpact();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirm Emergency Call'),
        content: Text('Do you want to call $number?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(context, true), style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white), child: const Text('Call Now')),
        ],
      ),
    );
    if (confirmed == true) {
      await _safeLaunchUrl(Uri.parse('tel:$number'));
    }
  }

  Future<void> _shareLocation() async {
    try {
      final position = await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.high);
      final locationText =
          'Emergency Location: https://www.google.com/maps/search/?api=1&query=${position.latitude},${position.longitude}';
      await Clipboard.setData(ClipboardData(text: locationText));
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('📍 Location copied! Sending SMS...')));
      await _safeLaunchUrl(Uri.parse('sms:?body=$locationText'));
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error getting location: $e')));
    }
  }

  Future<void> _quickEmergencyReport() async {
    try {
      final position = await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.high);
      final data = {
        'description': 'EMERGENCY SOS - Immediate assistance required',
        'category': 'Other',
        'user_severity': 'High',
        'location': '${position.latitude}, ${position.longitude}',
        'latitude': position.latitude,
        'longitude': position.longitude,
        'contact': _currentUser?.phoneNumber ?? '',
        'userId': _currentUser?.uid,
        'timestamp': FieldValue.serverTimestamp(),
        'status': 'pending',
        'is_sos': true,
      };
      final docRef = await FirebaseFirestore.instance.collection('new_incidents').add(data);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('✅ SOS sent! Help is on the way.')));
      final prediction = await _mlService.predictSeverity(
          description: data['description'] as String,
          disasterType: data['category'] as String,
          location: data['location'] as String);
      await docRef.update(prediction);
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error sending SOS: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: isDark ? const Color(0xFF1A1D2E) : Colors.grey.shade50,
      drawer: _buildDrawer(isDark),
      floatingActionButton: _buildSOSButton(),
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
      body: Column(
        children: [
          Container(
            height: 200,
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [Colors.red.shade600, Colors.red.shade800],
              ),
              borderRadius: const BorderRadius.only(
                bottomLeft: Radius.circular(30),
                bottomRight: Radius.circular(30),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.red.withOpacity(0.3),
                  blurRadius: 15,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Gap(40),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const TranslatedText(
                      'Emergency Response',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    GestureDetector(
                      onTap: () => _scaffoldKey.currentState?.openDrawer(),
                      child: CircleAvatar(
                        backgroundColor: Colors.white70,
                        child: Icon(
                          CupertinoIcons.person,
                          color: Colors.grey.shade700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  height: 56,
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const NewIncidentReportScreen(),
                        ),
                      );
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: Colors.red.shade700,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: const TranslatedText(
                      'Report a New Incident',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TranslatedText(
                        'Incident Reports (${_incidents.length})',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: isDark ? Colors.white : Colors.black87,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: isDark ? Colors.grey.shade800 : Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isDark
                                ? Colors.grey.shade700
                                : Colors.grey.shade300,
                          ),
                        ),
                        child: Row(
                          children: [
                            TranslatedText(
                              'Top 20',
                              style: TextStyle(
                                fontSize: 14,
                                color: isDark ? Colors.white : Colors.black87,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              Icons.sort,
                              size: 16,
                              color: isDark ? Colors.white : Colors.black87,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Expanded(
                    child: _incidents.isEmpty
                        ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.inbox_outlined,
                            size: 80,
                            color: Colors.grey.shade400,
                          ),
                          const SizedBox(height: 16),
                          const TranslatedText(
                            'No incidents reported yet',
                            style: TextStyle(
                              fontSize: 18,
                              color: Colors.grey,
                            ),
                          ),
                        ],
                      ),
                    )
                        : ListView.builder(
                      itemCount: _incidents.length,
                      itemBuilder: (context, index) {
                        final incident = _incidents[index];
                        return _buildIncidentCard(
                            incident, isDark, index + 1);
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDrawer(bool isDark) {
    final currentLang = _translationService.currentLanguage;

    return Drawer(
      backgroundColor: isDark ? const Color(0xFF252B42) : Colors.white,
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(20, 60, 20, 20),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [Colors.red.shade600, Colors.red.shade800],
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 40,
                  backgroundColor: Colors.white,
                  child: Icon(
                    CupertinoIcons.person_fill,
                    size: 40,
                    color: Colors.red.shade700,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  _userName,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Text(
                  _userEmail,
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.white.withOpacity(0.9),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TranslatedText(
                  'Select Language',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : Colors.black87,
                  ),
                ),
                const SizedBox(height: 12),
                _buildLanguageTile(
                  language: 'English',
                  languageCode: 'en',
                  flag: '🇬🇧',
                  isSelected: currentLang == 'en',
                  isDark: isDark,
                ),
                _buildLanguageTile(
                  language: 'हिन्दी',
                  languageCode: 'hi',
                  flag: '🇮🇳',
                  isSelected: currentLang == 'hi',
                  isDark: isDark,
                ),
                _buildLanguageTile(
                  language: 'ಕನ್ನಡ',
                  languageCode: 'kn',
                  flag: '🇮🇳',
                  isSelected: currentLang == 'kn',
                  isDark: isDark,
                ),
              ],
            ),
          ),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton.icon(
                onPressed: _logout,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.red.shade700,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.logout),
                label: const TranslatedText(
                  'Logout',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  Widget _buildLanguageTile({
    required String language,
    required String languageCode,
    required String flag,
    required bool isSelected,
    required bool isDark,
  }) {
    return GestureDetector(
      onTap: () => _changeLanguage(languageCode),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isSelected
              ? Colors.red.shade50
              : (isDark ? const Color(0xFF1A1D2E) : Colors.grey.shade100),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? Colors.red.shade700 : Colors.transparent,
            width: 2,
          ),
        ),
        child: Row(
          children: [
            Text(flag, style: const TextStyle(fontSize: 24)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                language,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: isSelected
                      ? Colors.red.shade700
                      : (isDark ? Colors.white : Colors.black87),
                ),
              ),
            ),
            if (isSelected)
              Icon(
                Icons.check_circle,
                color: Colors.red.shade700,
                size: 24,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildIncidentCard(
      Map<String, dynamic> incident, bool isDark, int rank) {
    final colorHex = incident['color_code'] ?? '#757575';
    Color color;
    try {
      color = _hexToColor(colorHex);
    } catch (_) {
      color = Colors.grey;
    }

    final userSeverity = incident['user_severity'] ?? 'Unknown';
    final mlSeverityLabel = incident['severity_label'] ?? 'Unknown';
    final mlSeverityLevel = incident['severity_level'] ?? 0;
    final priorityScore = incident['priority_score'] ?? 0.0;
    final confidence = incident['confidence'] ?? 0.0;
    final isSOS = incident['is_sos'] == true;

    return GestureDetector(
      onTap: () => _navigateToDetail(incident),
      child: Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF252B42) : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: isSOS
              ? Border.all(color: Colors.red, width: 3)
              : (mlSeverityLevel == 4
              ? Border.all(color: Colors.red, width: 2)
              : null),
          boxShadow: [
            BoxShadow(
              color: isSOS
                  ? Colors.red.withOpacity(0.3)
                  : (isDark
                  ? Colors.black.withOpacity(0.3)
                  : Colors.grey.withOpacity(0.15)),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isSOS)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.red,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.sos, color: Colors.white, size: 20),
                    SizedBox(width: 8),
                    Text(
                      '🚨 EMERGENCY SOS',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
            Row(
              children: [
                Stack(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: color.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        _getDisasterIcon(incident['disaster_type'] ?? ''),
                        color: color,
                        size: 24,
                      ),
                    ),
                    Positioned(
                      top: 0,
                      right: 0,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: Colors.red,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: isDark
                                ? const Color(0xFF252B42)
                                : Colors.white,
                            width: 2,
                          ),
                        ),
                        child: Text(
                          '$rank',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TranslatedText(
                        incident['disaster_type']?.toString().toUpperCase() ??
                            'UNKNOWN',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: isDark ? Colors.white : Colors.black87,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: _getUserSeverityColor(userSeverity)
                                  .withOpacity(0.2),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: _getUserSeverityColor(userSeverity),
                                width: 1,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.person,
                                  size: 10,
                                  color: _getUserSeverityColor(userSeverity),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  userSeverity.toString().toUpperCase(),
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: _getUserSeverityColor(userSeverity),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: color.withOpacity(0.15),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: color,
                                width: 1.5,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.auto_awesome,
                                  size: 10,
                                  color: color,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  _getShortSeverityLabel(mlSeverityLabel),
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: color,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: _getStatusColor(incident['status'] ?? 'pending'),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    (incident['status'] ?? 'pending').toString().toUpperCase(),
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    color.withOpacity(0.1),
                    color.withOpacity(0.05),
                  ],
                ),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: color.withOpacity(0.3),
                  width: 1,
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.priority_high,
                        size: 16,
                        color: color,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Priority: ',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: isDark ? Colors.white70 : Colors.black87,
                        ),
                      ),
                      Text(
                        priorityScore.toStringAsFixed(1),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: color,
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      Icon(
                        Icons.psychology,
                        size: 16,
                        color: color,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'AI: ${(confidence * 100).toStringAsFixed(0)}%',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: color,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            TranslatedText(
              incident['description'] ?? 'No description available',
              style: TextStyle(
                fontSize: 14,
                color: isDark ? Colors.grey.shade300 : Colors.grey.shade700,
                height: 1.4,
              ),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(
                  Icons.location_on,
                  size: 14,
                  color: isDark ? Colors.grey.shade500 : Colors.grey.shade600,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    incident['location'] ?? 'Unknown location',
                    style: TextStyle(
                      fontSize: 12,
                      color:
                      isDark ? Colors.grey.shade500 : Colors.grey.shade600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(
                  Icons.access_time,
                  size: 14,
                  color: isDark ? Colors.grey.shade500 : Colors.grey.shade600,
                ),
                const SizedBox(width: 4),
                Text(
                  _formatTimestamp(incident['timestamp']),
                  style: TextStyle(
                    fontSize: 12,
                    color:
                    isDark ? Colors.grey.shade500 : Colors.grey.shade600,
                  ),
                ),
                const Spacer(),
                Icon(
                  Icons.arrow_forward_ios,
                  size: 14,
                  color: isDark ? Colors.grey.shade500 : Colors.grey.shade600,
                ),
              ],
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
      case 'health':
        return Icons.medical_services;
      case 'flood':
      case 'water':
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
    switch (severity.toString().toLowerCase()) {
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

  Color _getStatusColor(String status) {
    switch (status.toLowerCase()) {
      case 'open':
      case 'pending':
        return Colors.blue;
      case 'responding':
      case 'in_progress':
        return Colors.amber;
      case 'resolved':
      case 'closed':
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

  String _formatTimestamp(dynamic timestamp) {
    try {
      if (timestamp == null) return 'Unknown time';
      DateTime dateTime;
      if (timestamp is Timestamp) {
        dateTime = timestamp.toDate();
      } else if (timestamp is String) {
        dateTime = DateTime.parse(timestamp);
      } else {
        return 'Unknown time';
      }

      final now = DateTime.now();
      final diff = now.difference(dateTime);

      if (diff.inMinutes < 1) {
        return 'Just now';
      } else if (diff.inMinutes < 60) {
        return '${diff.inMinutes}m ago';
      } else if (diff.inHours < 24) {
        return '${diff.inHours}h ago';
      } else {
        return '${diff.inDays}d ago';
      }
    } catch (e) {
      return 'Unknown time';
    }
  }

  Color _hexToColor(String hex) {
    final sanitized = hex.replaceAll('#', '');
    final value = int.parse(sanitized, radix: 16);
    if (sanitized.length == 6) {
      return Color(0xFF000000 | value);
    } else if (sanitized.length == 8) {
      return Color(value);
    } else {
      return Colors.grey;
    }
  }
}