import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../models/profile_model.dart';

class EmployeeManagementScreen extends StatefulWidget {
  const EmployeeManagementScreen({super.key});

  @override
  State<EmployeeManagementScreen> createState() =>
      _EmployeeManagementScreenState();
}

class _EmployeeManagementScreenState extends State<EmployeeManagementScreen> {
  List<ProfileModel> _employees = [];
  List<ProfileModel> _filteredEmployees = [];
  bool _isLoading = true;
  bool _showAll = false; // false = active only, true = all (including inactive)
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _loadEmployees();
  }

  Future<void> _loadEmployees() async {
    setState(() => _isLoading = true);

    try {
      // Start with base query - ALWAYS exclude from reports
      var query = Supabase.instance.client
          .from('profiles')
          .select()
          .eq('exclude_from_reports', false); // NEVER show excluded users

      // Add active filter ONLY if NOT showing all
      if (!_showAll) {
        // Show ONLY active employees
        query = query.eq('is_active', true);
      }
      // If _showAll is true, show all (active + inactive) but still exclude excluded users

      final response = await query.order('full_name');

      setState(() {
        _employees = response
            .map<ProfileModel>((json) => ProfileModel.fromJson(json))
            .toList();
        _applyFilter();
        _isLoading = false;
      });
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error loading employees: $e'),
          backgroundColor: Colors.red,
        ),
      );
      setState(() => _isLoading = false);
    }
  }

  void _applyFilter() {
    setState(() {
      if (_searchQuery.isEmpty) {
        _filteredEmployees = List.from(_employees);
      } else {
        final searchLower = _searchQuery.toLowerCase();
        _filteredEmployees = _employees.where((employee) {
          return employee.fullName.toLowerCase().contains(searchLower) ||
              employee.companyId.toLowerCase().contains(searchLower) ||
              employee.email.toLowerCase().contains(searchLower);
        }).toList();
      }
    });
  }

  void _filterEmployees(String query) {
    setState(() {
      _searchQuery = query;
      _applyFilter();
    });
  }

  // ============================================
  // ADD EMPLOYEE
  // ============================================

  Future<void> _addEmployee() async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => const EmployeeFormDialog(isEditing: false),
    );

    if (result != null) {
      setState(() => _isLoading = true);

      try {
        // Check if email exists
        final existingProfile = await Supabase.instance.client
            .from('profiles')
            .select()
            .eq('email', result['email'])
            .maybeSingle();

        if (existingProfile != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('This email is already registered!'),
              backgroundColor: Colors.orange,
            ),
          );
          setState(() => _isLoading = false);
          return;
        }

        // Check if company ID exists
        final existingCompanyId = await Supabase.instance.client
            .from('profiles')
            .select()
            .eq('company_id', result['companyId'])
            .maybeSingle();

        if (existingCompanyId != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('This Company ID is already in use!'),
              backgroundColor: Colors.orange,
            ),
          );
          setState(() => _isLoading = false);
          return;
        }

        // Create auth user
        String userId;
        try {
          final authResponse = await Supabase.instance.client.auth.signUp(
            email: result['email'],
            password: result['password'],
            emailRedirectTo: 'http://localhost:5000',
          );

          if (authResponse.user == null) {
            throw Exception('Failed to create user');
          }
          userId = authResponse.user!.id;
        } on AuthException catch (e) {
          if (e.message.contains('already registered') ||
              e.message.contains('user_already_exists')) {
            final existing = await Supabase.instance.client
                .from('profiles')
                .select('id')
                .eq('email', result['email'])
                .maybeSingle();

            if (existing != null) {
              userId = existing['id'];
            } else {
              setState(() => _isLoading = false);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'This email is already registered. Please delete the user from Authentication Dashboard first.',
                  ),
                  backgroundColor: Colors.red,
                  duration: Duration(seconds: 5),
                ),
              );
              return;
            }
          } else {
            throw e;
          }
        }

        // Create profile (exclude_from_reports defaults to false)
        await Supabase.instance.client.from('profiles').insert({
          'id': userId,
          'company_id': result['companyId'],
          'full_name': result['fullName'],
          'email': result['email'],
          'role': result['role'] ?? 'employee',
          'must_change_password': true,
          'is_active': true,
          'exclude_from_reports': false,
        });

        // Save plain password
        await Supabase.instance.client.from('employee_credentials').insert({
          'id': userId,
          'plain_password': result['password'],
        });

        // Log the action
        await Supabase.instance.client.from('audit_logs').insert({
          'action_type': 'EMPLOYEE_ADD',
          'employee_id': userId,
          'details': {
            'full_name': result['fullName'],
            'company_id': result['companyId'],
          },
        });

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Employee added successfully!'),
            backgroundColor: Colors.green,
          ),
        );
        await _loadEmployees();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Error adding employee: $e'),
              backgroundColor: Colors.red,
              duration: const Duration(seconds: 5),
            ),
          );
        }
      } finally {
        if (mounted) {
          setState(() => _isLoading = false);
        }
      }
    }
  }

  // ============================================
  // EDIT EMPLOYEE
  // ============================================

  Future<void> _editEmployee(ProfileModel employee) async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) =>
          EmployeeFormDialog(isEditing: true, employee: employee),
    );

    if (result != null) {
      try {
        await Supabase.instance.client
            .from('profiles')
            .update({
              'full_name': result['fullName'],
              'role': result['role'],
              'exclude_from_reports': result['exclude_from_reports'] ?? false,
            })
            .eq('id', employee.id);

        if (result.containsKey('password') && result['password'].isNotEmpty) {
          await Supabase.instance.client
              .from('employee_credentials')
              .update({'plain_password': result['password']})
              .eq('id', employee.id);
        }

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Employee updated successfully!'),
            backgroundColor: Colors.green,
          ),
        );
        await _loadEmployees();
      } catch (e) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error updating employee: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  // ============================================
  // TOGGLE ACTIVE/INACTIVE
  // ============================================

  Future<void> _toggleEmployeeActive(ProfileModel employee) async {
    final newStatus = !employee.isActive;
    final action = newStatus ? 'Activate' : 'Deactivate';

    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$action Employee'),
        content: Text('Are you sure you want to $action ${employee.fullName}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: newStatus ? Colors.green : Colors.red,
              foregroundColor: Colors.white,
            ),
            child: Text(action),
          ),
        ],
      ),
    );

    if (confirm == true) {
      try {
        await Supabase.instance.client
            .from('profiles')
            .update({'is_active': newStatus})
            .eq('id', employee.id);

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Employee ${newStatus ? 'activated' : 'deactivated'}!',
            ),
            backgroundColor: Colors.green,
          ),
        );
        await _loadEmployees();
      } catch (e) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  // ============================================
  // BUILD
  // ============================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Employee Management'),
        actions: [
          // Toggle: Active / All
          Row(
            children: [
              const Text('Active', style: TextStyle(fontSize: 12)),
              Switch(
                value: _showAll,
                onChanged: (value) {
                  setState(() {
                    _showAll = value;
                  });
                  _loadEmployees();
                },
                activeColor: Colors.blue,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              const Text('All', style: TextStyle(fontSize: 12)),
            ],
          ),
          IconButton(
            icon: const Icon(Icons.add),
            onPressed: _addEmployee,
            tooltip: 'Add Employee',
          ),
        ],
      ),
      body: Column(
        children: [
          // Search Bar
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: TextField(
              decoration: InputDecoration(
                hintText: 'Search employees...',
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                filled: true,
                fillColor: Colors.grey.shade50,
              ),
              onChanged: _filterEmployees,
            ),
          ),

          // Count info
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${_filteredEmployees.length} employees shown',
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
                Text(
                  _showAll ? 'Showing all (active + inactive)' : 'Active only',
                  style: TextStyle(
                    fontSize: 11,
                    color: _showAll ? Colors.blue : Colors.green,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),

          // Employee List
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _filteredEmployees.isEmpty
                ? const Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.people_outline,
                          size: 64,
                          color: Colors.grey,
                        ),
                        SizedBox(height: 16),
                        Text(
                          'No employees found',
                          style: TextStyle(fontSize: 18, color: Colors.grey),
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(8.0),
                    itemCount: _filteredEmployees.length,
                    itemBuilder: (context, index) {
                      final employee = _filteredEmployees[index];
                      return EmployeeCard(
                        employee: employee,
                        onEdit: () => _editEmployee(employee),
                        onToggle: () => _toggleEmployeeActive(employee),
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
// EMPLOYEE CARD WIDGET
// ============================================

class EmployeeCard extends StatelessWidget {
  final ProfileModel employee;
  final VoidCallback onEdit;
  final VoidCallback onToggle;

  const EmployeeCard({
    super.key,
    required this.employee,
    required this.onEdit,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4.0, horizontal: 8.0),
      elevation: 2,
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: employee.isActive ? Colors.green : Colors.red,
          child: Text(
            employee.fullName.isNotEmpty
                ? employee.fullName[0].toUpperCase()
                : '?',
            style: const TextStyle(color: Colors.white),
          ),
        ),
        title: Text(
          employee.fullName,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('ID: ${employee.companyId}'),
            Text('Email: ${employee.email}'),
            Text(
              'Role: ${employee.role.toUpperCase()}',
              style: TextStyle(
                color: employee.role == 'admin' ? Colors.blue : Colors.grey,
              ),
            ),
            if (!employee.isActive)
              const Text(
                'INACTIVE',
                style: TextStyle(
                  color: Colors.red,
                  fontWeight: FontWeight.bold,
                ),
              ),
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: Icon(
                employee.isActive ? Icons.person_off : Icons.person,
                color: employee.isActive ? Colors.red : Colors.green,
              ),
              onPressed: onToggle,
              tooltip: employee.isActive ? 'Deactivate' : 'Activate',
            ),
            IconButton(
              icon: const Icon(Icons.edit, color: Colors.blue),
              onPressed: onEdit,
              tooltip: 'Edit',
            ),
          ],
        ),
        isThreeLine: true,
      ),
    );
  }
}

// ============================================
// EMPLOYEE FORM DIALOG
// ============================================

class EmployeeFormDialog extends StatefulWidget {
  final bool isEditing;
  final ProfileModel? employee;

  const EmployeeFormDialog({super.key, required this.isEditing, this.employee});

  @override
  State<EmployeeFormDialog> createState() => _EmployeeFormDialogState();
}

class _EmployeeFormDialogState extends State<EmployeeFormDialog> {
  final _formKey = GlobalKey<FormState>();
  final _fullNameController = TextEditingController();
  final _companyIdController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  String _selectedRole = 'employee';
  bool _excludeFromReports = false;
  bool _isLoading = false;

  final List<String> _roles = ['employee', 'admin'];

  @override
  void initState() {
    super.initState();
    if (widget.isEditing && widget.employee != null) {
      _fullNameController.text = widget.employee!.fullName;
      _companyIdController.text = widget.employee!.companyId;
      _emailController.text = widget.employee!.email;
      _selectedRole = widget.employee!.role;
      _excludeFromReports = widget.employee!.excludeFromReports;
    }
  }

  @override
  void dispose() {
    _fullNameController.dispose();
    _companyIdController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.isEditing ? 'Edit Employee' : 'Add New Employee'),
      content: SizedBox(
        width: 400,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Full Name
                TextFormField(
                  controller: _fullNameController,
                  decoration: const InputDecoration(
                    labelText: 'Full Name',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.person),
                  ),
                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return 'Please enter full name';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),

                // Company ID
                TextFormField(
                  controller: _companyIdController,
                  decoration: const InputDecoration(
                    labelText: 'Company ID',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.badge),
                  ),
                  enabled: !widget.isEditing,
                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return 'Please enter company ID';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),

                // Email
                TextFormField(
                  controller: _emailController,
                  decoration: const InputDecoration(
                    labelText: 'Email',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.email),
                  ),
                  keyboardType: TextInputType.emailAddress,
                  enabled: !widget.isEditing,
                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return 'Please enter email';
                    }
                    if (!value.contains('@')) {
                      return 'Please enter a valid email';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),

                // Password (only for new employees, or optional for edit)
                TextFormField(
                  controller: _passwordController,
                  decoration: InputDecoration(
                    labelText: widget.isEditing
                        ? 'New Password (optional)'
                        : 'Temporary Password',
                    border: const OutlineInputBorder(),
                    prefixIcon: const Icon(Icons.lock),
                    helperText: widget.isEditing
                        ? 'Leave blank to keep current password'
                        : 'User must change this on first login',
                  ),
                  obscureText: true,
                  validator: (value) {
                    if (!widget.isEditing && (value == null || value.isEmpty)) {
                      return 'Please enter a temporary password';
                    }
                    if (value != null && value.isNotEmpty && value.length < 6) {
                      return 'Password must be at least 6 characters';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),

                // Role
                DropdownButtonFormField<String>(
                  value: _selectedRole,
                  decoration: const InputDecoration(
                    labelText: 'Role',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.admin_panel_settings),
                  ),
                  items: _roles.map((role) {
                    return DropdownMenuItem(
                      value: role,
                      child: Text(role.toUpperCase()),
                    );
                  }).toList(),
                  onChanged: (value) {
                    setState(() => _selectedRole = value!);
                  },
                ),
                const SizedBox(height: 12),

                // Exclude from Reports (only show when editing)
                if (widget.isEditing)
                  SwitchListTile(
                    title: const Text('Exclude from Reports'),
                    subtitle: const Text(
                      'Hide from timesheet exports and reports',
                      style: TextStyle(fontSize: 12),
                    ),
                    value: _excludeFromReports,
                    onChanged: (value) {
                      setState(() {
                        _excludeFromReports = value;
                      });
                    },
                    activeColor: Colors.orange,
                  ),
                if (_isLoading) ...[
                  const SizedBox(height: 12),
                  const LinearProgressIndicator(),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isLoading ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _isLoading
              ? null
              : () async {
                  if (_formKey.currentState!.validate()) {
                    final result = {
                      'fullName': _fullNameController.text.trim(),
                      'companyId': _companyIdController.text.trim(),
                      'email': _emailController.text.trim(),
                      'role': _selectedRole,
                      'password': _passwordController.text.trim(),
                      'exclude_from_reports': _excludeFromReports,
                    };
                    Navigator.pop(context, result);
                  }
                },
          child: Text(widget.isEditing ? 'Update' : 'Add'),
        ),
      ],
    );
  }
}
