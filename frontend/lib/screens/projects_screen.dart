import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:centria/theme/app_theme.dart';
import 'package:centria/services/api_service.dart';
import 'package:centria/widgets/skeleton_loader.dart';

class ProjectsScreen extends StatefulWidget {
  const ProjectsScreen({super.key});

  @override
  State<ProjectsScreen> createState() => _ProjectsScreenState();
}

class _ProjectsScreenState extends State<ProjectsScreen> {
  List<dynamic> _projects = [];
  List<dynamic> _users = [];
  List<dynamic> _departments = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _projects = ApiService.cachedProjects ?? [];
    _users = ApiService.cachedUsers ?? [];
    _departments = ApiService.cachedDepartments ?? [];
    _isLoading = _projects.isEmpty;
    _loadProjects(showLoading: _isLoading);
  }

  Future<void> _loadProjects({bool showLoading = true}) async {
    if (showLoading) setState(() => _isLoading = true);
    final results = await Future.wait([
      ApiService.getProjects(forceRefresh: true),
      ApiService.getTeamUsers(forceRefresh: true),
      ApiService.getDepartments(forceRefresh: true),
    ]);
    if (mounted) {
      setState(() {
        _projects = results[0];
        _users = results[1];
        _departments = results[2];
        _isLoading = false;
      });
    }
  }

  void _openProjectDialog({Map<String, dynamic>? existing}) {
    final isEdit = existing != null;
    final nameCtrl = TextEditingController(text: existing?['name'] ?? '');
    final keyCtrl = TextEditingController(text: existing?['key'] ?? '');
    final descCtrl = TextEditingController(text: existing?['description'] ?? '');
    String? selectedDeptId = existing?['department']?.toString();
    String? selectedLeadId = existing?['lead']?.toString();
    final Set<String> selectedMemberIds = ((existing?['members'] as List?) ?? [])
        .map((id) => id.toString())
        .toSet();
    bool saving = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          title: Text(isEdit ? 'Edit & Assign Project' : 'Create New Project', style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w700)),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Project Name *', hintText: 'Customer Portal Refresh')),
                  const SizedBox(height: 12),
                  if (!isEdit) ...[
                    TextField(controller: keyCtrl, decoration: const InputDecoration(labelText: 'Project Key (2-6 letters) *', hintText: 'POR')),
                    const SizedBox(height: 12),
                  ],
                  TextField(controller: descCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'Description', hintText: 'Scope and objectives')),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String?>(
                          value: _departments.any((d) => d['id'].toString() == selectedDeptId) ? selectedDeptId : null,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Department'),
                          items: [
                            const DropdownMenuItem<String?>(value: null, child: Text('No department')),
                            ..._departments.map((d) => DropdownMenuItem<String?>(
                                  value: d['id'].toString(),
                                  child: Text(d['name'] ?? 'Dept', overflow: TextOverflow.ellipsis),
                                )),
                          ],
                          onChanged: (val) => setDlgState(() => selectedDeptId = val),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DropdownButtonFormField<String?>(
                          value: _users.any((u) => u['id'].toString() == selectedLeadId) ? selectedLeadId : null,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Project Lead'),
                          items: [
                            const DropdownMenuItem<String?>(value: null, child: Text('No lead')),
                            ..._users.map((u) => DropdownMenuItem<String?>(
                                  value: u['id'].toString(),
                                  child: Text(u['full_name'] ?? 'User', overflow: TextOverflow.ellipsis),
                                )),
                          ],
                          onChanged: (val) => setDlgState(() => selectedLeadId = val),
                        ),
                      ),
                    ],
                  ),
                  if (_users.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text('Assigned Team Members', style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _users.map((u) {
                        final uid = u['id'].toString();
                        final selected = selectedMemberIds.contains(uid);
                        return FilterChip(
                          label: Text(u['full_name'] ?? 'User', style: GoogleFonts.inter(fontSize: 12)),
                          selected: selected,
                          selectedColor: AppColors.pale,
                          checkmarkColor: AppColors.teal,
                          onSelected: (val) {
                            setDlgState(() {
                              if (val) {
                                selectedMemberIds.add(uid);
                              } else {
                                selectedMemberIds.remove(uid);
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
                      final key = keyCtrl.text.trim().toUpperCase();
                      if (name.isEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Please enter a project name.')),
                        );
                        return;
                      }
                      if (!isEdit && (key.length < 2 || key.length > 6)) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Project key must be between 2 and 6 characters.')),
                        );
                        return;
                      }
                      setDlgState(() => saving = true);
                      if (isEdit) {
                        await ApiService.updateProject(
                          existing['id'].toString(),
                          name: name,
                          description: descCtrl.text.trim(),
                          departmentId: selectedDeptId ?? '',
                          leadId: selectedLeadId ?? '',
                          memberIds: selectedMemberIds.toList(),
                        );
                      } else {
                        await ApiService.createProject(
                          name: name,
                          key: key,
                          description: descCtrl.text.trim(),
                          departmentId: selectedDeptId,
                          leadId: selectedLeadId,
                          memberIds: selectedMemberIds.toList(),
                        );
                      }
                      if (ctx.mounted) Navigator.pop(ctx);
                      if (mounted) _loadProjects(showLoading: false);
                    },
              child: saving
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Text(isEdit ? 'Save Project' : 'Create Project'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.paper,
      body: Padding(
        padding: const EdgeInsets.all(28),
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
                    Text('Projects', style: GoogleFonts.inter(fontSize: 26, fontWeight: FontWeight.w700, letterSpacing: -0.8)),
                    const SizedBox(height: 4),
                    Text('Manage active deliverables, department ownership, and team assignments.', style: GoogleFonts.inter(fontSize: 13, color: AppColors.muted)),
                  ],
                ),
                ElevatedButton.icon(
                  onPressed: () => _openProjectDialog(),
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('New Project'),
                ),
              ],
            ),
            const SizedBox(height: 28),

            Expanded(
              child: _isLoading
                  ? GridView.builder(
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 380,
                        crossAxisSpacing: 16,
                        mainAxisSpacing: 16,
                        mainAxisExtent: 225,
                      ),
                      itemCount: 3,
                      itemBuilder: (ctx, i) => const SkeletonLoader(width: double.infinity, height: 225, borderRadius: 16),
                    )
                  : _projects.isEmpty
                      ? Center(child: Text('No projects yet. Create your first project!', style: GoogleFonts.inter(fontSize: 14, color: AppColors.muted)))
                      : GridView.builder(
                          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 380,
                            crossAxisSpacing: 16,
                            mainAxisSpacing: 16,
                            mainAxisExtent: 225,
                          ),
                          itemCount: _projects.length,
                          itemBuilder: (context, index) {
                            final p = _projects[index];
                            final deptName = p['department_details']?['name'];
                            final leadName = p['lead_details']?['full_name'];
                            final membersList = (p['members_details'] as List?) ?? [];

                            return ClipRRect(
                              borderRadius: BorderRadius.circular(22),
                              child: BackdropFilter(
                                filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                                child: Container(
                                  padding: const EdgeInsets.all(20),
                                  decoration: AppleGlass.decoration(radius: 22),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                                decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(6)),
                                                child: Text(p['key'] as String, style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.teal)),
                                              ),
                                              if (deptName != null) ...[
                                                const SizedBox(width: 6),
                                                Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                                  decoration: BoxDecoration(color: AppColors.violetPale, borderRadius: BorderRadius.circular(6)),
                                                  child: Text(deptName, style: GoogleFonts.inter(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.violet)),
                                                ),
                                              ],
                                            ],
                                          ),
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                                decoration: BoxDecoration(color: AppColors.pale, borderRadius: BorderRadius.circular(6)),
                                                child: Text(p['status'] as String, style: GoogleFonts.inter(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.teal2)),
                                              ),
                                              IconButton(
                                                icon: const Icon(Icons.edit_outlined, size: 16, color: AppColors.muted),
                                                tooltip: 'Edit & Assign Members',
                                                onPressed: () => _openProjectDialog(existing: p),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 10),
                                      Text(p['name'] as String, style: GoogleFonts.inter(fontSize: 17, fontWeight: FontWeight.w700, letterSpacing: -0.3), overflow: TextOverflow.ellipsis),
                                      const SizedBox(height: 4),
                                      Text(
                                        (p['description'] as String?)?.isNotEmpty == true ? p['description'] : 'No description provided.',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.inter(fontSize: 12, height: 1.4, color: AppColors.muted),
                                      ),
                                      const Spacer(),
                                      Text(
                                        'Lead: ${leadName ?? 'Unassigned'} · ${membersList.length} member${membersList.length == 1 ? '' : 's'}',
                                        style: GoogleFonts.inter(fontSize: 11, color: AppColors.muted, fontWeight: FontWeight.w600),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      const SizedBox(height: 4),
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text('${p['task_count'] ?? 0} tasks (${p['open_task_count'] ?? 0} open)', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.ink)),
                                          const Icon(Icons.arrow_forward, size: 16, color: AppColors.teal),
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
      ),
    );
  }
}
