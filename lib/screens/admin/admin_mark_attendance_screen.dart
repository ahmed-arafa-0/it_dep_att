import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../services/notification_service.dart';

class AdminMarkAttendanceScreen extends StatefulWidget {
  const AdminMarkAttendanceScreen({super.key});

  @override
  State<AdminMarkAttendanceScreen> createState() =>
      _AdminMarkAttendanceScreenState();
}

class _AdminMarkAttendanceScreenState extends State<AdminMarkAttendanceScreen> {
  List<Map<String, dynamic>> _employees = [];
  List<Map<String, dynamic>> _filteredEmployees = [];
  Map<String, String> _selectedStatuses = {};
  Map<String, String> _selectedProjects = {};
  Map<String, String> _selectedProjectCodes = {};
  Map<String, String> _selectedNotes = {};
  bool _isLoading = true;
  bool _isSaving = false;
  bool _isDisposed = false;
  DateTime _selectedDate = DateTime.now();
  String _searchQuery = '';
  bool _showAllEmployees = true;
  List<String> _excludedEmployeeIds = [];
  List<String> _allEmployeeIds = [];

  final List<String> _statusOptions = [
    'present',
    'absent',
    'on_project',
    'sick_leave',
    'holiday',
  ];

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _loadEmployees();
    _loadExcludedEmployees();
  }

  Future<void> _loadExcludedEmployees() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final excluded = prefs.getStringList('excluded_employees_mark') ?? [];
      setState(() {
        _excludedEmployeeIds = excluded;
      });
    } catch (e) {
      print('Error loading excluded employees: $e');
    }
  }

  Future<void> _saveExcludedEmployees() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        'excluded_employees_mark',
        _excludedEmployeeIds,
      );
    } catch (e) {
      print('Error saving excluded employees: $e');
    }
  }

  Future<void> _loadEmployees() async {
    if (_isDisposed) return;
    setState(() => _isLoading = true);

    try {
      // Get active employees NOT excluded from reports
      final response = await Supabase.instance.client
          .from('profiles')
          .select('id, full_name, company_id, exclude_from_reports')
          .eq('is_active', true)
          .eq('exclude_from_reports', false)
          .order('full_name');

      if (_isDisposed) return;

      final employees = List<Map<String, dynamic>>.from(response);
      _allEmployeeIds = employees.map((e) => e['id'] as String).toList();

      setState(() {
        _employees = employees;
        _applyEmployeeFilter();
        _isLoading = false;
      });

      await _loadExistingAttendance();
    } catch (e) {
      print('Error loading employees: $e');
      if (!_isDisposed) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _applyEmployeeFilter() {
    if (_isDisposed) return;
    setState(() {
      if (_showAllEmployees) {
        _filteredEmployees = List.from(_employees);
      } else {
        _filteredEmployees = _employees.where((employee) {
          return !_excludedEmployeeIds.contains(employee['id']);
        }).toList();
      }
      // Apply search filter
      if (_searchQuery.isNotEmpty) {
        final searchLower = _searchQuery.toLowerCase();
        _filteredEmployees = _filteredEmployees.where((employee) {
          return employee['full_name'].toLowerCase().contains(searchLower) ||
              employee['company_id'].toLowerCase().contains(searchLower);
        }).toList();
      }
    });
  }

  Future<void> _loadExistingAttendance() async {
    if (_isDisposed) return;
    try {
      final dateStr = _selectedDate.toIso8601String().split('T').first;

      final response = await Supabase.instance.client
          .from('attendance')
          .select()
          .eq('date', dateStr);

      if (_isDisposed) return;

      final Map<String, String> statuses = {};
      final Map<String, String> projects = {};
      final Map<String, String> projectCodes = {};
      final Map<String, String> notes = {};

      for (var employee in _employees) {
        final employeeId = employee['id'];
        Map<String, dynamic>? existing;
        try {
          existing = response.firstWhere(
            (item) => item['employee_id'] == employeeId,
          );
        } catch (_) {
          existing = null;
        }

        if (existing != null) {
          statuses[employeeId] = existing['status'] ?? 'absent';
          projects[employeeId] = existing['project_name'] ?? '';
          projectCodes[employeeId] = existing['project_code'] ?? '';
          notes[employeeId] = existing['notes'] ?? '';
        } else {
          statuses[employeeId] = 'absent';
          projects[employeeId] = '';
          projectCodes[employeeId] = '';
          notes[employeeId] = '';
        }
      }

      if (!_isDisposed) {
        setState(() {
          _selectedStatuses = statuses;
          _selectedProjects = projects;
          _selectedProjectCodes = projectCodes;
          _selectedNotes = notes;
        });
      }
    } catch (e) {
      print('Error loading attendance: $e');
    }
  }

  void _filterEmployees(String query) {
    if (_isDisposed) return;
    setState(() {
      _searchQuery = query;
      _applyEmployeeFilter();
    });
  }

  void _toggleEmployeeExclusion(String employeeId) {
    if (_isDisposed) return;
    setState(() {
      if (_excludedEmployeeIds.contains(employeeId)) {
        _excludedEmployeeIds.remove(employeeId);
      } else {
        _excludedEmployeeIds.add(employeeId);
      }
      _saveExcludedEmployees();
      _applyEmployeeFilter();
    });
  }

  void _previousDay() {
    if (_isDisposed) return;
    setState(() {
      _selectedDate = _selectedDate.subtract(const Duration(days: 1));
    });
    _loadExistingAttendance();
  }

  void _nextDay() {
    if (_isDisposed) return;
    final tomorrow = _selectedDate.add(const Duration(days: 1));
    if (tomorrow.isBefore(DateTime.now()) ||
        tomorrow.isAtSameMomentAs(DateTime.now())) {
      setState(() {
        _selectedDate = tomorrow;
      });
      _loadExistingAttendance();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cannot select future dates!'),
          backgroundColor: Colors.orange,
        ),
      );
    }
  }

  // ============================================
  // MARK ALL PRESENT
  // ============================================
  void _markAllPresent() {
    if (_isDisposed) return;
    setState(() {
      for (var employee in _employees) {
        _selectedStatuses[employee['id']] = 'present';
        _selectedProjects[employee['id']] = '';
        _selectedProjectCodes[employee['id']] = '';
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('✅ All employees marked as Present!'),
        backgroundColor: Colors.green,
      ),
    );
  }

  // ============================================
  // MARK ALL HOLIDAY
  // ============================================
  void _markAllHoliday() {
    if (_isDisposed) return;
    setState(() {
      for (var employee in _employees) {
        _selectedStatuses[employee['id']] = 'holiday';
        _selectedProjects[employee['id']] = '';
        _selectedProjectCodes[employee['id']] = '';
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('🏖️ All employees marked as Holiday!'),
        backgroundColor: Colors.purple,
      ),
    );
  }

  Future<void> _saveAttendance() async {
    if (_isDisposed) return;
    setState(() => _isSaving = true);

    try {
      final session = Supabase.instance.client.auth.currentSession;
      String adminId;

      if (session != null) {
        adminId = session.user.id;
      } else {
        final prefs = await SharedPreferences.getInstance();
        final userId = prefs.getString('user_id');
        if (userId == null) {
          throw Exception('Not authenticated');
        }
        adminId = userId;
      }

      final dateStr = _selectedDate.toIso8601String().split('T').first;

      for (var employee in _employees) {
        final employeeId = employee['id'];
        final status = _selectedStatuses[employeeId] ?? 'absent';
        final projectName = _selectedProjects[employeeId] ?? '';
        final projectCode = _selectedProjectCodes[employeeId] ?? '';
        final notes = _selectedNotes[employeeId] ?? '';

        Map<String, dynamic>? existing;
        try {
          final response = await Supabase.instance.client
              .from('attendance')
              .select()
              .eq('employee_id', employeeId)
              .eq('date', dateStr)
              .maybeSingle();
          existing = response;
        } catch (_) {
          existing = null;
        }

        if (existing != null) {
          await Supabase.instance.client
              .from('attendance')
              .update({
                'status': status,
                'project_name': status == 'on_project' ? projectName : null,
                'project_code': status == 'on_project' ? projectCode : null,
                'notes': notes.isNotEmpty ? notes : null,
                'submitted_by': adminId,
                'source': 'admin',
                'is_verified': true,
                'verification_status': 'approved',
              })
              .eq('id', existing['id']);
        } else {
          await Supabase.instance.client.from('attendance').insert({
            'employee_id': employeeId,
            'company_id': employee['company_id'],
            'date': dateStr,
            'status': status,
            'project_name': status == 'on_project' ? projectName : null,
            'project_code': status == 'on_project' ? projectCode : null,
            'notes': notes.isNotEmpty ? notes : null,
            'submitted_by': adminId,
            'source': 'admin',
            'is_verified': true,
            'verification_status': 'approved',
          });
        }
      }

      // If the admin just saved TODAY's attendance, stop the hourly
      // Windows reminder from firing again for the rest of today.
      final todayStr = DateTime.now().toIso8601String().split('T').first;
      if (dateStr == todayStr) {
        await NotificationService().markTodayAttendanceVerified();
      }

      if (!_isDisposed && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Attendance saved successfully!'),
            backgroundColor: Colors.green,
          ),
        );
      }

      await _loadExistingAttendance();
    } catch (e) {
      print('Error saving attendance: $e');
      if (!_isDisposed && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error saving attendance: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (!_isDisposed && mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  void _markAll(String status) {
    if (_isDisposed) return;
    setState(() {
      for (var employee in _employees) {
        _selectedStatuses[employee['id']] = status;
        if (status != 'on_project') {
          _selectedProjects[employee['id']] = '';
          _selectedProjectCodes[employee['id']] = '';
        }
      }
    });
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

  @override
  Widget build(BuildContext context) {
    final isWeekend = _selectedDate.weekday == 5;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Mark Attendance'),
        actions: [
          // Mark All Present button
          IconButton(
            icon: const Icon(Icons.check_circle, color: Colors.green),
            onPressed: _markAllPresent,
            tooltip: 'Mark All Present',
          ),
          // Mark All Holiday button
          IconButton(
            icon: const Icon(Icons.beach_access, color: Colors.purple),
            onPressed: _markAllHoliday,
            tooltip: 'Mark All Holiday',
          ),
          if (isWeekend)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.purple.shade100,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text(
                'Weekend',
                style: TextStyle(
                  color: Colors.purple,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          IconButton(
            icon: const Icon(Icons.save),
            onPressed: _isSaving ? null : _saveAttendance,
            tooltip: 'Save All',
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                // Date Picker & Controls
                Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.chevron_left),
                            onPressed: _previousDay,
                            tooltip: 'Previous Day',
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            flex: 2,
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
                                  await _loadExistingAttendance();
                                }
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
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
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        DateFormat(
                                          'EEEE, dd MMM yyyy',
                                        ).format(_selectedDate),
                                        style: const TextStyle(fontSize: 12),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    const Icon(Icons.arrow_drop_down, size: 20),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          IconButton(
                            icon: const Icon(Icons.chevron_right),
                            onPressed: _nextDay,
                            tooltip: 'Next Day',
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                          ),
                          const SizedBox(width: 8),
                          // Quick Actions
                          PopupMenuButton<String>(
                            icon: const Icon(Icons.more_vert, size: 20),
                            onSelected: (value) {
                              if (value == 'present') {
                                _markAll('present');
                              } else if (value == 'absent') {
                                _markAll('absent');
                              } else if (value == 'holiday') {
                                _markAll('holiday');
                              }
                            },
                            itemBuilder: (context) => [
                              const PopupMenuItem(
                                value: 'present',
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.check_circle,
                                      color: Colors.green,
                                      size: 18,
                                    ),
                                    SizedBox(width: 8),
                                    Text('Mark All Present'),
                                  ],
                                ),
                              ),
                              const PopupMenuItem(
                                value: 'absent',
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.cancel,
                                      color: Colors.red,
                                      size: 18,
                                    ),
                                    SizedBox(width: 8),
                                    Text('Mark All Absent'),
                                  ],
                                ),
                              ),
                              const PopupMenuItem(
                                value: 'holiday',
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.beach_access,
                                      color: Colors.purple,
                                      size: 18,
                                    ),
                                    SizedBox(width: 8),
                                    Text('Mark All Holiday'),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(width: 4),
                          // Show/Hide Excluded Toggle
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text('All', style: TextStyle(fontSize: 11)),
                              Switch(
                                value: _showAllEmployees,
                                onChanged: (value) {
                                  setState(() {
                                    _showAllEmployees = value;
                                    _applyEmployeeFilter();
                                  });
                                },
                                activeColor: Colors.blue,
                                materialTapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                              ),
                              const Text(
                                'Filter',
                                style: TextStyle(fontSize: 11),
                              ),
                            ],
                          ),
                        ],
                      ),
                      if (isWeekend)
                        Container(
                          margin: const EdgeInsets.only(top: 8),
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.purple.shade50,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Colors.purple.shade200),
                          ),
                          child: const Row(
                            children: [
                              Icon(
                                Icons.weekend,
                                color: Colors.purple,
                                size: 16,
                              ),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Friday is a weekend day. Only mark if employees worked.',
                                  style: TextStyle(
                                    color: Colors.purple,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                // Search
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16.0),
                  child: TextField(
                    decoration: InputDecoration(
                      hintText: 'Search employees...',
                      prefixIcon: const Icon(Icons.search, size: 18),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      filled: true,
                      fillColor: Colors.grey.shade50,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      isDense: true,
                    ),
                    onChanged: _filterEmployees,
                  ),
                ),
                const SizedBox(height: 4),
                // Legend
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16.0),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 2,
                    alignment: WrapAlignment.center,
                    children: [
                      _buildLegendItem('Present', Colors.green),
                      _buildLegendItem('Absent', Colors.red),
                      _buildLegendItem('On Project', Colors.blue),
                      _buildLegendItem('Sick Leave', Colors.orange),
                      _buildLegendItem('Holiday', Colors.purple),
                      const Text('•', style: TextStyle(fontSize: 12)),
                      Text(
                        '${_filteredEmployees.length} employees',
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.grey,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                // Employee List
                Expanded(
                  child: _filteredEmployees.isEmpty
                      ? const Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.people_outline,
                                size: 48,
                                color: Colors.grey,
                              ),
                              SizedBox(height: 16),
                              Text(
                                'No employees found',
                                style: TextStyle(color: Colors.grey),
                              ),
                            ],
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.all(8.0),
                          itemCount: _filteredEmployees.length,
                          itemBuilder: (context, index) {
                            final employee = _filteredEmployees[index];
                            final employeeId = employee['id'];
                            final isExcluded = _excludedEmployeeIds.contains(
                              employeeId,
                            );

                            return Card(
                              margin: const EdgeInsets.only(bottom: 4),
                              child: Padding(
                                padding: const EdgeInsets.all(10.0),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.center,
                                      children: [
                                        CircleAvatar(
                                          radius: 16,
                                          backgroundColor: isExcluded
                                              ? Colors.grey.shade300
                                              : Colors.blue.shade100,
                                          child: Text(
                                            employee['full_name'][0]
                                                .toUpperCase(),
                                            style: TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 12,
                                              color: isExcluded
                                                  ? Colors.grey.shade600
                                                  : Colors.black,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          flex: 2,
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                employee['full_name'],
                                                style: TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 13,
                                                  color: isExcluded
                                                      ? Colors.grey.shade600
                                                      : Colors.black,
                                                ),
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                              Text(
                                                'ID: ${employee['company_id']}',
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  color: isExcluded
                                                      ? Colors.grey.shade400
                                                      : Colors.grey,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        SizedBox(
                                          width: 100,
                                          child: DropdownButtonFormField<String>(
                                            value:
                                                _selectedStatuses[employeeId] ??
                                                'absent',
                                            decoration: InputDecoration(
                                              border:
                                                  const OutlineInputBorder(),
                                              contentPadding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 4,
                                                    vertical: 2,
                                                  ),
                                              isDense: true,
                                              fillColor: isExcluded
                                                  ? Colors.grey.shade100
                                                  : null,
                                              filled: isExcluded,
                                            ),
                                            items: _statusOptions.map((status) {
                                              return DropdownMenuItem(
                                                value: status,
                                                child: Text(
                                                  _getStatusLabel(status),
                                                  style: TextStyle(
                                                    color: isExcluded
                                                        ? Colors.grey.shade400
                                                        : _getStatusColor(
                                                            status,
                                                          ),
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 9,
                                                  ),
                                                ),
                                              );
                                            }).toList(),
                                            onChanged: isExcluded
                                                ? null
                                                : (value) {
                                                    if (!_isDisposed &&
                                                        mounted) {
                                                      setState(() {
                                                        _selectedStatuses[employeeId] =
                                                            value!;
                                                        if (value !=
                                                            'on_project') {
                                                          _selectedProjects[employeeId] =
                                                              '';
                                                          _selectedProjectCodes[employeeId] =
                                                              '';
                                                        }
                                                      });
                                                    }
                                                  },
                                          ),
                                        ),
                                        const SizedBox(width: 2),
                                        IconButton(
                                          icon: Icon(
                                            isExcluded
                                                ? Icons.visibility_off
                                                : Icons.visibility,
                                            size: 16,
                                            color: isExcluded
                                                ? Colors.red
                                                : Colors.grey,
                                          ),
                                          onPressed: () =>
                                              _toggleEmployeeExclusion(
                                                employeeId,
                                              ),
                                          tooltip: isExcluded
                                              ? 'Show in list'
                                              : 'Hide from list',
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(),
                                        ),
                                      ],
                                    ),
                                    if (_selectedStatuses[employeeId] ==
                                            'on_project' &&
                                        !isExcluded) ...[
                                      const SizedBox(height: 4),
                                      Row(
                                        children: [
                                          Expanded(
                                            child: TextFormField(
                                              initialValue:
                                                  _selectedProjects[employeeId] ??
                                                  '',
                                              decoration: const InputDecoration(
                                                labelText: 'Project Name',
                                                border: OutlineInputBorder(),
                                                contentPadding:
                                                    EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 2,
                                                    ),
                                                isDense: true,
                                              ),
                                              style: const TextStyle(
                                                fontSize: 11,
                                              ),
                                              onChanged: (value) {
                                                if (!_isDisposed && mounted) {
                                                  setState(() {
                                                    _selectedProjects[employeeId] =
                                                        value;
                                                  });
                                                }
                                              },
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: TextFormField(
                                              initialValue:
                                                  _selectedProjectCodes[employeeId] ??
                                                  '',
                                              decoration: const InputDecoration(
                                                labelText: 'Project Code',
                                                border: OutlineInputBorder(),
                                                contentPadding:
                                                    EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 2,
                                                    ),
                                                isDense: true,
                                              ),
                                              style: const TextStyle(
                                                fontSize: 11,
                                              ),
                                              onChanged: (value) {
                                                if (!_isDisposed && mounted) {
                                                  setState(() {
                                                    _selectedProjectCodes[employeeId] =
                                                        value;
                                                  });
                                                }
                                              },
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                    if (!isExcluded) ...[
                                      const SizedBox(height: 2),
                                      TextFormField(
                                        initialValue:
                                            _selectedNotes[employeeId] ?? '',
                                        decoration: const InputDecoration(
                                          hintText: 'Notes (optional)',
                                          border: InputBorder.none,
                                          contentPadding: EdgeInsets.zero,
                                          hintStyle: TextStyle(
                                            fontSize: 10,
                                            color: Colors.grey,
                                          ),
                                        ),
                                        style: const TextStyle(fontSize: 11),
                                        onChanged: (value) {
                                          if (!_isDisposed && mounted) {
                                            setState(() {
                                              _selectedNotes[employeeId] =
                                                  value;
                                            });
                                          }
                                        },
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
                // Save Button
                Padding(
                  padding: const EdgeInsets.all(8.0),
                  child: SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: _isSaving ? null : _saveAttendance,
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        backgroundColor: Colors.blue,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: _isSaving
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  Colors.white,
                                ),
                              ),
                            )
                          : Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(Icons.save, size: 16),
                                const SizedBox(width: 6),
                                Text(
                                  'Save All Attendance (${_filteredEmployees.length} employees)',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildLegendItem(String label, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 2),
        Text(label, style: const TextStyle(fontSize: 9)),
      ],
    );
  }
}
