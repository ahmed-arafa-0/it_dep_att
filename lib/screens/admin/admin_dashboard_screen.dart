import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/intl.dart';
import 'package:fl_chart/fl_chart.dart';
import '../auth/login_screen.dart';
import 'employee_management_screen.dart';
import 'verification_screen.dart';
import 'admin_calendar_screen.dart';
import 'admin_mark_attendance_screen.dart';
import 'timesheet_export_screen.dart';
import 'bulk_actions_screen.dart';
import 'notification_settings_screen.dart';
import 'theme_settings_screen.dart';
import '../../services/notification_service.dart';

class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  String _userName = 'Admin';
  String _userTheme = 'light';
  bool _isDarkMode = false;

  // Stats
  int _pendingVerifications = 0;
  int _totalEmployees = 0;
  int _presentToday = 0;
  int _onProjectToday = 0;
  int _absentToday = 0;
  int _notSubmittedToday = 0;

  // Chart data
  Map<String, Map<String, int>> _weeklyStats = {};
  List<String> _weekDays = [];

  bool _isLoading = true;
  bool _isDisposed = false;
  int _tapCount = 0;

  @override
  void dispose() {
    _isDisposed = true;
    NotificationService().dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _loadTheme();
    _loadUserData();
    _fetchStats();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      NotificationService().initialize(_triggerNotification);
    });
  }

  Future<void> _loadTheme() async {
    final prefs = await SharedPreferences.getInstance();
    final theme = prefs.getString('theme_preference') ?? 'light';
    setState(() {
      _userTheme = theme;
      _isDarkMode = theme == 'dark';
    });
  }

  void _triggerNotification() {
    if (!_isDisposed && mounted) {
      _showNaggingNotification();
    }
  }

  Future<void> _loadUserData() async {
    final session = Supabase.instance.client.auth.currentSession;
    final prefs = await SharedPreferences.getInstance();

    if (session != null) {
      try {
        final response = await Supabase.instance.client
            .from('profiles')
            .select()
            .eq('id', session.user.id)
            .single();

        if (!_isDisposed && mounted) {
          setState(() {
            _userName = response['full_name'] ?? 'Admin';
          });
        }
      } catch (e) {
        debugPrint('Error loading user: $e');
      }
    }
  }

  void _toggleTheme() async {
    final newTheme = _isDarkMode ? 'light' : 'dark';
    final isDark = !_isDarkMode;

    setState(() {
      _isDarkMode = isDark;
      _userTheme = newTheme;
    });

    // Save to database
    final session = Supabase.instance.client.auth.currentSession;
    if (session != null) {
      await Supabase.instance.client
          .from('profiles')
          .update({'theme_preference': newTheme})
          .eq('id', session.user.id);

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('theme_preference', newTheme);
    }

    // Update main app theme using the global key
    appKey.currentState?.toggleTheme(isDark);

    // Show feedback
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Theme changed to ${isDark ? 'Dark' : 'Light'} mode'),
          backgroundColor: isDark ? Colors.blueGrey : Colors.blue,
        ),
      );
    }
  }

  Future<void> _fetchStats() async {
    if (_isDisposed) return;

    try {
      final today = DateTime.now().toIso8601String().split('T').first;

      // Get excluded employees
      final excludedResponse = await Supabase.instance.client
          .from('profiles')
          .select('id')
          .eq('exclude_from_reports', true);
      final excludedIds = excludedResponse
          .map<String>((e) => e['id'] as String)
          .toList();

      // Total active employees
      var empQuery = Supabase.instance.client
          .from('profiles')
          .select()
          .eq('is_active', true);
      if (excludedIds.isNotEmpty) {
        empQuery = empQuery.not('id', 'in', excludedIds);
      }
      final employeesResponse = await empQuery;
      _totalEmployees = employeesResponse.length;

      // Pending verifications
      final pendingResponse = await Supabase.instance.client
          .from('attendance')
          .select()
          .eq('is_verified', false)
          .eq('verification_status', 'pending');
      _pendingVerifications = pendingResponse.length;

      // Today's stats
      var todayQuery = Supabase.instance.client
          .from('attendance')
          .select()
          .eq('date', today);
      if (excludedIds.isNotEmpty) {
        todayQuery = todayQuery.not('employee_id', 'in', excludedIds);
      }
      final todayResponse = await todayQuery;

      _presentToday = todayResponse
          .where((r) => r['status'] == 'present')
          .length;
      _onProjectToday = todayResponse
          .where((r) => r['status'] == 'on_project')
          .length;
      _absentToday = todayResponse.where((r) => r['status'] == 'absent').length;
      _notSubmittedToday = _totalEmployees - todayResponse.length;
      if (_notSubmittedToday < 0) _notSubmittedToday = 0;

      // Weekly chart data
      await _fetchWeeklyStats(excludedIds);

      if (!_isDisposed && mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint('Error fetching stats: $e');
      if (!_isDisposed && mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _fetchWeeklyStats(List<String> excludedIds) async {
    _weekDays = [];
    _weeklyStats = {};

    for (int i = 6; i >= 0; i--) {
      final date = DateTime.now().subtract(Duration(days: i));
      final dateStr = date.toIso8601String().split('T').first;
      final dayName = DateFormat('EEE').format(date);
      _weekDays.add(dayName);

      var query = Supabase.instance.client
          .from('attendance')
          .select()
          .eq('date', dateStr);
      if (excludedIds.isNotEmpty) {
        query = query.not('employee_id', 'in', excludedIds);
      }
      final response = await query;

      final stats = <String, int>{};
      for (var record in response) {
        final status = record['status'] ?? 'absent';
        stats[status] = (stats[status] ?? 0) + 1;
      }
      _weeklyStats[dayName] = stats;
    }
  }

  Future<void> _logout() async {
    await Supabase.instance.client.auth.signOut();
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();

    if (mounted) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (context) => const LoginScreen()),
      );
    }
  }

  void _handleHiddenTap() {
    if (!_isDisposed && mounted) {
      setState(() {
        _tapCount++;
        if (_tapCount >= 10) {
          _tapCount = 0;
          _showSecretCodeDialog();
        }
      });
    }
  }

  void _showSecretCodeDialog() {
    final TextEditingController secretCodeController = TextEditingController();

    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) => AlertDialog(
        title: const Text('🔐 Secret Code'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Enter the secret code to trigger notification:'),
            const SizedBox(height: 16),
            TextField(
              controller: secretCodeController,
              decoration: const InputDecoration(
                labelText: 'Secret Code',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.lock),
              ),
              keyboardType: TextInputType.number,
              obscureText: true,
              maxLength: 4,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              secretCodeController.clear();
              Navigator.pop(dialogContext);
            },
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              if (secretCodeController.text == '2609') {
                Navigator.pop(dialogContext);
                secretCodeController.clear();

                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('🔔 Notification triggered!'),
                      backgroundColor: Colors.green,
                    ),
                  );
                }
                await NotificationService().forceCheck();
              } else {
                ScaffoldMessenger.of(dialogContext).showSnackBar(
                  const SnackBar(
                    content: Text('❌ Invalid secret code!'),
                    backgroundColor: Colors.red,
                  ),
                );
                secretCodeController.clear();
              }
            },
            child: const Text('Submit'),
          ),
        ],
      ),
    );
  }

  void _testNotification() {
    if (!_isDisposed && mounted) {
      _showNaggingNotification();
    }
  }

  void _showNaggingNotification() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => WillPopScope(
        onWillPop: () async => false,
        child: AlertDialog(
          title: Row(
            children: [
              const Icon(
                Icons.notification_important,
                color: Colors.red,
                size: 28,
              ),
              const SizedBox(width: 12),
              const Text(
                '⚠️ ATTENTION REQUIRED!',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'You have unverified attendance records for today!',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.orange.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.orange.shade200),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.info_outline, color: Colors.orange),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Employees are waiting for your verification. '
                        'Please review their attendance submissions.',
                        style: TextStyle(fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Time: ${DateFormat('HH:mm').format(DateTime.now())}',
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () async {
                Navigator.pop(dialogContext);
                await NotificationService().snooze(60);
                ScaffoldMessenger.of(dialogContext).showSnackBar(
                  const SnackBar(
                    content: Text('🔔 Snoozed for 1 hour'),
                    backgroundColor: Colors.orange,
                  ),
                );
              },
              child: const Text('🕒 Snooze (1 Hour)'),
            ),
            ElevatedButton.icon(
              onPressed: () {
                Navigator.pop(dialogContext);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => const VerificationScreen(),
                  ),
                );
              },
              icon: const Icon(Icons.verified),
              label: const Text('📋 Go to Verification'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.blue,
                foregroundColor: Colors.white,
              ),
            ),
            ElevatedButton.icon(
              onPressed: () async {
                Navigator.pop(dialogContext);
                try {
                  final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
                  final session = Supabase.instance.client.auth.currentSession;
                  if (session != null) {
                    await Supabase.instance.client
                        .from('attendance')
                        .update({
                          'is_verified': true,
                          'verification_status': 'approved',
                          'verified_by': session.user.id,
                          'verified_at': DateTime.now().toIso8601String(),
                        })
                        .eq('date', today)
                        .eq('is_verified', false)
                        .eq('verification_status', 'pending');

                    ScaffoldMessenger.of(dialogContext).showSnackBar(
                      const SnackBar(
                        content: Text('✅ All pending records approved!'),
                        backgroundColor: Colors.green,
                      ),
                    );
                    _fetchStats();
                  }
                } catch (e) {
                  ScaffoldMessenger.of(dialogContext).showSnackBar(
                    SnackBar(
                      content: Text('Error: $e'),
                      backgroundColor: Colors.red,
                    ),
                  );
                }
              },
              icon: const Icon(Icons.check_circle),
              label: const Text('✅ Mark All Verified'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green,
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }

  double _getMaxY() {
    if (_weeklyStats.isEmpty) {
      return 5.0;
    }

    double max = 0;
    for (var stats in _weeklyStats.values) {
      if (stats.isNotEmpty) {
        final total = stats.values.reduce((a, b) => a + b);
        if (total > max) max = total.toDouble();
      }
    }
    return max + 2;
  }

  List<BarChartGroupData> _buildChartData() {
    if (_weekDays.isEmpty || _weeklyStats.isEmpty) {
      return [];
    }

    final colors = {
      'present': Colors.green,
      'absent': Colors.red,
      'on_project': Colors.blue,
      'sick_leave': Colors.orange,
      'holiday': Colors.purple,
    };

    return _weekDays.asMap().entries.map((entry) {
      final index = entry.key;
      final day = entry.value;
      final stats = _weeklyStats[day] ?? {};

      final rods = <BarChartRodData>[];
      for (var entry in colors.entries) {
        final status = entry.key;
        final color = entry.value;
        final value = stats[status] ?? 0;
        if (value > 0) {
          rods.add(
            BarChartRodData(toY: value.toDouble(), color: color, width: 4),
          );
        }
      }

      if (rods.isEmpty) {
        rods.add(BarChartRodData(toY: 0, color: Colors.grey, width: 4));
      }

      return BarChartGroupData(x: index, barRods: rods);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final themeColor = _isDarkMode ? Colors.blueGrey : Colors.blue;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Admin Dashboard'),
        backgroundColor: themeColor,
        foregroundColor: Colors.white,
        actions: [
          // Theme toggle button
          IconButton(
            icon: Icon(_isDarkMode ? Icons.light_mode : Icons.dark_mode),
            onPressed: _toggleTheme,
            tooltip: 'Toggle Theme',
          ),
          // Test Notification Button
          IconButton(
            icon: const Icon(Icons.notifications_active, color: Colors.yellow),
            onPressed: _testNotification,
            tooltip: 'Test Notification',
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () {
              setState(() => _isLoading = true);
              _fetchStats();
            },
            tooltip: 'Refresh',
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: _logout,
            tooltip: 'Logout',
          ),
        ],
      ),
      drawer: Drawer(
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            DrawerHeader(
              decoration: BoxDecoration(color: themeColor),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  const CircleAvatar(
                    radius: 30,
                    backgroundColor: Colors.white,
                    child: Icon(Icons.person, size: 36, color: Colors.blue),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _userName,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const Text(
                    'Administrator',
                    style: TextStyle(color: Colors.white70, fontSize: 14),
                  ),
                ],
              ),
            ),
            ListTile(
              leading: const Icon(Icons.dashboard),
              title: const Text('Dashboard'),
              tileColor: Colors.blue.shade50,
              onTap: () => Navigator.pop(context),
            ),
            ListTile(
              leading: const Icon(Icons.edit_calendar),
              title: const Text('Mark Attendance'),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => const AdminMarkAttendanceScreen(),
                  ),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.people),
              title: const Text('Employees'),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => const EmployeeManagementScreen(),
                  ),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.check_circle),
              title: const Text('Verify Attendance'),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => const VerificationScreen(),
                  ),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.calendar_month),
              title: const Text('Calendar View'),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => const AdminCalendarScreen(),
                  ),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.report),
              title: const Text('Timesheet Export'),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => const TimesheetExportScreen(),
                  ),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.batch_prediction),
              title: const Text('Bulk Actions'),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => const BulkActionsScreen(),
                  ),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.notifications_active),
              title: const Text('Notification Settings'),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => const NotificationSettingsScreen(),
                  ),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.color_lens),
              title: const Text('Theme Settings'),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => const ThemeSettingsScreen(),
                  ),
                );
              },
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.logout, color: Colors.red),
              title: const Text('Logout', style: TextStyle(color: Colors.red)),
              onTap: _logout,
            ),
          ],
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : GestureDetector(
              onTap: _handleHiddenTap,
              behavior: HitTestBehavior.opaque,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(12.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Welcome
                    Text(
                      'Welcome back, $_userName!',
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Today is ${DateFormat('EEEE, dd MMM yyyy').format(DateTime.now())}',
                      style: const TextStyle(fontSize: 14, color: Colors.grey),
                    ),
                    const SizedBox(height: 16),

                    // Stats Cards - 3 per row
                    Row(
                      children: [
                        Expanded(
                          child: _buildStatCard(
                            'Total Employees',
                            '$_totalEmployees',
                            Icons.people,
                            themeColor,
                            () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) =>
                                      const EmployeeManagementScreen(),
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: _buildStatCard(
                            'Present Today',
                            '$_presentToday',
                            Icons.check_circle,
                            Colors.green,
                            () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) =>
                                      const AdminCalendarScreen(),
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: _buildStatCard(
                            'On Project',
                            '$_onProjectToday',
                            Icons.business_center,
                            Colors.blue,
                            () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) =>
                                      const AdminCalendarScreen(),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: _buildStatCard(
                            'Absent Today',
                            '$_absentToday',
                            Icons.cancel,
                            Colors.red,
                            () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) =>
                                      const AdminCalendarScreen(),
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: _buildStatCard(
                            'Not Submitted',
                            '$_notSubmittedToday',
                            Icons.warning_amber,
                            Colors.orange,
                            () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) =>
                                      const AdminMarkAttendanceScreen(),
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: _buildStatCard(
                            'Pending Verifications',
                            '$_pendingVerifications',
                            Icons.pending_actions,
                            Colors.purple,
                            () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) =>
                                      const VerificationScreen(),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 20),

                    // Weekly Trend Chart
                    if (_weekDays.isNotEmpty && _weeklyStats.isNotEmpty) ...[
                      const Text(
                        'Weekly Attendance Trend',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Card(
                        elevation: 2,
                        child: Padding(
                          padding: const EdgeInsets.all(12.0),
                          child: SizedBox(
                            height: 180,
                            child: BarChart(
                              BarChartData(
                                alignment: BarChartAlignment.spaceAround,
                                maxY: _getMaxY(),
                                titlesData: FlTitlesData(
                                  leftTitles: AxisTitles(
                                    sideTitles: SideTitles(
                                      showTitles: true,
                                      reservedSize: 30,
                                    ),
                                  ),
                                  bottomTitles: AxisTitles(
                                    sideTitles: SideTitles(
                                      showTitles: true,
                                      reservedSize: 30,
                                      getTitlesWidget: (value, meta) {
                                        if (value.toInt() < _weekDays.length) {
                                          return SideTitleWidget(
                                            axisSide: meta.axisSide,
                                            child: Text(
                                              _weekDays[value.toInt()],
                                              style: const TextStyle(
                                                fontSize: 10,
                                              ),
                                            ),
                                          );
                                        }
                                        return const SizedBox.shrink();
                                      },
                                    ),
                                  ),
                                  rightTitles: const AxisTitles(
                                    sideTitles: SideTitles(showTitles: false),
                                  ),
                                  topTitles: const AxisTitles(
                                    sideTitles: SideTitles(showTitles: false),
                                  ),
                                ),
                                gridData: const FlGridData(show: true),
                                barGroups: _buildChartData(),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        children: [
                          _buildLegendItem('Present', Colors.green),
                          _buildLegendItem('Absent', Colors.red),
                          _buildLegendItem('On Project', Colors.blue),
                          _buildLegendItem('Sick Leave', Colors.orange),
                          _buildLegendItem('Holiday', Colors.purple),
                        ],
                      ),
                      const SizedBox(height: 20),
                    ],

                    // Quick Actions
                    const Text(
                      'Quick Actions',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 50,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          _buildQuickActionChip(
                            'Mark Attendance',
                            Icons.edit_calendar,
                            themeColor,
                            () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) =>
                                      const AdminMarkAttendanceScreen(),
                                ),
                              );
                            },
                          ),
                          const SizedBox(width: 6),
                          _buildQuickActionChip(
                            'Verify',
                            Icons.verified,
                            Colors.green,
                            () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) =>
                                      const VerificationScreen(),
                                ),
                              );
                            },
                          ),
                          const SizedBox(width: 6),
                          _buildQuickActionChip(
                            'Calendar',
                            Icons.calendar_month,
                            Colors.orange,
                            () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) =>
                                      const AdminCalendarScreen(),
                                ),
                              );
                            },
                          ),
                          const SizedBox(width: 6),
                          _buildQuickActionChip(
                            'Add Employee',
                            Icons.person_add,
                            Colors.purple,
                            () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) =>
                                      const EmployeeManagementScreen(),
                                ),
                              );
                            },
                          ),
                          const SizedBox(width: 6),
                          _buildQuickActionChip(
                            'Export',
                            Icons.download,
                            Colors.teal,
                            () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) =>
                                      const TimesheetExportScreen(),
                                ),
                              );
                            },
                          ),
                          const SizedBox(width: 6),
                          _buildQuickActionChip(
                            'Bulk',
                            Icons.batch_prediction,
                            Colors.deepOrange,
                            () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) =>
                                      const BulkActionsScreen(),
                                ),
                              );
                            },
                          ),
                          const SizedBox(width: 6),
                          _buildQuickActionChip(
                            '🔔 Test',
                            Icons.notification_important,
                            Colors.yellow.shade700,
                            _testNotification,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildStatCard(
    String title,
    String value,
    IconData icon,
    Color color,
    VoidCallback? onTap,
  ) {
    return MouseRegion(
      cursor: onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      child: Card(
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          hoverColor: color.withOpacity(0.08),
          splashColor: color.withOpacity(0.15),
          child: Padding(
            padding: const EdgeInsets.all(8.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    Icon(icon, color: color, size: 14),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        title,
                        style: TextStyle(
                          fontSize: 9,
                          color: Colors.grey.shade600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildQuickActionChip(
    String label,
    IconData icon,
    Color color,
    VoidCallback onTap,
  ) {
    return ActionChip(
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: color,
            ),
          ),
        ],
      ),
      onPressed: onTap,
      backgroundColor: color.withOpacity(0.1),
      side: BorderSide(color: color.withOpacity(0.3)),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    );
  }

  Widget _buildLegendItem(String label, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(fontSize: 11)),
      ],
    );
  }
}

// Helper extension to access MyApp state
extension MyAppExtension on BuildContext {
  _MyAppState? get myApp => MyApp.of(this);
}
