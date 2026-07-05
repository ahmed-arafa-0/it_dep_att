import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';
import 'package:table_calendar/table_calendar.dart';
import '../../models/attendance_model.dart';
import 'user_attendance_history_screen.dart';

class AdminCalendarScreen extends StatefulWidget {
  const AdminCalendarScreen({super.key});

  @override
  State<AdminCalendarScreen> createState() => _AdminCalendarScreenState();
}

class _AdminCalendarScreenState extends State<AdminCalendarScreen> {
  CalendarFormat _calendarFormat = CalendarFormat.month;
  DateTime _focusedDay = DateTime.now();
  DateTime _selectedDay = DateTime.now();
  Map<DateTime, List<AttendanceModel>> _attendanceMap = {};
  bool _isLoading = true;
  List<AttendanceModel> _selectedDayAttendance = [];

  @override
  void initState() {
    super.initState();
    _loadAttendance();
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

  Future<void> _loadAttendance() async {
    setState(() => _isLoading = true);

    try {
      final employeesResponse = await Supabase.instance.client
          .from('profiles')
          .select('id, full_name, company_id')
          .eq('is_active', true);

      final startOfMonth = DateTime(_focusedDay.year, _focusedDay.month, 1);
      final endOfMonth = DateTime(_focusedDay.year, _focusedDay.month + 1, 0);

      final startStr = startOfMonth.toIso8601String().split('T').first;
      final endStr = endOfMonth.toIso8601String().split('T').first;

      final response = await Supabase.instance.client
          .from('attendance')
          .select('''
            *,
            profiles!employee_id (
              full_name,
              company_id
            )
          ''')
          .gte('date', startStr)
          .lte('date', endStr)
          .order('date', ascending: false);

      Map<DateTime, List<AttendanceModel>> tempMap = {};

      for (var json in response) {
        final profile = json['profiles'] as Map<String, dynamic>?;
        final date = DateTime.parse(
          json['date'] ?? DateTime.now().toIso8601String(),
        );
        final dateKey = DateTime(date.year, date.month, date.day);

        final record = AttendanceModel(
          id: json['id'] ?? 0,
          employeeId: json['employee_id'] ?? '',
          companyId: profile?['company_id'] ?? json['company_id'] ?? '',
          employeeName: profile?['full_name'] ?? '',
          date: date,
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

        if (!tempMap.containsKey(dateKey)) {
          tempMap[dateKey] = [];
        }
        tempMap[dateKey]!.add(record);
      }

      setState(() {
        _attendanceMap = tempMap;
        _isLoading = false;
        _updateSelectedDayAttendance();
      });
    } catch (e) {
      print('Error loading attendance: $e');
      setState(() => _isLoading = false);
    }
  }

  void _updateSelectedDayAttendance() {
    final dateKey = DateTime(
      _selectedDay.year,
      _selectedDay.month,
      _selectedDay.day,
    );
    setState(() {
      _selectedDayAttendance = _attendanceMap[dateKey] ?? [];
    });
  }

  void _onDaySelected(DateTime selectedDay, DateTime focusedDay) {
    setState(() {
      _selectedDay = selectedDay;
      _focusedDay = focusedDay;
      _updateSelectedDayAttendance();
    });
  }

  void _onFormatChanged(CalendarFormat format) {
    setState(() {
      _calendarFormat = format;
    });
  }

  void _onPageChanged(DateTime focusedDay) {
    _focusedDay = focusedDay;
    _loadAttendance();
  }

  void _showUserHistory(AttendanceModel record) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => UserAttendanceHistoryScreen(
          employeeId: record.employeeId,
          employeeName: record.employeeName,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Attendance Calendar'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loadAttendance,
            tooltip: 'Refresh',
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                TableCalendar(
                  firstDay: DateTime.utc(2024, 1, 1),
                  lastDay: DateTime.utc(2030, 12, 31),
                  focusedDay: _focusedDay,
                  calendarFormat: _calendarFormat,
                  selectedDayPredicate: (day) {
                    return isSameDay(_selectedDay, day);
                  },
                  onDaySelected: _onDaySelected,
                  onFormatChanged: _onFormatChanged,
                  onPageChanged: _onPageChanged,
                  calendarStyle: const CalendarStyle(
                    todayDecoration: BoxDecoration(
                      color: Colors.blue,
                      shape: BoxShape.circle,
                    ),
                    selectedDecoration: BoxDecoration(
                      color: Colors.orange,
                      shape: BoxShape.circle,
                    ),
                  ),
                  headerStyle: const HeaderStyle(
                    formatButtonVisible: true,
                    titleCentered: true,
                  ),
                  eventLoader: (day) {
                    final dateKey = DateTime(day.year, day.month, day.day);
                    final records = _attendanceMap[dateKey] ?? [];
                    if (records.isNotEmpty) {
                      return records.map((r) => r.status).toList();
                    }
                    return [];
                  },
                  calendarBuilders: CalendarBuilders(
                    markerBuilder: (context, date, events) {
                      if (events.isNotEmpty) {
                        final statuses = events as List<String>;
                        final statusCounts = <String, int>{};
                        for (var status in statuses) {
                          statusCounts[status] =
                              (statusCounts[status] ?? 0) + 1;
                        }

                        return Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: statusCounts.keys.map((status) {
                            return Container(
                              width: 8,
                              height: 8,
                              margin: const EdgeInsets.symmetric(horizontal: 2),
                              decoration: BoxDecoration(
                                color: _getStatusColor(status),
                                shape: BoxShape.circle,
                              ),
                            );
                          }).toList(),
                        );
                      }
                      return null;
                    },
                  ),
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16.0),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _buildLegendItem('Present', Colors.green),
                      _buildLegendItem('Absent', Colors.red),
                      _buildLegendItem('On Project', Colors.blue),
                      _buildLegendItem('Sick Leave', Colors.orange),
                      _buildLegendItem('Holiday', Colors.purple),
                    ],
                  ),
                ),
                const Divider(),
                Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Attendance for ${DateFormat('dd MMM yyyy').format(_selectedDay)}',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      Text(
                        '${_selectedDayAttendance.length} records',
                        style: const TextStyle(color: Colors.grey),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: _selectedDayAttendance.isEmpty
                      ? const Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.today, size: 48, color: Colors.grey),
                              SizedBox(height: 16),
                              Text(
                                'No attendance records for this day',
                                style: TextStyle(color: Colors.grey),
                              ),
                            ],
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.symmetric(horizontal: 8.0),
                          itemCount: _selectedDayAttendance.length,
                          itemBuilder: (context, index) {
                            final record = _selectedDayAttendance[index];
                            return Card(
                              margin: const EdgeInsets.only(bottom: 4),
                              child: InkWell(
                                onTap: () => _showUserHistory(record),
                                borderRadius: BorderRadius.circular(8),
                                child: Padding(
                                  padding: const EdgeInsets.all(12.0),
                                  child: Row(
                                    children: [
                                      CircleAvatar(
                                        backgroundColor: _getStatusColor(
                                          record.status,
                                        ).withOpacity(0.2),
                                        child: Icon(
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
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              record.employeeName,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 14,
                                              ),
                                            ),
                                            Text(
                                              'ID: ${record.companyId} • ${_getStatusLabel(record.status)}',
                                              style: const TextStyle(
                                                fontSize: 12,
                                                color: Colors.grey,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (record.projectName != null)
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 6,
                                                    vertical: 2,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: Colors.blue.shade50,
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                              ),
                                              child: Text(
                                                record.projectName!,
                                                style: const TextStyle(
                                                  fontSize: 10,
                                                  color: Colors.blue,
                                                ),
                                              ),
                                            ),
                                          const SizedBox(width: 8),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 4,
                                            ),
                                            decoration: BoxDecoration(
                                              color: record.isVerified
                                                  ? Colors.green.withOpacity(
                                                      0.2,
                                                    )
                                                  : Colors.orange.withOpacity(
                                                      0.2,
                                                    ),
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                            child: Text(
                                              record.isVerified
                                                  ? '✅ Verified'
                                                  : '⏳ Pending',
                                              style: TextStyle(
                                                fontSize: 10,
                                                color: record.isVerified
                                                    ? Colors.green
                                                    : Colors.orange,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          const Icon(
                                            Icons.chevron_right,
                                            size: 18,
                                            color: Colors.grey,
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
    );
  }

  Widget _buildLegendItem(String label, Color color) {
    return Row(
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(fontSize: 11)),
      ],
    );
  }
}
