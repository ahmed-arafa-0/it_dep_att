import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';
import '../../models/attendance_model.dart';

class UserAttendanceHistoryScreen extends StatefulWidget {
  final String employeeId;
  final String employeeName;

  const UserAttendanceHistoryScreen({
    super.key,
    required this.employeeId,
    required this.employeeName,
  });

  @override
  State<UserAttendanceHistoryScreen> createState() => _UserAttendanceHistoryScreenState();
}

class _UserAttendanceHistoryScreenState extends State<UserAttendanceHistoryScreen> {
  List<AttendanceModel> _history = [];
  bool _isLoading = true;
  DateTime _startDate = DateTime.now().subtract(const Duration(days: 30));
  DateTime _endDate = DateTime.now();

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

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    setState(() => _isLoading = true);

    try {
      final startStr = _startDate.toIso8601String().split('T').first;
      final endStr = _endDate.toIso8601String().split('T').first;

      final response = await Supabase.instance.client
          .from('attendance')
          .select('''
            *,
            profiles!employee_id (
              full_name,
              company_id
            )
          ''')
          .eq('employee_id', widget.employeeId)
          .gte('date', startStr)
          .lte('date', endStr)
          .order('date', ascending: false);

      _history = response.map<AttendanceModel>((json) {
        final profile = json['profiles'] as Map<String, dynamic>?;
        return AttendanceModel(
          id: json['id'] ?? 0,
          employeeId: json['employee_id'] ?? '',
          companyId: profile?['company_id'] ?? json['company_id'] ?? '',
          employeeName: profile?['full_name'] ?? widget.employeeName,
          date: DateTime.parse(json['date'] ?? DateTime.now().toIso8601String()),
          status: json['status'] ?? 'absent',
          projectName: json['project_name'],
          projectCode: json['project_code'],
          notes: json['notes'],
          submittedBy: json['submitted_by'],
          submittedByName: '',
          submittedAt: DateTime.parse(json['submitted_at'] ?? DateTime.now().toIso8601String()),
          source: json['source'] ?? 'employee',
          isVerified: json['is_verified'] ?? false,
          verifiedBy: json['verified_by'],
          verifiedByName: '',
          verificationStatus: json['verification_status'] ?? 'pending',
        );
      }).toList();

      setState(() => _isLoading = false);
    } catch (e) {
      print('Error loading history: $e');
      setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.employeeName} - History'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loadHistory,
            tooltip: 'Refresh',
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () async {
                      final date = await showDatePicker(
                        context: context,
                        initialDate: _startDate,
                        firstDate: DateTime(2024, 1, 1),
                        lastDate: DateTime.now(),
                      );
                      if (date != null) {
                        setState(() => _startDate = date);
                        _loadHistory();
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.grey.shade300),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.calendar_today, size: 16),
                          const SizedBox(width: 8),
                          Text(
                            'From: ${DateFormat('dd/MM/yyyy').format(_startDate)}',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: InkWell(
                    onTap: () async {
                      final date = await showDatePicker(
                        context: context,
                        initialDate: _endDate,
                        firstDate: DateTime(2024, 1, 1),
                        lastDate: DateTime.now(),
                      );
                      if (date != null) {
                        setState(() => _endDate = date);
                        _loadHistory();
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.grey.shade300),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.calendar_today, size: 16),
                          const SizedBox(width: 8),
                          Text(
                            'To: ${DateFormat('dd/MM/yyyy').format(_endDate)}',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0),
            child: Row(
              children: [
                Expanded(
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(8.0),
                      child: Column(
                        children: [
                          const Text('Total Days'),
                          Text(
                            '${_history.length}',
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(8.0),
                      child: Column(
                        children: [
                          const Text('Present'),
                          Text(
                            '${_history.where((h) => h.status == 'present').length}',
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.green),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(8.0),
                      child: Column(
                        children: [
                          const Text('Absent'),
                          Text(
                            '${_history.where((h) => h.status == 'absent').length}',
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.red),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _history.isEmpty
                    ? const Center(
                        child: Text('No records found for this period'),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.all(8.0),
                        itemCount: _history.length,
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
                                            : record.status == 'holiday'
                                                ? Icons.beach_access
                                                : Icons.cancel,
                                color: _getStatusColor(record.status),
                              ),
                              title: Text(
                                '${DateFormat('dd MMM yyyy').format(record.date)} - ${_getStatusLabel(record.status)}',
                              ),
                              subtitle: Text(
                                '${record.isVerified ? '✅ Verified' : '⏳ Pending'}',
                                style: TextStyle(
                                  color: record.isVerified ? Colors.green : Colors.orange,
                                ),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (record.projectName != null)
                                    Text(
                                      record.projectName!,
                                      style: const TextStyle(fontSize: 10, color: Colors.grey),
                                    ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: record.verificationStatus == 'approved'
                                          ? Colors.green.withOpacity(0.2)
                                          : record.verificationStatus == 'rejected'
                                              ? Colors.red.withOpacity(0.2)
                                              : Colors.orange.withOpacity(0.2),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Text(
                                      record.verificationStatus.toUpperCase(),
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: record.verificationStatus == 'approved'
                                            ? Colors.green
                                            : record.verificationStatus == 'rejected'
                                                ? Colors.red
                                                : Colors.orange,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              isThreeLine: false,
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