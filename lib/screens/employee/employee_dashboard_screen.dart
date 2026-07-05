import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/intl.dart';
import '../../models/attendance_model.dart';
import '../auth/login_screen.dart';

class EmployeeDashboardScreen extends StatefulWidget {
  const EmployeeDashboardScreen({super.key});

  @override
  State<EmployeeDashboardScreen> createState() =>
      _EmployeeDashboardScreenState();
}

class _EmployeeDashboardScreenState extends State<EmployeeDashboardScreen> {
  String _userName = '';
  String _companyId = '';
  String _employeeId = '';
  bool _isLoading = true;
  bool _hasSubmittedForSelectedDate = false;
  AttendanceModel? _selectedDateAttendance;
  List<AttendanceModel> _history = [];
  String _selectedStatus = 'present';
  final _projectNameController = TextEditingController();
  final _projectCodeController = TextEditingController();
  final _notesController = TextEditingController();
  bool _showProjectFields = false;
  bool _isSubmitting = false;

  // Date selection
  DateTime _selectedDate = DateTime.now();
  bool _isWeekend = false;

  @override
  void initState() {
    super.initState();
    _loadUserData();
  }

  @override
  void dispose() {
    _projectNameController.dispose();
    _projectCodeController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _loadUserData() async {
    final prefs = await SharedPreferences.getInstance();
    final userId = prefs.getString('user_id');

    if (userId != null) {
      try {
        final response = await Supabase.instance.client
            .from('profiles')
            .select()
            .eq('id', userId)
            .single();

        setState(() {
          _userName = response['full_name'] ?? '';
          _companyId = response['company_id'] ?? '';
          _employeeId = response['id'];
        });

        await _checkAttendanceForDate(_selectedDate);
        await _loadHistory();
      } catch (e) {
        print('Error loading user: $e');
      }
    }

    setState(() => _isLoading = false);
  }

  Future<void> _checkAttendanceForDate(DateTime date) async {
    try {
      final dateStr = date.toIso8601String().split('T').first;
      final response = await Supabase.instance.client
          .from('attendance')
          .select()
          .eq('employee_id', _employeeId)
          .eq('date', dateStr)
          .maybeSingle();

      // Check if it's a weekend (Friday)
      final isWeekend = date.weekday == 5; // Friday = 5

      setState(() {
        _isWeekend = isWeekend;
        if (response != null) {
          _hasSubmittedForSelectedDate = true;
          _selectedDateAttendance = AttendanceModel.fromJson(response);
        } else {
          _hasSubmittedForSelectedDate = false;
          _selectedDateAttendance = null;
        }
      });
    } catch (e) {
      print('Error checking attendance: $e');
    }
  }

  Future<void> _loadHistory() async {
    try {
      final response = await Supabase.instance.client
          .from('attendance')
          .select()
          .eq('employee_id', _employeeId)
          .order('date', ascending: false)
          .limit(30);

      setState(() {
        _history = response
            .map<AttendanceModel>((json) => AttendanceModel.fromJson(json))
            .toList();
      });
    } catch (e) {
      print('Error loading history: $e');
    }
  }

  Future<void> _submitAttendance() async {
    // Check if date is in the future
    final today = DateTime.now();
    final selectedDate = DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day,
    );
    final todayDate = DateTime(today.year, today.month, today.day);

    if (selectedDate.isAfter(todayDate)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cannot submit attendance for future dates!'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    // Check if it's a weekend (Friday)
    if (_isWeekend) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Friday is a weekend. Please contact admin if you worked.',
          ),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    // Validate project fields if "On Project" is selected
    if (_selectedStatus == 'on_project') {
      if (_projectNameController.text.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Please enter the project name'),
            backgroundColor: Colors.orange,
          ),
        );
        return;
      }
      if (_projectCodeController.text.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Please enter the project code'),
            backgroundColor: Colors.orange,
          ),
        );
        return;
      }
    }

    setState(() => _isSubmitting = true);

    try {
      // Get user info from local storage
      final prefs = await SharedPreferences.getInstance();
      final userId = prefs.getString('user_id');
      final userEmail = prefs.getString('user_email');

      if (userId == null || userEmail == null) {
        throw Exception('User not logged in');
      }

      // Get the plain password from credentials table
      final credResponse = await Supabase.instance.client
          .from('employee_credentials')
          .select('plain_password')
          .eq('id', userId)
          .maybeSingle();

      if (credResponse == null) {
        throw Exception('Could not find user credentials');
      }

      // Try to sign in with Supabase Auth using the plain password
      try {
        final authResponse = await Supabase.instance.client.auth
            .signInWithPassword(
              email: userEmail,
              password: credResponse['plain_password'],
            );

        if (authResponse.session == null) {
          throw Exception('Could not create session');
        }
      } catch (authError) {
        print(
          '⚠️ Auth login failed, but continuing with local data: $authError',
        );
      }

      // Get the current session (or use the user ID from local storage)
      final session = Supabase.instance.client.auth.currentSession;
      final submittedById = session?.user.id ?? userId;

      final dateStr = _selectedDate.toIso8601String().split('T').first;

      // Check if already submitted for this date
      final existing = await Supabase.instance.client
          .from('attendance')
          .select()
          .eq('employee_id', _employeeId)
          .eq('date', dateStr)
          .maybeSingle();

      if (existing != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'You already submitted attendance for ${DateFormat('dd MMM yyyy').format(_selectedDate)}!',
            ),
            backgroundColor: Colors.orange,
          ),
        );
        setState(() => _isSubmitting = false);
        return;
      }

      // Submit attendance
      await Supabase.instance.client.from('attendance').insert({
        'employee_id': _employeeId,
        'company_id': _companyId,
        'date': dateStr,
        'status': _selectedStatus,
        'project_name': _selectedStatus == 'on_project'
            ? _projectNameController.text.trim()
            : null,
        'project_code': _selectedStatus == 'on_project'
            ? _projectCodeController.text.trim()
            : null,
        'notes': _notesController.text.isNotEmpty
            ? _notesController.text.trim()
            : null,
        'submitted_by': submittedById,
        'source': 'employee',
        'is_verified': false,
        'verification_status': 'pending',
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Attendance for ${DateFormat('dd MMM yyyy').format(_selectedDate)} submitted successfully! Waiting for admin verification.',
          ),
          backgroundColor: Colors.green,
        ),
      );

      // Reset form
      _projectNameController.clear();
      _projectCodeController.clear();
      _notesController.clear();
      setState(() {
        _selectedStatus = 'present';
        _showProjectFields = false;
      });

      await _checkAttendanceForDate(_selectedDate);
      await _loadHistory();
    } catch (e) {
      print('❌ Error submitting attendance: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error submitting attendance: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      setState(() => _isSubmitting = false);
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

  String _getVerificationStatusText(String status) {
    switch (status) {
      case 'pending':
        return '⏳ Pending Verification';
      case 'approved':
        return '✅ Verified';
      case 'rejected':
        return '❌ Rejected';
      default:
        return status.toUpperCase();
    }
  }

  Color _getVerificationStatusColor(String status) {
    switch (status) {
      case 'pending':
        return Colors.orange;
      case 'approved':
        return Colors.green;
      case 'rejected':
        return Colors.red;
      default:
        return Colors.grey;
    }
  }

  Color _getStatusColor(String status) {
    switch (status) {
      case 'present':
        return Colors.green;
      case 'absent':
        return Colors.red;
      case 'on_project':
        return Colors.blue;
      case 'sick_leave':
        return Colors.orange;
      default:
        return Colors.grey;
    }
  }

  String _getStatusLabel(String status) {
    switch (status) {
      case 'present':
        return 'Present';
      case 'absent':
        return 'Absent';
      case 'on_project':
        return 'On Project';
      case 'sick_leave':
        return 'Sick Leave';
      default:
        return status.toUpperCase();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Employee Dashboard'),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: _logout,
            tooltip: 'Logout',
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Welcome Card
                  Card(
                    elevation: 2,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              CircleAvatar(
                                radius: 30,
                                backgroundColor: Colors.blue.shade100,
                                child: Text(
                                  _userName.isNotEmpty
                                      ? _userName[0].toUpperCase()
                                      : '?',
                                  style: const TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Welcome, $_userName!',
                                      style: const TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    Text(
                                      'Company ID: $_companyId',
                                      style: const TextStyle(
                                        color: Colors.grey,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const Divider(),
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Today',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Colors.grey,
                                      ),
                                    ),
                                    Text(
                                      DateFormat(
                                        'EEEE, dd MMM yyyy',
                                      ).format(DateTime.now()),
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (_hasSubmittedForSelectedDate &&
                                  _selectedDateAttendance != null)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _getVerificationStatusColor(
                                      _selectedDateAttendance!
                                          .verificationStatus,
                                    ).withOpacity(0.2),
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Text(
                                    _getVerificationStatusText(
                                      _selectedDateAttendance!
                                          .verificationStatus,
                                    ),
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: _getVerificationStatusColor(
                                        _selectedDateAttendance!
                                            .verificationStatus,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Date Selector
                  Card(
                    elevation: 2,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Select Date',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: InkWell(
                                  onTap: () async {
                                    final date = await showDatePicker(
                                      context: context,
                                      initialDate: _selectedDate,
                                      firstDate: DateTime(2024, 1, 1),
                                      lastDate: DateTime.now(),
                                    );
                                    if (date != null) {
                                      setState(() {
                                        _selectedDate = date;
                                      });
                                      await _checkAttendanceForDate(date);
                                    }
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 16,
                                    ),
                                    decoration: BoxDecoration(
                                      border: Border.all(
                                        color: Colors.grey.shade300,
                                      ),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Row(
                                      children: [
                                        const Icon(
                                          Icons.calendar_today,
                                          size: 18,
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          DateFormat(
                                            'EEEE, dd MMM yyyy',
                                          ).format(_selectedDate),
                                          style: const TextStyle(fontSize: 16),
                                        ),
                                        const Spacer(),
                                        const Icon(
                                          Icons.arrow_drop_down,
                                          size: 24,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (_isWeekend)
                            Container(
                              margin: const EdgeInsets.only(top: 8),
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: Colors.purple.shade50,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: Colors.purple.shade200,
                                ),
                              ),
                              child: const Row(
                                children: [
                                  Icon(Icons.weekend, color: Colors.purple),
                                  SizedBox(width: 8),
                                  Text(
                                    'Friday is a weekend day. Please contact admin if you worked.',
                                    style: TextStyle(color: Colors.purple),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Today's Attendance Status for Selected Date
                  Card(
                    elevation: 2,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.today, color: Colors.blue),
                              const SizedBox(width: 8),
                              Text(
                                'Attendance for ${DateFormat('dd MMM yyyy').format(_selectedDate)}',
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          if (_hasSubmittedForSelectedDate &&
                              _selectedDateAttendance != null)
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: _getVerificationStatusColor(
                                  _selectedDateAttendance!.verificationStatus,
                                ).withOpacity(0.1),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: _getVerificationStatusColor(
                                    _selectedDateAttendance!.verificationStatus,
                                  ).withOpacity(0.3),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Icon(
                                        _selectedDateAttendance!
                                                    .verificationStatus ==
                                                'approved'
                                            ? Icons.check_circle
                                            : _selectedDateAttendance!
                                                      .verificationStatus ==
                                                  'rejected'
                                            ? Icons.cancel
                                            : Icons.pending,
                                        color: _getVerificationStatusColor(
                                          _selectedDateAttendance!
                                              .verificationStatus,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        'Status: ${_getStatusLabel(_selectedDateAttendance!.status)}',
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: _getStatusColor(
                                            _selectedDateAttendance!.status,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Verification: ${_getVerificationStatusText(_selectedDateAttendance!.verificationStatus)}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: _getVerificationStatusColor(
                                        _selectedDateAttendance!
                                            .verificationStatus,
                                      ),
                                    ),
                                  ),
                                  if (_selectedDateAttendance!.projectName !=
                                      null) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      'Project: ${_selectedDateAttendance!.projectName}',
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ],
                                  if (_selectedDateAttendance!.notes !=
                                      null) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      'Notes: ${_selectedDateAttendance!.notes}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: Colors.grey,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            )
                          else
                            Column(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: Colors.amber.shade50,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: Colors.amber.shade200,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(
                                        Icons.warning_amber,
                                        color: Colors.amber,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          _isWeekend
                                              ? 'Friday is a weekend day. No attendance needed unless you worked.'
                                              : 'You haven\'t submitted attendance for ${DateFormat('dd MMM yyyy').format(_selectedDate)}.',
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (!_isWeekend &&
                                    !_hasSubmittedForSelectedDate) ...[
                                  const SizedBox(height: 16),
                                  _buildAttendanceForm(),
                                ],
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // History
                  const Text(
                    'Recent History',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  if (_history.isEmpty)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(16.0),
                        child: Center(child: Text('No history found.')),
                      ),
                    )
                  else
                    ListView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: _history.length > 10 ? 10 : _history.length,
                      itemBuilder: (context, index) {
                        final record = _history[index];
                        return Card(
                          margin: const EdgeInsets.only(bottom: 4),
                          child: ListTile(
                            leading: Icon(
                              record.status == 'present'
                                  ? Icons.check_circle
                                  : record.status == 'on_project'
                                  ? Icons.business_center
                                  : record.status == 'sick_leave'
                                  ? Icons.sick
                                  : Icons.cancel,
                              color: _getStatusColor(record.status),
                            ),
                            title: Text(
                              '${DateFormat('dd MMM yyyy').format(record.date)} - ${_getStatusLabel(record.status)}',
                            ),
                            subtitle: Text(
                              '${record.isVerified ? '✅ Verified' : '⏳ Pending'}',
                              style: TextStyle(
                                color: record.isVerified
                                    ? Colors.green
                                    : Colors.orange,
                              ),
                            ),
                            trailing: record.verificationStatus == 'approved'
                                ? const Icon(
                                    Icons.verified,
                                    color: Colors.green,
                                  )
                                : record.verificationStatus == 'rejected'
                                ? const Icon(Icons.cancel, color: Colors.red)
                                : const Icon(
                                    Icons.pending,
                                    color: Colors.orange,
                                  ),
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
    );
  }

  Widget _buildAttendanceForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<String>(
          value: _selectedStatus,
          decoration: const InputDecoration(
            labelText: 'Select Status',
            border: OutlineInputBorder(),
            prefixIcon: Icon(Icons.check_circle_outline),
          ),
          items: const [
            DropdownMenuItem(value: 'present', child: Text('✅ Present')),
            DropdownMenuItem(value: 'absent', child: Text('❌ Absent')),
            DropdownMenuItem(value: 'on_project', child: Text('🏢 On Project')),
            DropdownMenuItem(value: 'sick_leave', child: Text('🤒 Sick Leave')),
            DropdownMenuItem(value: 'holiday', child: Text('🌴 Holiday')),
          ],
          onChanged: (value) {
            setState(() {
              _selectedStatus = value!;
              _showProjectFields = value == 'on_project';
              if (!_showProjectFields) {
                _projectNameController.clear();
                _projectCodeController.clear();
              }
            });
          },
        ),
        const SizedBox(height: 12),

        if (_showProjectFields) ...[
          TextFormField(
            controller: _projectNameController,
            decoration: const InputDecoration(
              labelText: 'Project Name *',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.business_center),
            ),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _projectCodeController,
            decoration: const InputDecoration(
              labelText: 'Project Code *',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.code),
            ),
          ),
          const SizedBox(height: 12),
        ],

        TextFormField(
          controller: _notesController,
          decoration: const InputDecoration(
            labelText: 'Notes (optional)',
            border: OutlineInputBorder(),
            prefixIcon: Icon(Icons.note),
          ),
          maxLines: 2,
        ),
        const SizedBox(height: 12),

        ElevatedButton(
          onPressed: _isSubmitting ? null : _submitAttendance,
          style: ElevatedButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 16),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          child: _isSubmitting
              ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                  ),
                )
              : const Text(
                  'Submit Attendance',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
        ),
      ],
    );
  }
}
