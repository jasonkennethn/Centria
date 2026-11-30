import 'dart:math';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:centria/theme/app_theme.dart';
import 'package:centria/services/api_service.dart';
import 'package:centria/services/auth_state.dart';
import 'package:centria/widgets/skeleton_loader.dart';

class UsersScreen extends StatefulWidget {
  final String? initialDepartmentId;
  const UsersScreen({super.key, this.initialDepartmentId});

  @override
  State<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends State<UsersScreen> {
  List<dynamic> _users = [];
  List<dynamic> _roles = [];
  List<dynamic> _departments = [];
  List<dynamic> _projects = [];
  List<dynamic> _tasks = [];
  bool _isLoading = true;

  String _searchQuery = '';
  String? _filterDeptId;
  String? _filterRoleId;
  bool _showInactive = false;
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _filterDeptId = widget.initialDepartmentId;
    _users = ApiService.cachedUsers ?? [];
    _roles = ApiService.cachedRoles ?? [];
    _departments = ApiService.cachedDepartments ?? [];
    _projects = ApiService.cachedProjects ?? [];
    _tasks = ApiService.cachedTasks ?? [];
    _isLoading = _users.isEmpty;
    _loadAll(showLoading: _isLoading);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadAll({bool showLoading = true}) async {
    if (showLoading) setState(() => _isLoading = true);
    final results = await Future.wait([
      ApiService.getTeamUsers(forceRefresh: true, includeInactive: _showInactive),
      ApiService.getRoles(forceRefresh: true),
      ApiService.getDepartments(forceRefresh: true),
      ApiService.getProjects(forceRefresh: true),
      ApiService.getTasks(forceRefresh: true),
    ]);
    if (mounted) {
      setState(() {
        _users = results[0];
        _roles = results[1];
        _departments = results[2];
        _projects = results[3];
        _tasks = results[4];
        _isLoading = false;
      });
    }
  }

  String _generateRandomPassword() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!@#';
    final rand = Random.secure();
    return List.generate(12, (_) => chars[rand.nextInt(chars.length)]).join();
  }

  List<dynamic> get _filteredUsers {
    return _users.where((u) {
      final name = (u['full_name'] ?? '').toString().toLowerCase();
      final email = (u['email'] ?? '').toString().toLowerCase();
      final q = _searchQuery.trim().toLowerCase();
      if (q.isNotEmpty && !name.contains(q) && !email.contains(q)) {
        return false;
      }
      if (_filterDeptId != null && _filterDeptId!.isNotEmpty) {
        final deptId = u['department']?.toString() ?? '';
        if (deptId != _filterDeptId) return false;
      }
      if (_filterRoleId != null && _filterRoleId!.isNotEmpty) {
        final roleId = u['role']?.toString() ?? '';
        if (roleId != _filterRoleId) return false;
      }
      return true;
    }).toList();
  }

  Future<String?> _openQuickDepartmentDialog() async {
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    String? errorMsg;
    bool saving = false;

    final createdId = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text('Create Department', style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w700)),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (errorMsg != null)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: AppColors.errorPale, borderRadius: BorderRadius.circular(8)),
                    child: Text(errorMsg!, style: GoogleFonts.inter(fontSize: 12, color: AppColors.error, fontWeight: FontWeight.w600)),
                  ),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Department Name *', hintText: 'e.g. Engineering, Product, Sales'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: descCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Description', hintText: 'Team responsibilities & focus'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: saving
                  ? null
                  : () async {
                      final name = nameCtrl.text.trim();
                      if (name.isEmpty) {
                        setDlgState(() => errorMsg = 'Department name is required.');
                        return;
                      }
                      setDlgState(() {
                        saving = true;
                        errorMsg = null;
                      });
                      final res = await ApiService.createDepartment(name: name, description: descCtrl.text.trim());
                      if (res['success'] == true) {
                        final depts = await ApiService.getDepartments(forceRefresh: true);
                        if (mounted) {
                          setState(() => _departments = depts);
                        }
                        if (ctx.mounted) {
                          Navigator.pop(ctx, res['data']?['id']?.toString());
                        }
                      } else {
                        setDlgState(() {
                          saving = false;
                          errorMsg = res['error'] ?? 'Could not create department.';
                        });
                      }
                    },
              child: saving
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Text('Create'),
            ),
          ],
        ),
      ),
    );
    return createdId;
  }

  void _openAddUserDialog({String? preselectedDeptId}) {
    final fullNameCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final passwordCtrl = TextEditingController();
    final newTaskTitleCtrl = TextEditingController();

    String? selectedRoleId = _roles.isNotEmpty
        ? (_roles.firstWhere((r) => r['name'] == 'Member', orElse: () => _roles.first)['id']?.toString())
        : null;
    String? selectedDeptId = preselectedDeptId ?? (_departments.isNotEmpty ? _departments.first['id']?.toString() : null);
    final Set<String> selectedProjectIds = {};
    final Set<String> selectedTaskIds = {};

    bool createNewTask = false;
    String? newTaskProjectId = _projects.isNotEmpty ? _projects.first['id']?.toString() : null;
    String newTaskPriority = 'medium';
    bool obscurePwd = false;
    bool isSubmitting = false;
    String? errorMsg;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Add Company User', style: GoogleFonts.inter(fontSize: 19, fontWeight: FontWeight.w800, color: AppColors.ink)),
              IconButton(
                onPressed: () => Navigator.pop(ctx),
                icon: const Icon(Icons.close, size: 20),
              ),
            ],
          ),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Create a workspace user with an allocated role, department, and assigned projects or tasks. They can sign in immediately on the normal login page.',
                    style: GoogleFonts.inter(fontSize: 12, color: AppColors.muted, height: 1.4),
                  ),
                  const SizedBox(height: 16),
                  if (errorMsg != null)
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 14),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(color: AppColors.errorPale, borderRadius: BorderRadius.circular(10)),
                      child: Text(errorMsg!, style: GoogleFonts.inter(fontSize: 12, color: AppColors.error, fontWeight: FontWeight.w600)),
                    ),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: fullNameCtrl,
                          decoration: const InputDecoration(labelText: 'Full Name *', hintText: 'e.g. Alex Morgan'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: emailCtrl,
                          keyboardType: TextInputType.emailAddress,
                          decoration: const InputDecoration(labelText: 'Work Email *', hintText: 'alex@company.com'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: passwordCtrl,
                          obscureText: obscurePwd,
                          decoration: InputDecoration(
                            labelText: 'Login Password *',
                            hintText: 'Min 8 characters',
                            suffixIcon: IconButton(
                              icon: Icon(obscurePwd ? Icons.visibility_off : Icons.visibility, size: 18),
                              onPressed: () => setDlgState(() => obscurePwd = !obscurePwd),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: OutlinedButton.icon(
                          onPressed: () {
                            setDlgState(() {
                              passwordCtrl.text = _generateRandomPassword();
                              obscurePwd = false;
                            });
                          },
                          icon: const Icon(Icons.key, size: 16),
                          label: const Text('Generate'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text('Role & Department Allocation *', style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.ink)),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: selectedRoleId,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Role *'),
                          items: _roles.map((r) {
                            return DropdownMenuItem<String>(
                              value: r['id'].toString(),
                              child: Text(r['name'] ?? 'Role', overflow: TextOverflow.ellipsis),
                            );
                          }).toList(),
                          onChanged: (val) => setDlgState(() => selectedRoleId = val),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: selectedDeptId,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Department *'),
                          hint: const Text('Select department'),
                          items: _departments.map((d) {
                            return DropdownMenuItem<String>(
                              value: d['id'].toString(),
                              child: Text(d['name'] ?? 'Department', overflow: TextOverflow.ellipsis),
                            );
                          }).toList(),
                          onChanged: (val) => setDlgState(() => selectedDeptId = val),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () async {
                        final createdId = await _openQuickDepartmentDialog();
                        if (createdId != null) {
                          setDlgState(() => selectedDeptId = createdId);
                        }
                      },
                      icon: const Icon(Icons.add_business_outlined, size: 16),
                      label: Text('+ New Department', style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700)),
                    ),
                  ),
                  const Divider(height: 22),
                  Text('Assign Projects (Optional)', style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.ink)),
                  const SizedBox(height: 8),
                  if (_projects.isEmpty)
                    Text('No active projects yet. You can create projects and assign them anytime.', style: GoogleFonts.inter(fontSize: 12, color: AppColors.muted))
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _projects.map((p) {
                        final pid = p['id'].toString();
                        final selected = selectedProjectIds.contains(pid);
                        return FilterChip(
                          label: Text('[${p['key']}] ${p['name']}', style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600)),
                          selected: selected,
                          selectedColor: AppColors.pale,
                          checkmarkColor: AppColors.teal,
                          onSelected: (val) {
                            setDlgState(() {
                              if (val) {
                                selectedProjectIds.add(pid);
                              } else {
                                selectedProjectIds.remove(pid);
                              }
                            });
                          },
                        );
                      }).toList(),
                    ),
                  const SizedBox(height: 16),
                  Text('Assign Tasks (Optional)', style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.ink)),
                  const SizedBox(height: 8),
                  if (_tasks.isNotEmpty) ...[
                    Container(
                      constraints: const BoxConstraints(maxHeight: 140),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.soft.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.line),
                      ),
                      child: ListView(
                        shrinkWrap: true,
                        children: _tasks.map((t) {
                          final tid = t['id'].toString();
                          final checked = selectedTaskIds.contains(tid);
                          final currentAssignee = t['assignee_details']?['full_name'];
                          return CheckboxListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            value: checked,
                            activeColor: AppColors.teal,
                            title: Text('${t['key']} · ${t['title']}', style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600)),
                            subtitle: Text(
                              currentAssignee != null ? 'Currently: $currentAssignee' : 'Unassigned',
                              style: GoogleFonts.inter(fontSize: 10, color: AppColors.muted),
                            ),
                            onChanged: (val) {
                              setDlgState(() {
                                if (val == true) {
                                  selectedTaskIds.add(tid);
                                } else {
                                  selectedTaskIds.remove(tid);
                                }
                              });
                            },
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (_projects.isNotEmpty) ...[
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: createNewTask,
                      activeColor: AppColors.teal,
                      title: Text('Create & assign a new task immediately', style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700)),
                      onChanged: (val) => setDlgState(() => createNewTask = val ?? false),
                    ),
                    if (createNewTask)
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.soft.withValues(alpha: 0.5),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.line),
                        ),
                        child: Column(
                          children: [
                            DropdownButtonFormField<String>(
                              value: newTaskProjectId,
                              isExpanded: true,
                              decoration: const InputDecoration(labelText: 'Task Project'),
                              items: _projects.map((p) {
                                return DropdownMenuItem<String>(
                                  value: p['id'].toString(),
                                  child: Text('[${p['key']}] ${p['name']}'),
                                );
                              }).toList(),
                              onChanged: (val) => setDlgState(() => newTaskProjectId = val),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  flex: 2,
                                  child: TextField(
                                    controller: newTaskTitleCtrl,
                                    decoration: const InputDecoration(labelText: 'New Task Title', hintText: 'Onboarding setup'),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: DropdownButtonFormField<String>(
                                    value: newTaskPriority,
                                    decoration: const InputDecoration(labelText: 'Priority'),
                                    items: const [
                                      DropdownMenuItem(value: 'low', child: Text('Low')),
                                      DropdownMenuItem(value: 'medium', child: Text('Medium')),
                                      DropdownMenuItem(value: 'high', child: Text('High')),
                                      DropdownMenuItem(value: 'urgent', child: Text('Urgent')),
                                    ],
                                    onChanged: (val) => setDlgState(() => newTaskPriority = val ?? 'medium'),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: isSubmitting
                  ? null
                  : () async {
                      final fullName = fullNameCtrl.text.trim();
                      final email = emailCtrl.text.trim();
                      final password = passwordCtrl.text;

                      if (fullName.isEmpty) {
                        setDlgState(() => errorMsg = 'Full name is required.');
                        return;
                      }
                      if (email.isEmpty || !email.contains('@')) {
                        setDlgState(() => errorMsg = 'Valid work email is required.');
                        return;
                      }
                      if (password.length < 8) {
                        setDlgState(() => errorMsg = 'Password must be at least 8 characters.');
                        return;
                      }
                      if (selectedRoleId == null || selectedRoleId!.isEmpty) {
                        setDlgState(() => errorMsg = 'Please allocate a role for this user.');
                        return;
                      }
                      if (selectedDeptId == null || selectedDeptId!.isEmpty) {
                        setDlgState(() => errorMsg = 'Please allocate a department for this user (or create one first).');
                        return;
                      }
                      if (createNewTask && newTaskTitleCtrl.text.trim().isEmpty) {
                        setDlgState(() => errorMsg = 'Enter a title for the new task or uncheck creating one.');
                        return;
                      }

                      setDlgState(() {
                        isSubmitting = true;
                        errorMsg = null;
                      });

                      final newTasks = <Map<String, dynamic>>[];
                      if (createNewTask && newTaskProjectId != null) {
                        newTasks.add({
                          'project_id': newTaskProjectId,
                          'title': newTaskTitleCtrl.text.trim(),
                          'priority': newTaskPriority,
                        });
                      }

                      final res = await ApiService.createTeamUser(
                        fullName: fullName,
                        email: email,
                        password: password,
                        roleId: selectedRoleId!,
                        departmentId: selectedDeptId!,
                        projectIds: selectedProjectIds.toList(),
                        taskIds: selectedTaskIds.toList(),
                        newTasks: newTasks,
                      );

                      if (res['success'] == true) {
                        if (ctx.mounted) Navigator.pop(ctx);
                        await _loadAll(showLoading: false);
                        if (mounted) {
                          _showCredentialsSuccessDialog(
                            fullName: fullName,
                            email: email,
                            password: password,
                            user: res['data']?['user'],
                          );
                        }
                      } else {
                        setDlgState(() {
                          isSubmitting = false;
                          errorMsg = res['error'] ?? 'Failed to create user.';
                        });
                      }
                    },
              child: isSubmitting
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Text('Create User'),
            ),
          ],
        ),
      ),
    );
  }

  void _showCredentialsSuccessDialog({
    required String fullName,
    required String email,
    required String password,
    dynamic user,
  }) {
    final roleName = user?['role_details']?['name'] ?? 'Assigned';
    final deptName = user?['department_details']?['name'] ?? 'Assigned';
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: AppColors.greenPale, borderRadius: BorderRadius.circular(10)),
              child: const Icon(Icons.check_circle, color: AppColors.greenDone, size: 20),
            ),
            const SizedBox(width: 10),
            Text('User Created', style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w800)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$fullName has been added as $roleName in $deptName. Share these credentials so they can sign in via the normal Sign In page:',
              style: GoogleFonts.inter(fontSize: 12, color: AppColors.muted, height: 1.5),
            ),
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.soft,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Email: $email', style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.ink)),
                  const SizedBox(height: 6),
                  Text('Password: $password', style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.teal)),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: 'Email: $email\nPassword: $password'));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Login credentials copied to clipboard.')),
              );
            },
            icon: const Icon(Icons.copy, size: 16),
            label: const Text('Copy Credentials'),
          ),
          ElevatedButton(onPressed: () => Navigator.pop(ctx), child: const Text('Done')),
        ],
      ),
    );
  }

  void _openEditUserDialog(Map<String, dynamic> user) {
    final fullNameCtrl = TextEditingController(text: user['full_name'] ?? '');
    final passwordCtrl = TextEditingController();
    String? selectedRoleId = user['role']?.toString();
    String? selectedDeptId = user['department']?.toString();
    bool isActive = user['is_active'] ?? true;
    bool isSubmitting = false;
    String? errorMsg;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          title: Text('Edit ${user['full_name']}', style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w800)),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (errorMsg != null)
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(color: AppColors.errorPale, borderRadius: BorderRadius.circular(8)),
                      child: Text(errorMsg!, style: GoogleFonts.inter(fontSize: 12, color: AppColors.error, fontWeight: FontWeight.w600)),
                    ),
                  TextField(
                    controller: fullNameCtrl,
                    decoration: const InputDecoration(labelText: 'Full Name'),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: _roles.any((r) => r['id'].toString() == selectedRoleId) ? selectedRoleId : null,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Role'),
                    items: _roles.map((r) {
                      return DropdownMenuItem<String>(value: r['id'].toString(), child: Text(r['name'] ?? 'Role'));
                    }).toList(),
                    onChanged: (val) => setDlgState(() => selectedRoleId = val),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: _departments.any((d) => d['id'].toString() == selectedDeptId) ? selectedDeptId : null,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Department'),
                    items: _departments.map((d) {
                      return DropdownMenuItem<String>(value: d['id'].toString(), child: Text(d['name'] ?? 'Department'));
                    }).toList(),
                    onChanged: (val) => setDlgState(() => selectedDeptId = val),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: passwordCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Reset Password (optional)',
                      hintText: 'Leave blank to keep existing password',
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (user['id']?.toString() != AuthState().userId)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('Account Active', style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w600)),
                      value: isActive,
                      activeColor: AppColors.teal,
                      onChanged: (val) => setDlgState(() => isActive = val),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: isSubmitting
                  ? null
                  : () async {
                      setDlgState(() {
                        isSubmitting = true;
                        errorMsg = null;
                      });
                      final res = await ApiService.updateTeamUser(
                        user['id'].toString(),
                        fullName: fullNameCtrl.text.trim(),
                        roleId: selectedRoleId,
                        departmentId: selectedDeptId,
                        isActive: isActive,
                        password: passwordCtrl.text.trim().isNotEmpty ? passwordCtrl.text : null,
                      );
                      if (res['success'] == true) {
                        if (ctx.mounted) Navigator.pop(ctx);
                        await _loadAll(showLoading: false);
                      } else {
                        setDlgState(() {
                          isSubmitting = false;
                          errorMsg = res['error'] ?? 'Failed to update user.';
                        });
                      }
                    },
              child: isSubmitting
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Text('Save Changes'),
            ),
          ],
        ),
      ),
    );
  }

  void _openAssignWorkDialog(Map<String, dynamic> user) {
    final existingProjectIds = ((user['assigned_projects'] as List?) ?? [])
        .map((p) => p['id'].toString())
        .toSet();
    final existingTaskIds = ((user['assigned_tasks'] as List?) ?? [])
        .map((t) => t['id'].toString())
        .toSet();

    final Set<String> selectedProjectIds = {...existingProjectIds};
    final Set<String> selectedTaskIds = {...existingTaskIds};
    final newTaskTitleCtrl = TextEditingController();
    bool createNewTask = false;
    String? newTaskProjectId = _projects.isNotEmpty ? _projects.first['id'].toString() : null;
    String newTaskPriority = 'medium';
    bool isSubmitting = false;
    String? errorMsg;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          title: Text('Assign Projects & Tasks — ${user['full_name']}', style: GoogleFonts.inter(fontSize: 17, fontWeight: FontWeight.w800)),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (errorMsg != null)
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(color: AppColors.errorPale, borderRadius: BorderRadius.circular(8)),
                      child: Text(errorMsg!, style: GoogleFonts.inter(fontSize: 12, color: AppColors.error, fontWeight: FontWeight.w600)),
                    ),
                  Text('Projects', style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  if (_projects.isEmpty)
                    Text('No projects created yet.', style: GoogleFonts.inter(fontSize: 12, color: AppColors.muted))
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _projects.map((p) {
                        final pid = p['id'].toString();
                        final selected = selectedProjectIds.contains(pid);
                        return FilterChip(
                          label: Text('[${p['key']}] ${p['name']}'),
                          selected: selected,
                          selectedColor: AppColors.pale,
                          checkmarkColor: AppColors.teal,
                          onSelected: (val) {
                            setDlgState(() {
                              if (val) {
                                selectedProjectIds.add(pid);
                              } else {
                                selectedProjectIds.remove(pid);
                              }
                            });
                          },
                        );
                      }).toList(),
                    ),
                  const SizedBox(height: 16),
                  Text('Tasks', style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  if (_tasks.isNotEmpty)
                    Container(
                      constraints: const BoxConstraints(maxHeight: 160),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.soft.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.line),
                      ),
                      child: ListView(
                        shrinkWrap: true,
                        children: _tasks.map((t) {
                          final tid = t['id'].toString();
                          final checked = selectedTaskIds.contains(tid);
                          final assigneeName = t['assignee_details']?['full_name'];
                          return CheckboxListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            value: checked,
                            activeColor: AppColors.teal,
                            title: Text('${t['key']} · ${t['title']}', style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600)),
                            subtitle: Text(
                              assigneeName != null ? 'Assigned: $assigneeName (${t['status']})' : 'Unassigned (${t['status']})',
                              style: GoogleFonts.inter(fontSize: 10, color: AppColors.muted),
                            ),
                            onChanged: (val) {
                              setDlgState(() {
                                if (val == true) {
                                  selectedTaskIds.add(tid);
                                } else {
                                  selectedTaskIds.remove(tid);
                                }
                              });
                            },
                          );
                        }).toList(),
                      ),
                    ),
                  if (_projects.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: createNewTask,
                      activeColor: AppColors.teal,
                      title: Text('Create & assign a new task', style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700)),
                      onChanged: (val) => setDlgState(() => createNewTask = val ?? false),
                    ),
                    if (createNewTask)
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.soft.withValues(alpha: 0.5),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.line),
                        ),
                        child: Column(
                          children: [
                            DropdownButtonFormField<String>(
                              value: newTaskProjectId,
                              isExpanded: true,
                              decoration: const InputDecoration(labelText: 'Project'),
                              items: _projects.map((p) {
                                return DropdownMenuItem<String>(value: p['id'].toString(), child: Text('[${p['key']}] ${p['name']}'));
                              }).toList(),
                              onChanged: (val) => setDlgState(() => newTaskProjectId = val),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  flex: 2,
                                  child: TextField(
                                    controller: newTaskTitleCtrl,
                                    decoration: const InputDecoration(labelText: 'Task Title', hintText: 'Deliver API endpoint'),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: DropdownButtonFormField<String>(
                                    value: newTaskPriority,
                                    decoration: const InputDecoration(labelText: 'Priority'),
                                    items: const [
                                      DropdownMenuItem(value: 'low', child: Text('Low')),
                                      DropdownMenuItem(value: 'medium', child: Text('Medium')),
                                      DropdownMenuItem(value: 'high', child: Text('High')),
                                      DropdownMenuItem(value: 'urgent', child: Text('Urgent')),
                                    ],
                                    onChanged: (val) => setDlgState(() => newTaskPriority = val ?? 'medium'),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: isSubmitting
                  ? null
                  : () async {
                      if (createNewTask && newTaskTitleCtrl.text.trim().isEmpty) {
                        setDlgState(() => errorMsg = 'Enter a task title or uncheck creating a new task.');
                        return;
                      }
                      setDlgState(() {
                        isSubmitting = true;
                        errorMsg = null;
                      });
                      final newTasks = <Map<String, dynamic>>[];
                      if (createNewTask && newTaskProjectId != null) {
                        newTasks.add({
                          'project_id': newTaskProjectId,
                          'title': newTaskTitleCtrl.text.trim(),
                          'priority': newTaskPriority,
                        });
                      }
                      final res = await ApiService.assignWorkToUser(
                        user['id'].toString(),
                        projectIds: selectedProjectIds.toList(),
                        taskIds: selectedTaskIds.toList(),
                        newTasks: newTasks,
                        syncProjects: true,
                      );
                      if (res['success'] == true) {
                        if (ctx.mounted) Navigator.pop(ctx);
                        await _loadAll(showLoading: false);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Updated assignments for ${user['full_name']}.')),
                          );
                        }
                      } else {
                        setDlgState(() {
                          isSubmitting = false;
                          errorMsg = res['error'] ?? 'Failed to assign work.';
                        });
                      }
                    },
              child: isSubmitting
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Text('Save Assignments'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final isMobile = width < 860;
    final filtered = _filteredUsers;
    final activeCount = _users.where((u) => u['is_active'] == true).length;
    final totalAssignedTasks = _users.fold<int>(0, (sum, u) => sum + ((u['assigned_tasks_count'] as int?) ?? 0));

    return Scaffold(
      backgroundColor: AppColors.paper,
      body: RefreshIndicator(
        onRefresh: () => _loadAll(showLoading: false),
        child: Padding(
          padding: EdgeInsets.all(isMobile ? 16 : 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 16,
                runSpacing: 12,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Company Users', style: GoogleFonts.inter(fontSize: 26, fontWeight: FontWeight.w700, letterSpacing: -0.8)),
                      const SizedBox(height: 4),
                      Text(
                        'Add company users, allocate roles & departments, and assign projects or tasks.',
                        style: GoogleFonts.inter(fontSize: 13, color: AppColors.muted),
                      ),
                    ],
                  ),
                  ElevatedButton.icon(
                    onPressed: () => _openAddUserDialog(preselectedDeptId: _filterDeptId),
                    icon: const Icon(Icons.person_add_alt_1, size: 16),
                    label: const Text('Add User'),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // Summary metrics
              GridView(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 260,
                  mainAxisExtent: 86,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                ),
                children: [
                  _summaryCard('Total Users', '${_users.length}', Icons.people_outline, AppColors.teal),
                  _summaryCard('Active Accounts', '$activeCount', Icons.verified_user_outlined, AppColors.greenDone),
                  _summaryCard('Departments', '${_departments.length}', Icons.apartment_outlined, AppColors.violet),
                  _summaryCard('Assigned Tasks', '$totalAssignedTasks', Icons.assignment_turned_in_outlined, AppColors.amber),
                ],
              ),
              const SizedBox(height: 18),

              // Search & Filter Bar
              Wrap(
                spacing: 12,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: isMobile ? double.infinity : 280,
                    child: TextField(
                      controller: _searchController,
                      onChanged: (val) => setState(() => _searchQuery = val),
                      decoration: InputDecoration(
                        hintText: 'Search users by name or email...',
                        prefixIcon: const Icon(Icons.search, size: 18, color: AppColors.teal),
                        suffixIcon: _searchQuery.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear, size: 16),
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _searchQuery = '');
                                },
                              )
                            : null,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 210,
                    child: DropdownButtonFormField<String?>(
                      value: _filterDeptId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Department'),
                      items: [
                        const DropdownMenuItem<String?>(value: null, child: Text('All Departments')),
                        ..._departments.map((d) => DropdownMenuItem<String?>(
                              value: d['id'].toString(),
                              child: Text(d['name'] ?? 'Department', overflow: TextOverflow.ellipsis),
                            )),
                      ],
                      onChanged: (val) => setState(() => _filterDeptId = val),
                    ),
                  ),
                  SizedBox(
                    width: 190,
                    child: DropdownButtonFormField<String?>(
                      value: _filterRoleId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Role'),
                      items: [
                        const DropdownMenuItem<String?>(value: null, child: Text('All Roles')),
                        ..._roles.map((r) => DropdownMenuItem<String?>(
                              value: r['id'].toString(),
                              child: Text(r['name'] ?? 'Role', overflow: TextOverflow.ellipsis),
                            )),
                      ],
                      onChanged: (val) => setState(() => _filterRoleId = val),
                    ),
                  ),
                  FilterChip(
                    label: Text('Show Inactive', style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600)),
                    selected: _showInactive,
                    onSelected: (val) {
                      setState(() => _showInactive = val);
                      _loadAll(showLoading: false);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // Users List
              Expanded(
                child: _isLoading
                    ? ListView.builder(
                        itemCount: 4,
                        itemBuilder: (_, __) => const Padding(
                          padding: EdgeInsets.only(bottom: 12),
                          child: SkeletonLoader(width: double.infinity, height: 112, borderRadius: 18),
                        ),
                      )
                    : filtered.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(Icons.group_add_outlined, size: 48, color: AppColors.muted),
                                const SizedBox(height: 12),
                                Text('No users match the current filters.', style: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w600)),
                                const SizedBox(height: 6),
                                Text('Click "Add User" to onboard a team member with a role and department.', style: GoogleFonts.inter(fontSize: 12, color: AppColors.muted)),
                              ],
                            ),
                          )
                        : ListView.builder(
                            itemCount: filtered.length,
                            itemBuilder: (context, idx) => _buildUserCard(filtered[idx], isMobile),
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _summaryCard(String label, String value, IconData icon, Color color) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: AppleGlass.decoration(radius: 18),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(label, style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.muted)),
                  const SizedBox(height: 4),
                  Text(value, style: GoogleFonts.inter(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.ink)),
                ],
              ),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
                child: Icon(icon, size: 18, color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildUserCard(Map<String, dynamic> user, bool isMobile) {
    final fullName = (user['full_name'] ?? 'User').toString();
    final email = (user['email'] ?? '').toString();
    final isActive = user['is_active'] ?? true;
    final isSelf = user['id']?.toString() == AuthState().userId;
    final roleName = (user['role_details']?['name'] ?? 'Member').toString();
    final deptName = user['department_details']?['name']?.toString();
    final projects = (user['assigned_projects'] as List?) ?? [];
    final openTasks = (user['open_tasks_count'] as int?) ?? 0;
    final totalTasks = (user['assigned_tasks_count'] as int?) ?? 0;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            padding: const EdgeInsets.all(18),
            decoration: AppleGlass.decoration(radius: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: isActive ? const Color(0xFFDFEAD5) : AppColors.soft,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Center(
                        child: Text(
                          fullName.isNotEmpty ? fullName[0].toUpperCase() : 'U',
                          style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.teal2),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(fullName, style: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.ink)),
                              if (isSelf)
                                _pill('YOU', AppColors.soft, AppColors.ink),
                              _pill(roleName.toUpperCase(), AppColors.pale, AppColors.teal2),
                              _pill(
                                deptName ?? 'NO DEPARTMENT',
                                deptName != null ? AppColors.violetPale : AppColors.amberPale,
                                deptName != null ? AppColors.violet : AppColors.amber,
                              ),
                              if (!isActive)
                                _pill('INACTIVE', AppColors.errorPale, AppColors.error),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(email, style: GoogleFonts.inter(fontSize: 12, color: AppColors.muted)),
                        ],
                      ),
                    ),
                    if (!isMobile) _userActionsRow(user, isSelf, isActive),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('Projects:', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.muted)),
                    if (projects.isEmpty)
                      Text('None assigned', style: GoogleFonts.inter(fontSize: 11, color: AppColors.muted))
                    else
                      ...projects.map((p) => Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: AppColors.soft,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: AppColors.line),
                            ),
                            child: Text(
                              '[${p['key']}] ${p['name']}',
                              style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.ink),
                            ),
                          )),
                    const SizedBox(width: 10),
                    Text(
                      'Tasks: $openTasks open / $totalTasks total',
                      style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.teal),
                    ),
                  ],
                ),
                if (isMobile) ...[
                  const SizedBox(height: 12),
                  _userActionsRow(user, isSelf, isActive),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _userActionsRow(Map<String, dynamic> user, bool isSelf, bool isActive) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        OutlinedButton.icon(
          onPressed: () => _openAssignWorkDialog(user),
          icon: const Icon(Icons.assignment_ind_outlined, size: 15),
          label: const Text('Assign Work'),
          style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10)),
        ),
        OutlinedButton.icon(
          onPressed: () => _openEditUserDialog(user),
          icon: const Icon(Icons.edit_outlined, size: 15),
          label: const Text('Edit'),
          style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10)),
        ),
        if (!isSelf && isActive)
          IconButton(
            tooltip: 'Deactivate User',
            icon: const Icon(Icons.person_off_outlined, size: 18, color: AppColors.error),
            onPressed: () async {
              final confirm = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  title: const Text('Deactivate User'),
                  content: Text('Deactivate ${user['full_name']} (${user['email']})? They will no longer be able to log in.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Deactivate'),
                    ),
                  ],
                ),
              );
              if (confirm == true) {
                await ApiService.deactivateTeamUser(user['id'].toString());
                _loadAll(showLoading: false);
              }
            },
          ),
      ],
    );
  }

  Widget _pill(String label, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Text(label, style: GoogleFonts.inter(fontSize: 10, fontWeight: FontWeight.w800, color: fg)),
    );
  }
}
