import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../models/attendance_model.dart';

class VerificationScreen extends StatefulWidget {
  const VerificationScreen({super.key});

  @override
  State<VerificationScreen> createState() => _VerificationScreenState();
}

class _VerificationScreenState extends State<VerificationScreen> {
  List<AttendanceModel> _pendingVerifications = [];
  List<AttendanceModel> _filteredVerifications = [];
  bool _isLoading = true;
  bool _isDisposed = false;
  String _searchQuery = '';
  String _filterStatus = 'all';
  DateTime _selectedDate = DateTime.now();

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _loadVerifications();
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
      case 'holiday':
        return 'Holiday';
      default:
        return status;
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
      case 'holiday':
        return Colors.purple;
      default:
        return Colors.grey;
    }
  }

  Future<void> _loadVerifications() async {
    if (_isDisposed) return;
    setState(() => _isLoading = true);

    try {
      final response = await Supabase.instance.client
          .from('attendance')
          .select('''
            *,
            profiles!employee_id (
              full_name,
              company_id
            )
          ''')
          .eq('is_verified', false)
          .eq('verification_status', 'pending')
          .order('date', ascending: false);

      if (_isDisposed) return;

      final List<AttendanceModel> records = [];
      for (var json in response) {
        final profile = json['profiles'] as Map<String, dynamic>?;
        records.add(
          AttendanceModel(
            id: json['id'] ?? 0,
            employeeId: json['employee_id'] ?? '',
            companyId: profile?['company_id'] ?? json['company_id'] ?? '',
            employeeName: profile?['full_name'] ?? '',
            date: DateTime.parse(
              json['date'] ?? DateTime.now().toIso8601String(),
            ),
            status: json['status'] ?? 'absent',
            projectName: json['project_name'],
            projectCode: json['project_code'],
            notes: json['notes'],
            submittedBy: json['submitted_by'],
            submittedByName: '',
            submittedAt: DateTime.parse(
              json['submitted_at'] ?? DateTime.now().toIso8601String(),
            ),
            source: json['source'] ?? 'employee',
            isVerified: json['is_verified'] ?? false,
            verifiedBy: json['verified_by'],
            verifiedByName: '',
            verificationStatus: json['verification_status'] ?? 'pending',
          ),
        );
      }

      if (!_isDisposed) {
        setState(() {
          _pendingVerifications = records;
          _applyFilters();
          _isLoading = false;
        });
      }
    } catch (e) {
      print('Error loading verifications: $e');
      if (!_isDisposed && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error loading verifications: $e'),
            backgroundColor: Colors.red,
          ),
        );
        setState(() => _isLoading = false);
      }
    }
  }

  void _applyFilters() {
    if (_isDisposed) return;
    setState(() {
      _filteredVerifications = _pendingVerifications.where((record) {
        final dateMatch =
            record.date.year == _selectedDate.year &&
            record.date.month == _selectedDate.month &&
            record.date.day == _selectedDate.day;

        bool statusMatch = true;
        if (_filterStatus == 'pending') {
          statusMatch = record.verificationStatus == 'pending';
        } else if (_filterStatus == 'approved') {
          statusMatch = record.verificationStatus == 'approved';
        } else if (_filterStatus == 'rejected') {
          statusMatch = record.verificationStatus == 'rejected';
        }

        final searchMatch =
            _searchQuery.isEmpty ||
            record.employeeName.toLowerCase().contains(
              _searchQuery.toLowerCase(),
            ) ||
            record.companyId.toLowerCase().contains(_searchQuery.toLowerCase());

        return dateMatch && statusMatch && searchMatch;
      }).toList();
    });
  }

  Future<void> _verifyAttendance(
    AttendanceModel record,
    String status, {
    String? notes,
  }) async {
    if (_isDisposed || !mounted) return;

    try {
      var session = Supabase.instance.client.auth.currentSession;

      if (session == null) {
        final prefs = await SharedPreferences.getInstance();
        final email = prefs.getString('user_email');
        final userId = prefs.getString('user_id');

        if (email != null && userId != null) {
          final credResponse = await Supabase.instance.client
              .from('employee_credentials')
              .select('plain_password')
              .eq('id', userId)
              .maybeSingle();

          if (credResponse != null) {
            final authResponse = await Supabase.instance.client.auth
                .signInWithPassword(
                  email: email,
                  password: credResponse['plain_password'],
                );
            session = authResponse.session;
          }
        }
      }

      if (session == null) {
        final prefs = await SharedPreferences.getInstance();
        final adminId = prefs.getString('user_id');
        if (adminId == null) {
          throw Exception('Not authenticated');
        }

        await Supabase.instance.client
            .from('attendance')
            .update({
              'is_verified': true,
              'verification_status': status,
              'verified_by': adminId,
              'verified_at': DateTime.now().toIso8601String(),
            })
            .eq('id', record.id);

        await Supabase.instance.client.from('verifications').insert({
          'attendance_id': record.id,
          'verified_by': adminId,
          'status': status,
          'notes': notes,
        });

        if (!_isDisposed && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Attendance ${status == 'approved' ? 'approved' : 'rejected'}!',
              ),
              backgroundColor: status == 'approved'
                  ? Colors.green
                  : Colors.orange,
            ),
          );
        }

        await _loadVerifications();
        return;
      }

      await Supabase.instance.client
          .from('attendance')
          .update({
            'is_verified': true,
            'verification_status': status,
            'verified_by': session.user.id,
            'verified_at': DateTime.now().toIso8601String(),
          })
          .eq('id', record.id);

      await Supabase.instance.client.from('verifications').insert({
        'attendance_id': record.id,
        'verified_by': session.user.id,
        'status': status,
        'notes': notes,
      });

      await Supabase.instance.client.from('audit_logs').insert({
        'action_type': 'VERIFY_ATTENDANCE',
        'employee_id': session.user.id,
        'details': {
          'attendance_id': record.id,
          'employee': record.employeeName,
          'status': status,
        },
      });

      if (!_isDisposed && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Attendance ${status == 'approved' ? 'approved' : 'rejected'}!',
            ),
            backgroundColor: status == 'approved'
                ? Colors.green
                : Colors.orange,
          ),
        );
      }

      await _loadVerifications();
    } catch (e) {
      print('Error verifying attendance: $e');
      if (!_isDisposed && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error verifying attendance: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _showVerifyDialog(AttendanceModel record) async {
    if (_isDisposed || !mounted) return;

    final notesController = TextEditingController();
    String? selectedStatus;

    // Use a local variable to track if dialog is still mounted
    bool isDialogActive = true;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: Text('Verify ${record.employeeName}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.blue.shade50,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Date: ${DateFormat('dd/MM/yyyy').format(record.date)}'),
                  Text(
                    'Status: ${_getStatusLabel(record.status).toUpperCase()}',
                  ),
                  if (record.projectName != null)
                    Text('Project: ${record.projectName}'),
                  if (record.projectCode != null)
                    Text('Code: ${record.projectCode}'),
                  if (record.notes != null) Text('Notes: ${record.notes}'),
                  Text('Source: ${record.source}'),
                ],
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              decoration: const InputDecoration(
                labelText: 'Decision',
                border: OutlineInputBorder(),
              ),
              value: selectedStatus,
              items: const [
                DropdownMenuItem(value: 'approved', child: Text('✅ Approve')),
                DropdownMenuItem(value: 'rejected', child: Text('❌ Reject')),
                DropdownMenuItem(
                  value: 'flagged',
                  child: Text('⚠️ Flag for review'),
                ),
              ],
              onChanged: (value) => selectedStatus = value,
              validator: (value) {
                if (value == null) return 'Please select a decision';
                return null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: notesController,
              decoration: const InputDecoration(
                labelText: 'Notes (optional)',
                border: OutlineInputBorder(),
              ),
              maxLines: 3,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              isDialogActive = false;
              Navigator.pop(dialogContext);
            },
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              if (selectedStatus == null) {
                ScaffoldMessenger.of(dialogContext).showSnackBar(
                  const SnackBar(content: Text('Please select a decision')),
                );
                return;
              }
              isDialogActive = false;
              Navigator.pop(dialogContext);
              // Only proceed if the widget is still mounted
              if (!_isDisposed && mounted) {
                await _verifyAttendance(
                  record,
                  selectedStatus!,
                  notes: notesController.text.isNotEmpty
                      ? notesController.text
                      : null,
                );
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.blue,
              foregroundColor: Colors.white,
            ),
            child: const Text('Submit'),
          ),
        ],
      ),
    );
  }

  Future<void> _changeAttendanceStatus(AttendanceModel record) async {
    if (_isDisposed || !mounted) return;

    final statuses = [
      'present',
      'absent',
      'on_project',
      'sick_leave',
      'holiday',
    ];
    String? selectedStatus = record.status;
    bool isDialogActive = true;

    await showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Change Status for ${record.employeeName}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Current status:'),
            Text(
              _getStatusLabel(record.status).toUpperCase(),
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              decoration: const InputDecoration(
                labelText: 'New Status',
                border: OutlineInputBorder(),
              ),
              value: selectedStatus,
              items: statuses.map((status) {
                return DropdownMenuItem(
                  value: status,
                  child: Text(_getStatusLabel(status)),
                );
              }).toList(),
              onChanged: (value) => selectedStatus = value,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              isDialogActive = false;
              Navigator.pop(dialogContext);
            },
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              if (selectedStatus != null) {
                isDialogActive = false;
                Navigator.pop(dialogContext);
                if (!_isDisposed && mounted) {
                  try {
                    await Supabase.instance.client
                        .from('attendance')
                        .update({
                          'status': selectedStatus,
                          'is_verified': true,
                          'verification_status': 'approved',
                        })
                        .eq('id', record.id);

                    if (!_isDisposed && mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Status updated successfully!'),
                          backgroundColor: Colors.green,
                        ),
                      );
                    }
                    await _loadVerifications();
                  } catch (e) {
                    print('Error updating status: $e');
                    if (!_isDisposed && mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Error updating status: $e'),
                          backgroundColor: Colors.red,
                        ),
                      );
                    }
                  }
                }
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange,
              foregroundColor: Colors.white,
            ),
            child: const Text('Update Status'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Verify Attendance'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loadVerifications,
            tooltip: 'Refresh',
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: () async {
                          if (_isDisposed || !mounted) return;
                          final date = await showDatePicker(
                            context: context,
                            initialDate: _selectedDate,
                            firstDate: DateTime(2024, 1, 1),
                            lastDate: DateTime.now(),
                          );
                          if (date != null) {
                            setState(() => _selectedDate = date);
                            _applyFilters();
                          }
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 16,
                          ),
                          decoration: BoxDecoration(
                            border: Border.all(color: Colors.grey.shade300),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.calendar_today, size: 18),
                              const SizedBox(width: 8),
                              Text(
                                DateFormat('dd/MM/yyyy').format(_selectedDate),
                                style: const TextStyle(fontSize: 16),
                              ),
                              const Spacer(),
                              const Icon(Icons.arrow_drop_down, size: 24),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        decoration: const InputDecoration(
                          labelText: 'Status',
                          border: OutlineInputBorder(),
                        ),
                        value: _filterStatus,
                        items: const [
                          DropdownMenuItem(value: 'all', child: Text('All')),
                          DropdownMenuItem(
                            value: 'pending',
                            child: Text('Pending'),
                          ),
                          DropdownMenuItem(
                            value: 'approved',
                            child: Text('Approved'),
                          ),
                          DropdownMenuItem(
                            value: 'rejected',
                            child: Text('Rejected'),
                          ),
                        ],
                        onChanged: (value) {
                          setState(() => _filterStatus = value!);
                          _applyFilters();
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  decoration: InputDecoration(
                    hintText: 'Search by name or company ID...',
                    prefixIcon: const Icon(Icons.search),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    filled: true,
                    fillColor: Colors.grey.shade50,
                  ),
                  onChanged: (value) {
                    setState(() => _searchQuery = value);
                    _applyFilters();
                  },
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0),
            child: Text(
              '${_filteredVerifications.length} records found',
              style: const TextStyle(color: Colors.grey),
            ),
          ),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _filteredVerifications.isEmpty
                ? const Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.check_circle_outline,
                          size: 64,
                          color: Colors.green,
                        ),
                        SizedBox(height: 16),
                        Text(
                          'No pending verifications',
                          style: TextStyle(fontSize: 18, color: Colors.grey),
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(8.0),
                    itemCount: _filteredVerifications.length,
                    itemBuilder: (context, index) {
                      final record = _filteredVerifications[index];
                      return VerificationCard(
                        record: record,
                        onVerify: () => _showVerifyDialog(record),
                        onChangeStatus: () => _changeAttendanceStatus(record),
                        getStatusLabel: _getStatusLabel,
                        getStatusColor: _getStatusColor,
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

// ============================================
// Verification Card Widget
// ============================================

class VerificationCard extends StatelessWidget {
  final AttendanceModel record;
  final VoidCallback onVerify;
  final VoidCallback onChangeStatus;
  final String Function(String) getStatusLabel;
  final Color Function(String) getStatusColor;

  const VerificationCard({
    super.key,
    required this.record,
    required this.onVerify,
    required this.onChangeStatus,
    required this.getStatusLabel,
    required this.getStatusColor,
  });

  @override
  Widget build(BuildContext context) {
    final isPending = record.verificationStatus == 'pending';
    final isApproved = record.verificationStatus == 'approved';
    final isRejected = record.verificationStatus == 'rejected';

    Color statusColor;
    String statusText;
    if (isPending) {
      statusColor = Colors.orange;
      statusText = '⏳ PENDING';
    } else if (isApproved) {
      statusColor = Colors.green;
      statusText = '✅ APPROVED';
    } else {
      statusColor = Colors.red;
      statusText = '❌ REJECTED';
    }

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4.0, horizontal: 8.0),
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: Colors.blue.shade100,
                  child: Text(
                    record.employeeName.isNotEmpty
                        ? record.employeeName[0].toUpperCase()
                        : '?',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        record.employeeName,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                      Text(
                        'ID: ${record.companyId}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.grey,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    statusText,
                    style: TextStyle(
                      color: statusColor,
                      fontWeight: FontWeight.bold,
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  Icons.calendar_today,
                  size: 14,
                  color: Colors.grey.shade600,
                ),
                const SizedBox(width: 4),
                Text(
                  DateFormat('dd/MM/yyyy').format(record.date),
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                ),
                const SizedBox(width: 16),
                Icon(Icons.info_outline, size: 14, color: Colors.grey.shade600),
                const SizedBox(width: 4),
                Text(
                  getStatusLabel(record.status).toUpperCase(),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: getStatusColor(record.status),
                  ),
                ),
                const SizedBox(width: 16),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade200,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    record.source.toUpperCase(),
                    style: const TextStyle(fontSize: 10),
                  ),
                ),
              ],
            ),
            if (record.projectName != null) ...[
              const SizedBox(height: 4),
              Row(
                children: [
                  Icon(
                    Icons.business_center,
                    size: 14,
                    color: Colors.grey.shade600,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '${record.projectName} ${record.projectCode != null ? '(${record.projectCode})' : ''}',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                  ),
                ],
              ),
            ],
            if (record.notes != null) ...[
              const SizedBox(height: 4),
              Row(
                children: [
                  Icon(Icons.note, size: 14, color: Colors.grey.shade600),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      record.notes!,
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey.shade600,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            Divider(color: Colors.grey.shade300),
            Row(
              children: [
                if (isPending) ...[
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: onVerify,
                      icon: const Icon(Icons.verified, size: 18),
                      label: const Text('Verify'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.blue,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onChangeStatus,
                    icon: const Icon(Icons.edit, size: 18),
                    label: Text(isPending ? 'Change' : 'Edit Status'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                    ),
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
