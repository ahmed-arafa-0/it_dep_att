import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';
import 'package:file_picker/file_picker.dart';
import 'dart:io';
import '../../models/attendance_model.dart';

class TimesheetExportScreen extends StatefulWidget {
  const TimesheetExportScreen({super.key});

  @override
  State<TimesheetExportScreen> createState() => _TimesheetExportScreenState();
}

class _TimesheetExportScreenState extends State<TimesheetExportScreen> {
  DateTime _startDate = DateTime.now().subtract(const Duration(days: 30));
  DateTime _endDate = DateTime.now();
  bool _isLoading = false;
  bool _isDisposed = false;
  List<AttendanceModel> _records = [];
  List<AttendanceModel> _filteredRecords = [];
  String _searchQuery = '';

  // Multi-select filters
  List<String> _selectedStatuses = ['all'];
  List<String> _selectedEmployees = ['all'];
  List<String> _employeeNames = [];
  List<String> _employeeIds = [];

  // Sort options
  String _sortBy = 'date'; // 'date' or 'name'
  bool _sortAscending =
      false; // false = newest first, true = oldest first for date; false = Z-A, true = A-Z for name

  final List<String> _allStatuses = [
    'present',
    'absent',
    'on_project',
    'sick_leave',
    'holiday',
  ];
  final List<String> _statusLabels = [
    'Present',
    'Absent',
    'On Project',
    'Sick Leave',
    'Holiday',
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
  }

  Future<void> _loadEmployees() async {
    try {
      final response = await Supabase.instance.client
          .from('profiles')
          .select('id, full_name')
          .eq('is_active', true)
          .eq('exclude_from_reports', false)
          .order('full_name');

      if (!_isDisposed && mounted) {
        setState(() {
          _employeeNames = [
            'all',
            ...response.map((e) => e['full_name'] as String).toList(),
          ];
          _employeeIds = [
            'all',
            ...response.map((e) => e['id'] as String).toList(),
          ];
        });
      }
    } catch (e) {
      print('Error loading employees: $e');
    }
  }

  Future<List<String>> _getExcludedEmployeeIds() async {
    try {
      final response = await Supabase.instance.client
          .from('profiles')
          .select('id')
          .eq('exclude_from_reports', true);
      return response.map<String>((e) => e['id'] as String).toList();
    } catch (e) {
      return [];
    }
  }

  Future<void> _generateReport() async {
    if (_isDisposed) return;
    setState(() => _isLoading = true);

    try {
      final startStr = _startDate.toIso8601String().split('T').first;
      final endStr = _endDate.toIso8601String().split('T').first;

      final excludedIds = await _getExcludedEmployeeIds();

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

      final response = await request.order('date', ascending: false);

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

      _applyFilters();
      _applySorting();
    } catch (e) {
      print('Error generating report: $e');
      if (!_isDisposed && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error generating report: $e'),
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

  void _applyFilters() {
    if (_isDisposed) return;
    setState(() {
      _filteredRecords = _records.where((record) {
        bool statusMatch =
            _selectedStatuses.contains('all') ||
            _selectedStatuses.contains(record.status);

        bool employeeMatch =
            _selectedEmployees.contains('all') ||
            _selectedEmployees.contains(record.employeeName);

        final searchMatch =
            _searchQuery.isEmpty ||
            record.employeeName.toLowerCase().contains(
              _searchQuery.toLowerCase(),
            ) ||
            record.companyId.toLowerCase().contains(_searchQuery.toLowerCase());

        return statusMatch && employeeMatch && searchMatch;
      }).toList();
    });
  }

  void _applySorting() {
    if (_isDisposed) return;
    setState(() {
      _filteredRecords.sort((a, b) {
        if (_sortBy == 'date') {
          final comparison = a.date.compareTo(b.date);
          return _sortAscending ? comparison : -comparison;
        } else {
          final comparison = a.employeeName.compareTo(b.employeeName);
          return _sortAscending ? comparison : -comparison;
        }
      });
    });
  }

  void _showStatusFilterDialog() {
    List<String> tempSelected = List.from(_selectedStatuses);

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            return AlertDialog(
              title: const Text('Select Statuses'),
              content: SizedBox(
                width: 250,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CheckboxListTile(
                      title: const Text('All Statuses'),
                      value: tempSelected.contains('all'),
                      onChanged: (value) {
                        setDialogState(() {
                          if (value == true) {
                            tempSelected = ['all'];
                          } else {
                            tempSelected.remove('all');
                          }
                        });
                      },
                    ),
                    const Divider(),
                    ..._allStatuses.asMap().entries.map((entry) {
                      final index = entry.key;
                      final status = entry.value;
                      return CheckboxListTile(
                        title: Text(_statusLabels[index]),
                        value:
                            tempSelected.contains(status) &&
                            !tempSelected.contains('all'),
                        onChanged: (value) {
                          setDialogState(() {
                            if (value == true) {
                              tempSelected.remove('all');
                              if (!tempSelected.contains(status)) {
                                tempSelected.add(status);
                              }
                            } else {
                              tempSelected.remove(status);
                              if (tempSelected.isEmpty) {
                                tempSelected.add('all');
                              }
                            }
                          });
                        },
                      );
                    }).toList(),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () {
                    setState(() {
                      _selectedStatuses = tempSelected;
                      _applyFilters();
                      _applySorting();
                    });
                    Navigator.pop(context);
                  },
                  child: const Text('Apply'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showEmployeeFilterDialog() {
    List<String> tempSelected = List.from(_selectedEmployees);

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            return AlertDialog(
              title: const Text('Select Employees'),
              content: SizedBox(
                width: 300,
                height: 400,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CheckboxListTile(
                      title: const Text('All Employees'),
                      value: tempSelected.contains('all'),
                      onChanged: (value) {
                        setDialogState(() {
                          if (value == true) {
                            tempSelected = ['all'];
                          } else {
                            tempSelected.remove('all');
                          }
                        });
                      },
                    ),
                    const Divider(),
                    Expanded(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: _employeeNames.length,
                        itemBuilder: (context, index) {
                          final name = _employeeNames[index];
                          if (name == 'all') return const SizedBox.shrink();
                          return CheckboxListTile(
                            title: Text(name),
                            dense: true,
                            value:
                                tempSelected.contains(name) &&
                                !tempSelected.contains('all'),
                            onChanged: (value) {
                              setDialogState(() {
                                if (value == true) {
                                  tempSelected.remove('all');
                                  if (!tempSelected.contains(name)) {
                                    tempSelected.add(name);
                                  }
                                } else {
                                  tempSelected.remove(name);
                                  if (tempSelected.isEmpty) {
                                    tempSelected.add('all');
                                  }
                                }
                              });
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () {
                    setState(() {
                      _selectedEmployees = tempSelected;
                      _applyFilters();
                      _applySorting();
                    });
                    Navigator.pop(context);
                  },
                  child: const Text('Apply'),
                ),
              ],
            );
          },
        );
      },
    );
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

  String _getFilterSummary() {
    List<String> parts = [];

    if (_selectedStatuses.contains('all')) {
      parts.add('All Statuses');
    } else {
      parts.add(_selectedStatuses.map((s) => _getStatusLabel(s)).join(', '));
    }

    if (_selectedEmployees.contains('all')) {
      parts.add('All Employees');
    } else {
      parts.add('${_selectedEmployees.length} Employees');
    }

    parts.add(_sortBy == 'date' ? 'Sort: Date' : 'Sort: Name');
    parts.add(_sortAscending ? '↑' : '↓');

    return parts.join(' • ');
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

  String _convertToCSV(List<List<String>> data) {
    StringBuffer csvBuffer = StringBuffer();

    for (var row in data) {
      List<String> escapedRow = [];
      for (var cell in row) {
        String escaped = cell.replaceAll('"', '""');
        if (escaped.contains(',') ||
            escaped.contains('"') ||
            escaped.contains('\n')) {
          escaped = '"$escaped"';
        }
        escapedRow.add(escaped);
      }
      csvBuffer.writeln(escapedRow.join(','));
    }

    return csvBuffer.toString();
  }

  Future<void> _exportCSV() async {
    if (_filteredRecords.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No records to export!'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    try {
      List<List<String>> csvData = [
        [
          'Date',
          'Employee',
          'Company ID',
          'Status',
          'Project Name',
          'Project Code',
          'Verified',
          'Verification Status',
          'Source',
          'Notes',
        ],
      ];

      for (var record in _filteredRecords) {
        csvData.add([
          DateFormat('dd/MM/yyyy').format(record.date),
          record.employeeName,
          record.companyId,
          _getStatusLabel(record.status),
          record.projectName ?? '',
          record.projectCode ?? '',
          record.isVerified ? 'Yes' : 'No',
          record.verificationStatus,
          record.source,
          record.notes ?? '',
        ]);
      }

      String csv = _convertToCSV(csvData);

      String? outputFile = await FilePicker.saveFile(
        dialogTitle: 'Save Timesheet Export',
        fileName:
            'Timesheet_${DateFormat('dd-MM-yyyy').format(DateTime.now())}.csv',
      );

      if (outputFile != null) {
        final file = File(outputFile);
        await file.writeAsString(csv);

        if (!_isDisposed && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'CSV exported successfully to: ${outputFile.split(Platform.pathSeparator).last}',
              ),
              backgroundColor: Colors.green,
            ),
          );
        }
      }
    } catch (e) {
      print('Error exporting CSV: $e');
      if (!_isDisposed && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error exporting CSV: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  String _getSummary() {
    if (_filteredRecords.isEmpty) return 'No records';

    final total = _filteredRecords.length;
    final present = _filteredRecords.where((r) => r.status == 'present').length;
    final absent = _filteredRecords.where((r) => r.status == 'absent').length;
    final onProject = _filteredRecords
        .where((r) => r.status == 'on_project')
        .length;
    final sickLeave = _filteredRecords
        .where((r) => r.status == 'sick_leave')
        .length;
    final holiday = _filteredRecords.where((r) => r.status == 'holiday').length;

    return 'Total: $total | Present: $present | Absent: $absent | On Project: $onProject | Sick Leave: $sickLeave | Holiday: $holiday';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Timesheet Export'),
        actions: [
          IconButton(
            icon: const Icon(Icons.download),
            onPressed: _filteredRecords.isEmpty ? null : _exportCSV,
            tooltip: 'Export CSV',
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _generateReport,
            tooltip: 'Refresh',
          ),
        ],
      ),
      body: Column(
        children: [
          // Date Range
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Card(
              elevation: 2,
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  children: [
                    Row(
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
                                    'To: ${DateFormat('dd/MM/yyyy').format(_endDate)}',
                                    style: const TextStyle(fontSize: 13),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: _generateReport,
                          style: ElevatedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 24,
                              vertical: 12,
                            ),
                          ),
                          child: _isLoading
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
                              : const Text('Generate'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Filter Summary
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Filters: ${_getFilterSummary()}',
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ),
              ],
            ),
          ),

          // Filter Buttons - Centered and properly sized
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 16.0,
              vertical: 4.0,
            ),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.start,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                // Search field
                SizedBox(
                  width: 180,
                  height: 38,
                  child: TextField(
                    decoration: InputDecoration(
                      hintText: 'Search...',
                      hintStyle: const TextStyle(fontSize: 12),
                      prefixIcon: const Icon(Icons.search, size: 18),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      isDense: true,
                    ),
                    style: const TextStyle(fontSize: 13),
                    onChanged: (value) {
                      setState(() => _searchQuery = value);
                      _applyFilters();
                      _applySorting();
                    },
                  ),
                ),
                // Status filter button
                SizedBox(
                  height: 38,
                  child: OutlinedButton.icon(
                    onPressed: _showStatusFilterDialog,
                    icon: const Icon(Icons.filter_list, size: 16),
                    label: Text(
                      _selectedStatuses.contains('all')
                          ? 'Status: All'
                          : 'Status: ${_selectedStatuses.length}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      minimumSize: const Size(0, 36),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                ),
                // Employee filter button
                SizedBox(
                  height: 38,
                  child: OutlinedButton.icon(
                    onPressed: _showEmployeeFilterDialog,
                    icon: const Icon(Icons.person, size: 16),
                    label: Text(
                      _selectedEmployees.contains('all')
                          ? 'Employees: All'
                          : 'Employees: ${_selectedEmployees.length}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      minimumSize: const Size(0, 36),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                ),
                // Sort by dropdown
                SizedBox(
                  height: 38,
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.grey.shade400),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: _sortBy,
                        icon: const Icon(Icons.arrow_drop_down, size: 18),
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.black87,
                        ),
                        onChanged: (value) {
                          setState(() {
                            _sortBy = value!;
                            _applySorting();
                          });
                        },
                        items: const [
                          DropdownMenuItem(
                            value: 'date',
                            child: Text('📅 Sort by Date'),
                          ),
                          DropdownMenuItem(
                            value: 'name',
                            child: Text('👤 Sort by Name'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                // Sort direction toggle
                SizedBox(
                  height: 38,
                  child: OutlinedButton(
                    onPressed: () {
                      setState(() {
                        _sortAscending = !_sortAscending;
                        _applySorting();
                      });
                    },
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      minimumSize: const Size(0, 36),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      _sortAscending ? '↑' : '↓',
                      style: const TextStyle(fontSize: 16),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Summary
          if (_filteredRecords.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(8.0),
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.blue.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.blue.shade200),
                ),
                child: Text(
                  _getSummary(),
                  style: const TextStyle(fontSize: 11, color: Colors.blue),
                ),
              ),
            ),

          // Records Count
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0),
            child: Text(
              '${_filteredRecords.length} records found',
              style: const TextStyle(color: Colors.grey),
            ),
          ),

          // Records List
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _filteredRecords.isEmpty
                ? const Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.report, size: 48, color: Colors.grey),
                        SizedBox(height: 16),
                        Text(
                          'No records found for this period',
                          style: TextStyle(color: Colors.grey),
                        ),
                        SizedBox(height: 8),
                        Text(
                          'Generate a report to see data here',
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(8.0),
                    itemCount: _filteredRecords.length,
                    itemBuilder: (context, index) {
                      final record = _filteredRecords[index];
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
                          title: Text(record.employeeName),
                          subtitle: Text(
                            '${DateFormat('dd MMM yyyy').format(record.date)} • ${_getStatusLabel(record.status)}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: record.isVerified
                                      ? Colors.green.withOpacity(0.2)
                                      : Colors.orange.withOpacity(0.2),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  record.isVerified ? '✅' : '⏳',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                              const SizedBox(width: 8),
                              if (record.projectName != null)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.grey.shade200,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    record.projectName!,
                                    style: const TextStyle(
                                      fontSize: 10,
                                      color: Colors.grey,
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
