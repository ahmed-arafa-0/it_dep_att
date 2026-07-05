import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';
import 'package:fl_chart/fl_chart.dart';
import '../../models/attendance_model.dart';

class DashboardAnalyticsScreen extends StatefulWidget {
  const DashboardAnalyticsScreen({super.key});

  @override
  State<DashboardAnalyticsScreen> createState() =>
      _DashboardAnalyticsScreenState();
}

class _DashboardAnalyticsScreenState extends State<DashboardAnalyticsScreen> {
  bool _isLoading = true;
  bool _isDisposed = false;

  // Date range
  DateTime _startDate = DateTime.now().subtract(const Duration(days: 30));
  DateTime _endDate = DateTime.now();

  // Data
  List<AttendanceModel> _records = [];
  Map<String, int> _statusCounts = {};
  Map<String, Map<String, int>> _dailyStats = {};

  // Summary stats
  int _totalRecords = 0;
  int _presentCount = 0;
  int _absentCount = 0;
  int _onProjectCount = 0;
  int _sickLeaveCount = 0;
  int _holidayCount = 0;
  double _attendanceRate = 0.0;

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _loadData();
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

  Future<void> _loadData() async {
    if (_isDisposed) return;
    setState(() => _isLoading = true);

    try {
      final startStr = _startDate.toIso8601String().split('T').first;
      final endStr = _endDate.toIso8601String().split('T').first;

      // Get excluded employees
      final excludedResponse = await Supabase.instance.client
          .from('profiles')
          .select('id')
          .eq('exclude_from_reports', true);
      final excludedIds = excludedResponse
          .map<String>((e) => e['id'] as String)
          .toList();

      // Get attendance records - REMOVED department from select
      var request = Supabase.instance.client
          .from('attendance')
          .select('''
            *,
            profiles!employee_id (
              full_name,
              company_id
            )
          ''')
          .gte('date', startStr)
          .lte('date', endStr);

      if (excludedIds.isNotEmpty) {
        request = request.not('employee_id', 'in', excludedIds);
      }

      final response = await request.order('date', ascending: true);

      if (_isDisposed) return;

      _records = response.map<AttendanceModel>((json) {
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

      _calculateStats();
    } catch (e) {
      print('Error loading analytics data: $e');
      if (!_isDisposed && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error loading data: $e'),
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

  void _calculateStats() {
    _statusCounts = {};
    _dailyStats = {};
    _totalRecords = _records.length;
    _presentCount = 0;
    _absentCount = 0;
    _onProjectCount = 0;
    _sickLeaveCount = 0;
    _holidayCount = 0;

    for (var record in _records) {
      _statusCounts[record.status] = (_statusCounts[record.status] ?? 0) + 1;

      final dateKey = DateFormat('yyyy-MM-dd').format(record.date);
      if (!_dailyStats.containsKey(dateKey)) {
        _dailyStats[dateKey] = {};
      }
      _dailyStats[dateKey]![record.status] =
          (_dailyStats[dateKey]![record.status] ?? 0) + 1;

      switch (record.status) {
        case 'present':
          _presentCount++;
          break;
        case 'absent':
          _absentCount++;
          break;
        case 'on_project':
          _onProjectCount++;
          break;
        case 'sick_leave':
          _sickLeaveCount++;
          break;
        case 'holiday':
          _holidayCount++;
          break;
      }
    }

    final totalWorkDays = _records.length;
    final totalPresent = _presentCount + _onProjectCount;
    _attendanceRate = totalWorkDays > 0
        ? (totalPresent / totalWorkDays) * 100
        : 0;

    final sortedKeys = _dailyStats.keys.toList()..sort();
    final sortedDailyStats = <String, Map<String, int>>{};
    for (var key in sortedKeys) {
      sortedDailyStats[key] = _dailyStats[key]!;
    }
    _dailyStats = sortedDailyStats;
  }

  List<PieChartSectionData> _buildPieChartSections() {
    final colors = [
      Colors.green,
      Colors.red,
      Colors.blue,
      Colors.orange,
      Colors.purple,
    ];
    final values = [
      _presentCount,
      _absentCount,
      _onProjectCount,
      _sickLeaveCount,
      _holidayCount,
    ];
    final total = values.reduce((a, b) => a + b);

    List<PieChartSectionData> sections = [];
    for (int i = 0; i < values.length; i++) {
      if (values[i] > 0) {
        final percentage = total > 0 ? (values[i] / total * 100) : 0;
        sections.add(
          PieChartSectionData(
            color: colors[i],
            value: values[i].toDouble(),
            title: '${percentage.toStringAsFixed(1)}%',
            radius: 60,
            titleStyle: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
        );
      }
    }
    return sections;
  }

  List<BarChartGroupData> _buildBarChartData() {
    final days = _dailyStats.keys.toList();
    if (days.length > 14) {
      days.removeRange(0, days.length - 14);
    }

    return days.asMap().entries.map((entry) {
      final index = entry.key;
      final dateKey = entry.value;
      final dayData = _dailyStats[dateKey] ?? {};

      final present = dayData['present'] ?? 0;
      final absent = dayData['absent'] ?? 0;
      final onProject = dayData['on_project'] ?? 0;
      final sickLeave = dayData['sick_leave'] ?? 0;
      final holiday = dayData['holiday'] ?? 0;

      return BarChartGroupData(
        x: index,
        barRods: [
          BarChartRodData(
            toY: present.toDouble(),
            color: Colors.green,
            width: 6,
          ),
          BarChartRodData(toY: absent.toDouble(), color: Colors.red, width: 6),
          BarChartRodData(
            toY: onProject.toDouble(),
            color: Colors.blue,
            width: 6,
          ),
          BarChartRodData(
            toY: sickLeave.toDouble(),
            color: Colors.orange,
            width: 6,
          ),
          BarChartRodData(
            toY: holiday.toDouble(),
            color: Colors.purple,
            width: 6,
          ),
        ],
      );
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Dashboard Analytics'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loadData,
            tooltip: 'Refresh',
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
                  // Date Range Selector
                  Card(
                    child: Padding(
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
                                  _loadData();
                                }
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 12,
                                ),
                                decoration: BoxDecoration(
                                  border: Border.all(
                                    color: Colors.grey.shade300,
                                  ),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.calendar_today, size: 16),
                                    const SizedBox(width: 8),
                                    Text(
                                      'From: ${DateFormat('dd/MM/yyyy').format(_startDate)}',
                                      style: const TextStyle(fontSize: 13),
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
                                  _loadData();
                                }
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 12,
                                ),
                                decoration: BoxDecoration(
                                  border: Border.all(
                                    color: Colors.grey.shade300,
                                  ),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.calendar_today, size: 16),
                                    const SizedBox(width: 8),
                                    Text(
                                      'To: ${DateFormat('dd/MM/yyyy').format(_endDate)}',
                                      style: const TextStyle(fontSize: 13),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 16),

                  // Summary Cards
                  Row(
                    children: [
                      Expanded(
                        child: _buildSummaryCard(
                          'Total Records',
                          '$_totalRecords',
                          Icons.receipt_long,
                          Colors.blue,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildSummaryCard(
                          'Attendance Rate',
                          '${_attendanceRate.toStringAsFixed(1)}%',
                          Icons.trending_up,
                          _attendanceRate > 80 ? Colors.green : Colors.orange,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _buildSummaryCard(
                          'Present',
                          '$_presentCount',
                          Icons.check_circle,
                          Colors.green,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildSummaryCard(
                          'Absent',
                          '$_absentCount',
                          Icons.cancel,
                          Colors.red,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _buildSummaryCard(
                          'On Project',
                          '$_onProjectCount',
                          Icons.business_center,
                          Colors.blue,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildSummaryCard(
                          'Sick Leave',
                          '$_sickLeaveCount',
                          Icons.sick,
                          Colors.orange,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _buildSummaryCard(
                          'Holiday',
                          '$_holidayCount',
                          Icons.beach_access,
                          Colors.purple,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildSummaryCard(
                          'Total Days',
                          '${_dailyStats.length}',
                          Icons.calendar_month,
                          Colors.teal,
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 24),

                  // Pie Chart
                  const Text(
                    'Status Distribution',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: SizedBox(
                        height: 250,
                        child: PieChart(
                          PieChartData(
                            sections: _buildPieChartSections(),
                            sectionsSpace: 2,
                            centerSpaceRadius: 40,
                          ),
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(height: 16),

                  // Legend
                  Wrap(
                    spacing: 16,
                    runSpacing: 8,
                    children: [
                      _buildLegendItem('Present', Colors.green, _presentCount),
                      _buildLegendItem('Absent', Colors.red, _absentCount),
                      _buildLegendItem(
                        'On Project',
                        Colors.blue,
                        _onProjectCount,
                      ),
                      _buildLegendItem(
                        'Sick Leave',
                        Colors.orange,
                        _sickLeaveCount,
                      ),
                      _buildLegendItem('Holiday', Colors.purple, _holidayCount),
                    ],
                  ),

                  const SizedBox(height: 24),

                  // Bar Chart (Daily Trend)
                  const Text(
                    'Daily Trend (Last 14 Days)',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: SizedBox(
                        height: 250,
                        child: BarChart(
                          BarChartData(
                            alignment: BarChartAlignment.spaceAround,
                            maxY: _getMaxDailyValue(),
                            titlesData: FlTitlesData(
                              leftTitles: AxisTitles(
                                sideTitles: SideTitles(
                                  showTitles: true,
                                  reservedSize: 40,
                                ),
                              ),
                              bottomTitles: AxisTitles(
                                sideTitles: SideTitles(
                                  showTitles: true,
                                  reservedSize: 40,
                                  getTitlesWidget: (value, meta) {
                                    final days = _dailyStats.keys.toList();
                                    if (days.length > 14) {
                                      days.removeRange(0, days.length - 14);
                                    }
                                    if (value.toInt() < days.length) {
                                      final date = DateTime.parse(
                                        days[value.toInt()],
                                      );
                                      return SideTitleWidget(
                                        axisSide: meta.axisSide,
                                        child: Text(
                                          DateFormat('dd').format(date),
                                          style: const TextStyle(fontSize: 10),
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
                            barGroups: _buildBarChartData(),
                          ),
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(height: 16),

                  // Status Summary Table
                  const Text(
                    'Status Summary',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Column(
                        children: [
                          _buildStatusRow(
                            'Present',
                            _presentCount,
                            Colors.green,
                          ),
                          const Divider(),
                          _buildStatusRow('Absent', _absentCount, Colors.red),
                          const Divider(),
                          _buildStatusRow(
                            'On Project',
                            _onProjectCount,
                            Colors.blue,
                          ),
                          const Divider(),
                          _buildStatusRow(
                            'Sick Leave',
                            _sickLeaveCount,
                            Colors.orange,
                          ),
                          const Divider(),
                          _buildStatusRow(
                            'Holiday',
                            _holidayCount,
                            Colors.purple,
                          ),
                          const Divider(),
                          _buildStatusRow(
                            'Total',
                            _totalRecords,
                            Colors.grey.shade700,
                            bold: true,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildSummaryCard(
    String title,
    String value,
    IconData icon,
    Color color,
  ) {
    return Card(
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 16, color: color),
                const SizedBox(width: 4),
                Text(
                  title,
                  style: TextStyle(fontSize: 10, color: Colors.grey.shade600),
                ),
              ],
            ),
            const SizedBox(height: 4),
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
    );
  }

  Widget _buildLegendItem(String label, Color color, int count) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text('$label ($count)', style: const TextStyle(fontSize: 12)),
      ],
    );
  }

  Widget _buildStatusRow(
    String label,
    int count,
    Color color, {
    bool bold = false,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          children: [
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                fontWeight: bold ? FontWeight.bold : FontWeight.normal,
                fontSize: bold ? 14 : 13,
              ),
            ),
          ],
        ),
        Text(
          count.toString(),
          style: TextStyle(
            fontWeight: bold ? FontWeight.bold : FontWeight.normal,
            fontSize: bold ? 14 : 13,
            color: color,
          ),
        ),
      ],
    );
  }

  double _getMaxDailyValue() {
    double max = 0;
    for (var dayData in _dailyStats.values) {
      final total = dayData.values.reduce((a, b) => a + b);
      if (total > max) max = total.toDouble();
    }
    return max + 2;
  }
}
