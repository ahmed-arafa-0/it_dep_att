import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../models/attendance_model.dart';

class BulkActionsScreen extends StatefulWidget {
  const BulkActionsScreen({super.key});

  @override
  State<BulkActionsScreen> createState() => _BulkActionsScreenState();
}

class _BulkActionsScreenState extends State<BulkActionsScreen> {
  List<AttendanceModel> _pendingRecords = [];
  List<AttendanceModel> _selectedRecords = [];
  bool _isLoading = true;
  bool _isDisposed = false;
  bool _selectAll = false;
  DateTime _selectedDate = DateTime.now();

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _loadPendingRecords();
  }

  Future<void> _loadPendingRecords() async {
    if (_isDisposed) return;
    setState(() => _isLoading = true);

    try {
      final dateStr = _selectedDate.toIso8601String().split('T').first;

      final response = await Supabase.instance.client
          .from('attendance')
          .select('''
            *,
            profiles!employee_id (
              full_name,
              company_id
            )
          ''')
          .eq('date', dateStr)
          .eq('is_verified', false)
          .eq('verification_status', 'pending')
          .order('submitted_at', ascending: false);

      if (_isDisposed) return;

      _pendingRecords = response.map<AttendanceModel>((json) {
        final profile = json['profiles'] as Map<String, dynamic>?;
        return AttendanceModel(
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
        );
      }).toList();

      _selectedRecords = [];
      _selectAll = false;
    } catch (e) {
      print('Error loading pending records: $e');
      if (!_isDisposed && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error loading records: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (!_isDisposed && mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _toggleSelectAll() {
    setState(() {
      _selectAll = !_selectAll;
      if (_selectAll) {
        _selectedRecords = List.from(_pendingRecords);
      } else {
        _selectedRecords = [];
      }
    });
  }

  void _toggleSelectRecord(AttendanceModel record) {
    setState(() {
      if (_selectedRecords.contains(record)) {
        _selectedRecords.remove(record);
      } else {
        _selectedRecords.add(record);
      }
      _selectAll = _selectedRecords.length == _pendingRecords.length;
    });
  }

  Future<void> _bulkVerify(String status) async {
    if (_selectedRecords.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select at least one record'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          '${status == 'approved' ? 'Approve' : 'Reject'} ${_selectedRecords.length} Records?',
        ),
        content: Text(
          'Are you sure you want to ${status == 'approved' ? 'approve' : 'reject'} ${_selectedRecords.length} attendance records?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: status == 'approved' ? Colors.green : Colors.red,
              foregroundColor: Colors.white,
            ),
            child: Text(status == 'approved' ? 'Approve All' : 'Reject All'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      if (_isDisposed) return;
      setState(() => _isLoading = true);

      try {
        // The app doesn't use Supabase Auth sessions for identity -- the
        // logged-in admin's id lives in local prefs (set at login).
        final prefs = await SharedPreferences.getInstance();
        final adminId = prefs.getString('user_id');
        if (adminId == null) {
          throw Exception('Not authenticated');
        }

        final ids = _selectedRecords.map((r) => r.id).toList();

        // Update each record individually
        for (var id in ids) {
          await Supabase.instance.client
              .from('attendance')
              .update({
                'is_verified': true,
                'verification_status': status,
                'verified_by': adminId,
                'verified_at': DateTime.now().toIso8601String(),
              })
              .eq('id', id);
        }

        // Create verification records
        for (var record in _selectedRecords) {
          await Supabase.instance.client.from('verifications').insert({
            'attendance_id': record.id,
            'verified_by': adminId,
            'status': status,
            'notes': 'Bulk ${status == 'approved' ? 'approval' : 'rejection'}',
          });
        }

        // Log the action
        await Supabase.instance.client.from('audit_logs').insert({
          'action_type': 'BULK_VERIFY',
          'employee_id': adminId,
          'details': {'count': _selectedRecords.length, 'status': status},
        });

        if (!_isDisposed && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                '${_selectedRecords.length} records ${status == 'approved' ? 'approved' : 'rejected'}!',
              ),
              backgroundColor: Colors.green,
            ),
          );
        }

        await _loadPendingRecords();
      } catch (e) {
        print('Error in bulk verify: $e');
        if (!_isDisposed && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
          );
        }
      } finally {
        if (!_isDisposed && mounted) {
          setState(() => _isLoading = false);
        }
      }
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
      case 'holiday':
        return 'Holiday';
      default:
        return status;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Bulk Actions (${_pendingRecords.length} Pending)'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loadPendingRecords,
            tooltip: 'Refresh',
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                // Date Picker
                Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Row(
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
                              setState(() => _selectedDate = date);
                              _loadPendingRecords();
                            }
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              border: Border.all(color: Colors.grey.shade300),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.calendar_today, size: 16),
                                const SizedBox(width: 8),
                                Text(
                                  DateFormat(
                                    'EEEE, dd MMM yyyy',
                                  ).format(_selectedDate),
                                  style: const TextStyle(fontSize: 14),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (_pendingRecords.isNotEmpty)
                        Text(
                          '${_pendingRecords.length} pending',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: Colors.orange,
                          ),
                        ),
                    ],
                  ),
                ),

                // Select All
                if (_pendingRecords.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16.0),
                    child: CheckboxListTile(
                      value: _selectAll,
                      onChanged: (value) => _toggleSelectAll(),
                      title: const Text(
                        'Select All',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      subtitle: Text(
                        '${_selectedRecords.length} of ${_pendingRecords.length} selected',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.grey,
                        ),
                      ),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                    ),
                  ),

                // Bulk Action Buttons
                if (_pendingRecords.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16.0,
                      vertical: 8.0,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: _selectedRecords.isEmpty
                                ? null
                                : () => _bulkVerify('approved'),
                            icon: const Icon(Icons.check_circle, size: 18),
                            label: Text(
                              'Approve (${_selectedRecords.length})',
                              style: const TextStyle(fontSize: 13),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.green,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: _selectedRecords.isEmpty
                                ? null
                                : () => _bulkVerify('rejected'),
                            icon: const Icon(Icons.cancel, size: 18),
                            label: Text(
                              'Reject (${_selectedRecords.length})',
                              style: const TextStyle(fontSize: 13),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.red,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 4),
                ],

                // Record List
                Expanded(
                  child: _pendingRecords.isEmpty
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
                                style: TextStyle(
                                  fontSize: 18,
                                  color: Colors.grey,
                                ),
                              ),
                              SizedBox(height: 8),
                              Text(
                                'All attendance records are verified!',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.grey,
                                ),
                              ),
                            ],
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.all(8.0),
                          itemCount: _pendingRecords.length,
                          itemBuilder: (context, index) {
                            final record = _pendingRecords[index];
                            final isSelected = _selectedRecords.contains(
                              record,
                            );
                            return Card(
                              margin: const EdgeInsets.only(bottom: 4),
                              child: CheckboxListTile(
                                value: isSelected,
                                onChanged: (value) {
                                  _toggleSelectRecord(record);
                                },
                                title: Text(
                                  record.employeeName,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                subtitle: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('ID: ${record.companyId}'),
                                    Text(
                                      'Status: ${_getStatusLabel(record.status).toUpperCase()}',
                                      style: TextStyle(
                                        color: record.status == 'present'
                                            ? Colors.green
                                            : record.status == 'on_project'
                                            ? Colors.blue
                                            : record.status == 'sick_leave'
                                            ? Colors.orange
                                            : Colors.red,
                                      ),
                                    ),
                                    if (record.projectName != null)
                                      Text('Project: ${record.projectName}'),
                                    Text(
                                      'Submitted: ${DateFormat('HH:mm').format(record.submittedAt)}',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: Colors.grey,
                                      ),
                                    ),
                                  ],
                                ),
                                secondary: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.orange.withOpacity(0.2),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    record.source.toUpperCase(),
                                    style: const TextStyle(
                                      fontSize: 10,
                                      color: Colors.orange,
                                    ),
                                  ),
                                ),
                                isThreeLine: true,
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
    );
  }
}
