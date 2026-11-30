import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:centria/theme/app_theme.dart';
import 'package:centria/services/api_service.dart';
import 'package:centria/widgets/skeleton_loader.dart';

class DepartmentsScreen extends StatefulWidget {
  final VoidCallback? onOpenUsers;
  const DepartmentsScreen({super.key, this.onOpenUsers});

  @override
  State<DepartmentsScreen> createState() => _DepartmentsScreenState();
}

class _DepartmentsScreenState extends State<DepartmentsScreen> {
  List<dynamic> _departments = [];
  List<dynamic> _allUsers = [];
  List<dynamic> _roles = [];
  bool _isLoading = true;
  String? _selectedDeptId;

  @override
  void initState() {
    super.initState();
    _departments = ApiService.cachedDepartments ?? [];
    _allUsers = ApiService.cachedUsers ?? [];
    _roles = ApiService.cachedRoles ?? [];
    _isLoading = _departments.isEmpty;
    if (_departments.isNotEmpty) {
      _selectedDeptId = _departments.first['id']?.toString();
    }
    _loadData(showLoading: _isLoading);
  }

  Future<void> _loadData({bool showLoading = true}) async {
    if (showLoading) setState(() => _isLoading = true);
    final results = await Future.wait([
      ApiService.getDepartments(forceRefresh: true),
      ApiService.getTeamUsers(forceRefresh: true),
      ApiService.getRoles(forceRefresh: true),
    ]);
    if (mounted) {
      setState(() {
        _departments = results[0];
        _allUsers = results[1];
        _roles = results[2];
        if (_departments.isNotEmpty &&
            (_selectedDeptId == null || !_departments.any((d) => d['id'].toString() == _selectedDeptId))) {
          _selectedDeptId = _departments.first['id'].toString();
        } else if (_departments.isEmpty) {
          _selectedDeptId = null;
        }
        _isLoading = false;
      });
    }
  }

  Map<String, dynamic>? get _selectedDepartment {
    if (_selectedDeptId == null) return null;
    for (final d in _departments) {
      if (d['id'].toString() == _selectedDeptId) {
        return Map<String, dynamic>.from(d);
      }
    }
    return null;
  }

  void _openDepartmentFormDialog({Map<String, dynamic>? existing}) {
    final isEdit = existing != null;
    final nameCtrl = TextEditingController(text: existing?['name'] ?? '');
    final descCtrl = TextEditingController(text: existing?['description'] ?? '');
    String? headId = existing?['head']?.toString();
    final Set<String> initialMemberIds = {};
    bool saving = false;
    String? errorMsg;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          title: Text(isEdit ? 'Edit Department' : 'Create Department', style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w800)),
          content: SizedBox(
            width: 460,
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
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'Department Name *', hintText: 'e.g. Engineering, Design, Operations'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: descCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(labelText: 'Description', hintText: 'Responsibilities and scope'),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String?>(
                    value: _allUsers.any((u) => u['id'].toString() == headId) ? headId : null,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Department Head (Optional)'),
                    items: [
                      const DropdownMenuItem<String?>(value: null, child: Text('No head assigned')),
                      ..._allUsers.map((u) => DropdownMenuItem<String?>(
                            value: u['id'].toString(),
                            child: Text('${u['full_name']} (${u['email']})', overflow: TextOverflow.ellipsis),
                          )),
                    ],
                    onChanged: (val) => setDlgState(() => headId = val),
                  ),
                  if (!isEdit && _allUsers.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text('Add Initial Members (Optional)', style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _allUsers.map((u) {
                        final uid = u['id'].toString();
                        final selected = initialMemberIds.contains(uid);
                        return FilterChip(
                          label: Text(u['full_name'] ?? 'User', style: GoogleFonts.inter(fontSize: 12)),
                          selected: selected,
                          selectedColor: AppColors.pale,
                          checkmarkColor: AppColors.teal,
                          onSelected: (val) {
                            setDlgState(() {
                              if (val) {
                                initialMemberIds.add(uid);
                              } else {
                                initialMemberIds.remove(uid);
                              }
                            });
                          },
                        );
                      }).toList(),
                    ),
                  ],
                ],
              ),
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
                      final res = isEdit
                          ? await ApiService.updateDepartment(
                              existing['id'].toString(),
                              name: name,
                              description: descCtrl.text.trim(),
                              headId: headId ?? '',
                            )
                          : await ApiService.createDepartment(
                              name: name,
                              description: descCtrl.text.trim(),
                              headId: headId,
                              memberIds: initialMemberIds.toList(),
                            );
                      if (res['success'] == true) {
                        final newId = res['data']?['id']?.toString();
                        if (ctx.mounted) Navigator.pop(ctx);
                        await _loadData(showLoading: false);
                        if (newId != null && mounted) {
                          setState(() => _selectedDeptId = newId);
                        }
                      } else {
                        setDlgState(() {
                          saving = false;
                          errorMsg = res['error'] ?? 'Failed to save department.';
                        });
                      }
                    },
              child: saving
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Text(isEdit ? 'Save Changes' : 'Create Department'),
            ),
          ],
        ),
      ),
    );
  }

  void _openAddExistingMembersDialog(Map<String, dynamic> dept) {
    final deptId = dept['id'].toString();
    final currentMemberIds = ((dept['members'] as List?) ?? []).map((m) => m['id'].toString()).toSet();
    final candidates = _allUsers.where((u) => !currentMemberIds.contains(u['id'].toString())).toList();
    final Set<String> selectedIds = {};
    bool saving = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          title: Text('Add Members to ${dept['name']}', style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w800)),
          content: SizedBox(
            width: 440,
            child: candidates.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      'All existing company users are already in ${dept['name']}. You can create a new user directly into this department instead.',
                      style: GoogleFonts.inter(fontSize: 13, color: AppColors.muted),
                    ),
                  )
                : SizedBox(
                    height: 260,
                    child: ListView.builder(
                      itemCount: candidates.length,
                      itemBuilder: (_, idx) {
                        final u = candidates[idx];
                        final uid = u['id'].toString();
                        final currentDept = u['department_details']?['name'];
                        return CheckboxListTile(
                          value: selectedIds.contains(uid),
                          activeColor: AppColors.teal,
                          title: Text(u['full_name'] ?? 'User', style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w600)),
                          subtitle: Text(
                            currentDept != null
                                ? '${u['email']} · Currently in $currentDept'
                                : '${u['email']} · Unassigned',
                            style: GoogleFonts.inter(fontSize: 11, color: AppColors.muted),
                          ),
                          onChanged: (val) {
                            setDlgState(() {
                              if (val == true) {
                                selectedIds.add(uid);
                              } else {
                                selectedIds.remove(uid);
                              }
                            });
                          },
                        );
                      },
                    ),
                  ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            if (candidates.isNotEmpty)
              ElevatedButton(
                onPressed: (saving || selectedIds.isEmpty)
                    ? null
                    : () async {
                        setDlgState(() => saving = true);
                        final res = await ApiService.addDepartmentMembers(deptId, selectedIds.toList());
                        if (res['success'] == true) {
                          if (ctx.mounted) Navigator.pop(ctx);
                          await _loadData(showLoading: false);
                        } else {
                          setDlgState(() => saving = false);
                        }
                      },
                child: saving
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : Text('Add Selected (${selectedIds.length})'),
              ),
          ],
        ),
      ),
    );
  }

  void _openQuickCreateMemberDialog(Map<String, dynamic> dept) {
    final fullNameCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final passwordCtrl = TextEditingController();
    String? selectedRoleId = _roles.isNotEmpty
        ? (_roles.firstWhere((r) => r['name'] == 'Member', orElse: () => _roles.first)['id']?.toString())
        : null;
    bool saving = false;
    String? errorMsg;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          title: Text('Add New Member to ${dept['name']}', style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w800)),
          content: SizedBox(
            width: 420,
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
                TextField(controller: fullNameCtrl, decoration: const InputDecoration(labelText: 'Full Name *')),
                const SizedBox(height: 12),
                TextField(controller: emailCtrl, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Work Email *')),
                const SizedBox(height: 12),
                TextField(controller: passwordCtrl, decoration: const InputDecoration(labelText: 'Login Password *', hintText: 'Min 8 characters')),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: selectedRoleId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Role *'),
                  items: _roles.map((r) => DropdownMenuItem<String>(value: r['id'].toString(), child: Text(r['name'] ?? 'Role'))).toList(),
                  onChanged: (val) => setDlgState(() => selectedRoleId = val),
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
                      if (fullNameCtrl.text.trim().isEmpty || !emailCtrl.text.contains('@') || passwordCtrl.text.length < 8 || selectedRoleId == null) {
                        setDlgState(() => errorMsg = 'Name, valid email, 8+ char password, and role are required.');
                        return;
                      }
                      setDlgState(() {
                        saving = true;
                        errorMsg = null;
                      });
                      final res = await ApiService.createTeamUser(
                        fullName: fullNameCtrl.text.trim(),
                        email: emailCtrl.text.trim(),
                        password: passwordCtrl.text,
                        roleId: selectedRoleId!,
                        departmentId: dept['id'].toString(),
                      );
                      if (res['success'] == true) {
                        if (ctx.mounted) Navigator.pop(ctx);
                        await _loadData(showLoading: false);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('${fullNameCtrl.text.trim()} added to ${dept['name']}.')),
                          );
                        }
                      } else {
                        setDlgState(() {
                          saving = false;
                          errorMsg = res['error'] ?? 'Failed to add member.';
                        });
                      }
                    },
              child: saving
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Text('Create & Add'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final isWide = width >= 960;
    final selected = _selectedDepartment;

    return Scaffold(
      backgroundColor: AppColors.paper,
      body: RefreshIndicator(
        onRefresh: () => _loadData(showLoading: false),
        child: Padding(
          padding: EdgeInsets.all(width < 860 ? 16 : 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 16,
                runSpacing: 12,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Departments', style: GoogleFonts.inter(fontSize: 26, fontWeight: FontWeight.w700, letterSpacing: -0.8)),
                      const SizedBox(height: 4),
                      Text('Create company departments and view or manage department members.', style: GoogleFonts.inter(fontSize: 13, color: AppColors.muted)),
                    ],
                  ),
                  ElevatedButton.icon(
                    onPressed: () => _openDepartmentFormDialog(),
                    icon: const Icon(Icons.add_business, size: 16),
                    label: const Text('Add Department'),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              Expanded(
                child: _isLoading
                    ? const SkeletonLoader(width: double.infinity, height: 220, borderRadius: 20)
                    : _departments.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(Icons.apartment_outlined, size: 52, color: AppColors.muted),
                                const SizedBox(height: 14),
                                Text('No departments created yet.', style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700)),
                                const SizedBox(height: 6),
                                Text('Add departments like Engineering, Product, or Sales to organize your company users.', style: GoogleFonts.inter(fontSize: 12, color: AppColors.muted)),
                                const SizedBox(height: 18),
                                ElevatedButton.icon(
                                  onPressed: () => _openDepartmentFormDialog(),
                                  icon: const Icon(Icons.add, size: 16),
                                  label: const Text('Create First Department'),
                                ),
                              ],
                            ),
                          )
                        : isWide
                            ? Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(flex: 42, child: _buildDepartmentsList(isWide: true)),
                                  const SizedBox(width: 20),
                                  Expanded(
                                    flex: 58,
                                    child: selected != null
                                        ? _buildMembersPanel(selected)
                                        : const SizedBox.shrink(),
                                  ),
                                ],
                              )
                            : ListView(
                                children: [
                                  _buildDepartmentsList(isWide: false),
                                  if (selected != null) ...[
                                    const SizedBox(height: 18),
                                    _buildMembersPanel(selected, shrinkWrap: true),
                                  ],
                                ],
                              ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDepartmentsList({required bool isWide}) {
    return ListView.builder(
      shrinkWrap: !isWide,
      physics: isWide ? null : const NeverScrollableScrollPhysics(),
      itemCount: _departments.length,
      itemBuilder: (context, idx) {
        final d = _departments[idx];
        final isSelected = d['id'].toString() == _selectedDeptId;
        final memberCount = d['member_count'] ?? ((d['members'] as List?)?.length ?? 0);
        final headName = d['head_details']?['full_name'];

        return GestureDetector(
          onTap: () => setState(() => _selectedDeptId = d['id'].toString()),
          child: Container(
            margin: const EdgeInsets.only(bottom: 12),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                child: Container(
                  padding: const EdgeInsets.all(18),
                  decoration: AppleGlass.decoration(
                    radius: 20,
                    color: isSelected ? AppColors.pale.withValues(alpha: 0.78) : null,
                    borderColor: isSelected ? AppColors.teal : null,
                    glow: isSelected,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              d['name'] ?? 'Department',
                              style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.ink),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.9),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: AppColors.line),
                            ),
                            child: Text(
                              '$memberCount ${memberCount == 1 ? 'member' : 'members'}',
                              style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.teal),
                            ),
                          ),
                        ],
                      ),
                      if ((d['description'] ?? '').toString().isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          d['description'],
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(fontSize: 12, color: AppColors.muted),
                        ),
                      ],
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            headName != null ? 'Head: $headName' : 'No head assigned',
                            style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.muted),
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.edit_outlined, size: 17, color: AppColors.ink),
                                tooltip: 'Edit Department',
                                onPressed: () => _openDepartmentFormDialog(existing: d),
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline, size: 17, color: AppColors.error),
                                tooltip: 'Delete Department',
                                onPressed: () async {
                                  final ok = await showDialog<bool>(
                                    context: context,
                                    builder: (ctx) => AlertDialog(
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                                      title: const Text('Delete Department'),
                                      content: Text('Delete "${d['name']}"? Existing members will remain active without a department.'),
                                      actions: [
                                        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                                        ElevatedButton(
                                          style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
                                          onPressed: () => Navigator.pop(ctx, true),
                                          child: const Text('Delete'),
                                        ),
                                      ],
                                    ),
                                  );
                                  if (ok == true) {
                                    await ApiService.deleteDepartment(d['id'].toString());
                                    _loadData(showLoading: false);
                                  }
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildMembersPanel(Map<String, dynamic> dept, {bool shrinkWrap = false}) {
    final members = (dept['members'] as List?) ?? [];
    final headName = dept['head_details']?['full_name'];

    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: AppleGlass.decoration(radius: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: shrinkWrap ? MainAxisSize.min : MainAxisSize.max,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 12,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${dept['name']} Members', style: GoogleFonts.inter(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.ink)),
                      const SizedBox(height: 4),
                      Text(
                        headName != null ? 'Department Head: $headName · ${members.length} members' : '${members.length} department members',
                        style: GoogleFonts.inter(fontSize: 12, color: AppColors.muted),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => _openAddExistingMembersDialog(dept),
                        icon: const Icon(Icons.group_add_outlined, size: 15),
                        label: const Text('Add Existing Member'),
                      ),
                      ElevatedButton.icon(
                        onPressed: () => _openQuickCreateMemberDialog(dept),
                        icon: const Icon(Icons.person_add, size: 15),
                        label: const Text('New Member'),
                      ),
                    ],
                  ),
                ],
              ),
              const Divider(height: 26, color: AppColors.line),
              if (members.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 36),
                  child: Center(
                    child: Column(
                      children: [
                        const Icon(Icons.people_outline, size: 40, color: AppColors.muted),
                        const SizedBox(height: 10),
                        Text('No members in ${dept['name']} yet.', style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 4),
                        Text('Add existing company users or create a new member above.', style: GoogleFonts.inter(fontSize: 12, color: AppColors.muted)),
                      ],
                    ),
                  ),
                )
              else if (shrinkWrap)
                Column(children: members.map((m) => _buildMemberRow(dept, m)).toList())
              else
                Expanded(
                  child: ListView.separated(
                    itemCount: members.length,
                    separatorBuilder: (_, __) => const Divider(height: 1, color: AppColors.line),
                    itemBuilder: (_, idx) => _buildMemberRow(dept, members[idx]),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMemberRow(Map<String, dynamic> dept, dynamic member) {
    final name = (member['full_name'] ?? 'Member').toString();
    final email = (member['email'] ?? '').toString();
    final roleName = (member['role_name'] ?? 'Member').toString();
    final userObj = _allUsers.firstWhere((u) => u['id'].toString() == member['id'].toString(), orElse: () => null);
    final projectsCount = ((userObj?['assigned_projects'] as List?) ?? []).length;
    final openTasks = (userObj?['open_tasks_count'] as int?) ?? 0;

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      leading: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(color: const Color(0xFFDFEAD5), borderRadius: BorderRadius.circular(10)),
        child: Center(
          child: Text(name.isNotEmpty ? name[0].toUpperCase() : 'U', style: GoogleFonts.inter(fontWeight: FontWeight.w800, color: AppColors.teal2)),
        ),
      ),
      title: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(name, style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.ink)),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(color: AppColors.pale, borderRadius: BorderRadius.circular(6)),
            child: Text(roleName.toUpperCase(), style: GoogleFonts.inter(fontSize: 9, fontWeight: FontWeight.w800, color: AppColors.teal2)),
          ),
        ],
      ),
      subtitle: Text(
        '$email · $projectsCount projects · $openTasks open tasks',
        style: GoogleFonts.inter(fontSize: 12, color: AppColors.muted),
      ),
      trailing: IconButton(
        tooltip: 'Remove from department',
        icon: const Icon(Icons.person_remove_outlined, size: 18, color: AppColors.error),
        onPressed: () async {
          await ApiService.removeDepartmentMember(dept['id'].toString(), member['id'].toString());
          _loadData(showLoading: false);
        },
      ),
    );
  }
}
