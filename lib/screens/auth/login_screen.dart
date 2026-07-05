import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../models/profile_model.dart';
import '../admin/admin_dashboard_screen.dart';
import '../employee/employee_dashboard_screen.dart';
import 'change_password_screen.dart';
import '../../services/notification_service.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _isLoading = false;
  bool _obscurePassword = true;
  String? _errorMessage;
  int _tapCount = 0;
  final TextEditingController _secretCodeController = TextEditingController();

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _secretCodeController.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final email = _emailController.text.trim();
      final password = _passwordController.text;

      print('🔍 Attempting login for: $email');

      final profileResponse = await Supabase.instance.client
          .from('profiles')
          .select()
          .eq('email', email)
          .maybeSingle();

      if (profileResponse == null) {
        setState(() {
          _errorMessage = 'User not found. Please contact administrator.';
          _isLoading = false;
        });
        return;
      }

      print('✅ Profile found for: ${profileResponse['full_name']}');

      final credResponse = await Supabase.instance.client
          .from('employee_credentials')
          .select('plain_password')
          .eq('id', profileResponse['id'])
          .maybeSingle();

      if (credResponse == null) {
        setState(() {
          _errorMessage =
              'Account not properly set up. Please contact administrator.';
          _isLoading = false;
        });
        return;
      }

      print('🔑 Password match: ${credResponse['plain_password'] == password}');

      if (credResponse['plain_password'] != password) {
        setState(() {
          _errorMessage = 'Invalid password';
          _isLoading = false;
        });
        return;
      }

      if (profileResponse['is_active'] == false) {
        setState(() {
          _errorMessage =
              'This account has been deactivated. Please contact administrator.';
          _isLoading = false;
        });
        return;
      }

      print('✅ Password verified successfully!');

      try {
        final authResponse = await Supabase.instance.client.auth
            .signInWithPassword(email: email, password: password);
        if (authResponse.session != null) {
          print('✅ Supabase Auth session created');
        }
      } catch (authError) {
        print(
          '⚠️ Supabase Auth failed, but continuing with local session: $authError',
        );
      }

      final profile = ProfileModel.fromJson(profileResponse);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('user_id', profileResponse['id']);
      await prefs.setString('user_email', email);
      await prefs.setString('user_role', profile.role);
      await prefs.setString('theme_preference', profile.themePreference);
      await prefs.setBool('special_theme_user', profile.specialThemeUser);
      await prefs.setBool('is_logged_in', true);

      await Supabase.instance.client.from('audit_logs').insert({
        'action_type': 'LOGIN',
        'employee_id': profileResponse['id'],
      });

      print('✅ Login successful! Redirecting...');

      if (profile.mustChangePassword) {
        if (mounted) {
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(
              builder: (context) => const ChangePasswordScreen(),
            ),
          );
        }
      } else {
        if (mounted) {
          if (profile.role == 'admin') {
            Navigator.pushReplacement(
              context,
              MaterialPageRoute(
                builder: (context) => const AdminDashboardScreen(),
              ),
            );
          } else {
            Navigator.pushReplacement(
              context,
              MaterialPageRoute(
                builder: (context) => const EmployeeDashboardScreen(),
              ),
            );
          }
        }
      }
    } catch (e) {
      print('❌ Login error: $e');
      setState(() {
        _errorMessage = 'An error occurred: $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  void _handleHiddenTap() {
    setState(() {
      _tapCount++;
      if (_tapCount >= 10) {
        _tapCount = 0;
        _showSecretCodeDialog();
      }
    });
  }

  void _showSecretCodeDialog() {
    _secretCodeController.clear();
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
              controller: _secretCodeController,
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
              _secretCodeController.clear();
              Navigator.pop(dialogContext);
            },
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              if (_secretCodeController.text == '2609') {
                Navigator.pop(dialogContext);
                _secretCodeController.clear();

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
                _secretCodeController.clear();
              }
            },
            child: const Text('Submit'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24.0),
            child: GestureDetector(
              onTap: _handleHiddenTap,
              behavior: HitTestBehavior.opaque,
              child: Card(
                elevation: 8,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(32.0),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Icon(Icons.badge, size: 72, color: Colors.blue),
                        const SizedBox(height: 16),
                        const Text(
                          'IT Department',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const Text(
                          'Attendance System',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 18, color: Colors.grey),
                        ),
                        const SizedBox(height: 32),

                        if (_errorMessage != null)
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.red.shade50,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: Colors.red.shade200),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.error_outline,
                                  color: Colors.red,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _errorMessage!,
                                    style: const TextStyle(color: Colors.red),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (_errorMessage != null) const SizedBox(height: 16),

                        TextFormField(
                          controller: _emailController,
                          decoration: const InputDecoration(
                            labelText: 'Email',
                            prefixIcon: Icon(Icons.email),
                            border: OutlineInputBorder(),
                          ),
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                          onFieldSubmitted: (_) {
                            FocusScope.of(context).nextFocus();
                          },
                          validator: (value) {
                            if (value == null || value.isEmpty) {
                              return 'Please enter your email';
                            }
                            if (!value.contains('@')) {
                              return 'Please enter a valid email';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 16),

                        TextFormField(
                          controller: _passwordController,
                          decoration: InputDecoration(
                            labelText: 'Password',
                            prefixIcon: const Icon(Icons.lock),
                            suffixIcon: IconButton(
                              icon: Icon(
                                _obscurePassword
                                    ? Icons.visibility_off
                                    : Icons.visibility,
                              ),
                              onPressed: () {
                                setState(() {
                                  _obscurePassword = !_obscurePassword;
                                });
                              },
                            ),
                            border: const OutlineInputBorder(),
                          ),
                          obscureText: _obscurePassword,
                          textInputAction: TextInputAction.done,
                          onFieldSubmitted: (_) => _login(),
                          validator: (value) {
                            if (value == null || value.isEmpty) {
                              return 'Please enter your password';
                            }
                            if (value.length < 6) {
                              return 'Password must be at least 6 characters';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 24),

                        ElevatedButton(
                          onPressed: _isLoading ? null : _login,
                          style: ElevatedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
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
                              : const Text(
                                  'Sign In',
                                  style: TextStyle(fontSize: 18),
                                ),
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'v1.0.0',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.grey, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
