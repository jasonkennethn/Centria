import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:centria/theme/app_theme.dart';
import 'package:centria/services/api_service.dart';
import 'package:centria/services/realtime_service.dart';
import 'package:centria/widgets/skeleton_loader.dart';

class TasksScreen extends StatefulWidget {
  const TasksScreen({super.key});

  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  List<dynamic> _tasks = [];
  List<dynamic> _projects = [];
  List<dynamic> _users = [];
  bool _isLoading = true;
  StreamSubscription? _tasksSub;

  final List<Map<String, String>> _columns = [
    {'key': 'todo', 'label': 'To Do'},
    {'key': 'in_progress', 'label': 'In Progress'},
    {'key': 'in_review', 'label': 'In Review'},
    {'key': 'done', 'label': 'Done'},
  ];

  @override
  void initState() {
    super.initState();
    _tasks = ApiService.cachedTasks ?? [];
    _projects = ApiService.cachedProjects ?? [];
    _users = ApiService.cachedUsers ?? [];
    _isLoading = _tasks.isEmpty;
    _loadTasks(showLoading: _isLoading);
    _subscribeRealtime();
  }

  void _subscribeRealtime() {
    _tasksSub = RealtimeService.instance.tasksStream.listen((event) {
      final eventName = event['event'];
      final data = event['data'] as Map<String, dynamic>? ?? {};
      if (eventName == 'task_updated') {
        final taskId = data['id'];
        final idx = _tasks.indexWhere((t) => t['id'] == taskId);
        if (idx != -1 && mounted) {
          setState(() {
            _tasks[idx] = {..._tasks[idx], ...data};
          });
        } else {
          _loadTasks(showLoading: false);
        }
      } else if (eventName == 'task_created' || eventName == 'task_comment_created') {
        _loadTasks(showLoading: false);
      }
    });
  }

  @override
  void dispose() {
    _tasksSub?.cancel();
    super.dispose();
  }

  Future<void> _loadTasks({bool showLoading = true}) async {
    if (showLoading) setState(() => _isLoading = true);
    final results = await Future.wait([
      ApiService.getTasks(forceRefresh: true),
      ApiService.getProjects(forceRefresh: true),
      ApiService.getTeamUsers(forceRefresh: true),
    ]);
    if (mounted) {
      setState(() {
        _tasks = results[0];
        _projects = results[1];
        _users = results[2];
        _isLoading = false;
      });
    }
  }

  Future<void> _moveTask(String taskId, String newStatus) async {
    final idx = _tasks.indexWhere((t) => t['id'] == taskId);
    if (idx != -1) {
      setState(() {
        _tasks[idx] = {..._tasks[idx], 'status': newStatus};
      });
    }
    final ok = await ApiService.updateTaskStatus(taskId, newStatus);
    if (!ok && mounted) {
      _loadTasks(showLoading: false);
    }
  }

  void _openReassignDialog(Map<String, dynamic> task) {
    String? selectedAssigneeId = task['assignee']?.toString();
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text('Assign ${task['key']}', style: GoogleFonts.inter(fontSize: 17, fontWeight: FontWeight.w700)),
          content: SizedBox(
            width: 360,
            child: DropdownButtonFormField<String?>(
              value: _users.any((u) => u['id'].toString() == selectedAssigneeId) ? selectedAssigneeId : null,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Assignee'),
              items: [
                const DropdownMenuItem<String?>(value: null, child: Text('Unassigned')),
                ..._users.map((u) => DropdownMenuItem<String?>(
                      value: u['id'].toString(),
                      child: Text('${u['full_name']} (${u['role_details']?['name'] ?? 'Member'})', overflow: TextOverflow.ellipsis),
                    )),
              ],
              onChanged: (val) => setDlgState(() => selectedAssigneeId = val),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () async {
                await ApiService.updateTask(task['id'].toString(), assigneeId: selectedAssigneeId ?? '');
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) _loadTasks(showLoading: false);
              },
              child: const Text('Save Assignee'),
            ),
          ],
        ),
      ),
    );
  }

  void _openCreateTaskDialog() {
    final titleCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    String priority = 'medium';
    String? selectedProjectId = _projects.isNotEmpty ? _projects.first['id']?.toString() : null;
    String? selectedAssigneeId;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text('Create Issue / Task', style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w700)),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_projects.isNotEmpty) ...[
                    DropdownButtonFormField<String>(
                      value: selectedProjectId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Project *'),
                      items: _projects
                          .map((p) => DropdownMenuItem<String>(
                                value: p['id'].toString(),
                                child: Text('[${p['key']}] ${p['name']}', overflow: TextOverflow.ellipsis),
                              ))
                          .toList(),
                      onChanged: (val) => setDlgState(() => selectedProjectId = val),
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Task Title *', hintText: 'Implement responsive navbar')),
                  const SizedBox(height: 12),
                  TextField(controller: descCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'Description', hintText: 'Optional details')),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: priority,
                    decoration: const InputDecoration(labelText: 'Priority'),
                    items: const [
                      DropdownMenuItem(value: 'low', child: Text('Low')),
                      DropdownMenuItem(value: 'medium', child: Text('Medium')),
                      DropdownMenuItem(value: 'high', child: Text('High')),
                      DropdownMenuItem(value: 'urgent', child: Text('Urgent')),
                    ],
                    onChanged: (val) => setDlgState(() => priority = val ?? 'medium'),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String?>(
                    value: selectedAssigneeId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Assign To'),
                    items: [
                      const DropdownMenuItem<String?>(value: null, child: Text('Unassigned')),
                      ..._users.map((u) => DropdownMenuItem<String?>(
                            value: u['id'].toString(),
                            child: Text('${u['full_name']} (${u['role_details']?['name'] ?? 'Member'})', overflow: TextOverflow.ellipsis),
                          )),
                    ],
                    onChanged: (val) => setDlgState(() => selectedAssigneeId = val),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () async {
                final title = titleCtrl.text.trim();
                if (title.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Please enter a task title.')),
                  );
                  return;
                }
                if (selectedProjectId == null) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('No project available. Please create a project first.')),
                  );
                  return;
                }
                await ApiService.createTask(
                  projectId: selectedProjectId!,
                  title: title,
                  description: descCtrl.text.trim(),
                  priority: priority,
                  assigneeId: selectedAssigneeId,
                );
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) _loadTasks(showLoading: false);
              },
              child: const Text('Create Task'),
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
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 6,
                      children: [
                        Text('Tasks & Issues', style: GoogleFonts.inter(fontSize: 26, fontWeight: FontWeight.w700, letterSpacing: -0.8)),
                        ValueListenableBuilder<bool>(
                          valueListenable: RealtimeService.instance.isConnected,
                          builder: (ctx, connected, _) {
                            if (!connected) return const SizedBox.shrink();
                            return Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: const Color(0xFFE8F5E9),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: const Color(0xFFA5D6A7)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 7,
                                    height: 7,
                                    decoration: const BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Color(0xFF2E7D32),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    'Live Synced',
                                    style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700, color: const Color(0xFF2E7D32)),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text('Kanban execution board across active projects.', style: GoogleFonts.inter(fontSize: 13, color: AppColors.muted)),
                  ],
                ),
                ElevatedButton.icon(
                  onPressed: _openCreateTaskDialog,
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('New Issue'),
                ),
              ],
            ),
            const SizedBox(height: 28),

            Expanded(
              child: _isLoading
                  ? Row(
                      children: List.generate(
                        isMobile ? 1 : 4,
                        (i) => Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(right: i < 3 ? 12 : 0),
                            child: const SkeletonLoader(width: double.infinity, height: double.infinity, borderRadius: 16),
                          ),
                        ),
                      ),
                    )
                  : width < 1140
                      ? SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: _columns.map((c) {
                              return Container(
                                width: 290,
                                margin: const EdgeInsets.only(right: 14),
                                child: _buildKanbanColumn(c['key']!, c['label']!),
                              );
                            }).toList(),
                          ),
                        )
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: _columns.map((c) {
                            return Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 6),
                                child: _buildKanbanColumn(c['key']!, c['label']!),
                              ),
                            );
                          }).toList(),
                        ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildKanbanColumn(String statusKey, String label) {
    final colTasks = _tasks.where((t) => t['status'] == statusKey).toList();

    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFFF2F5F0).withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: Colors.white.withValues(alpha: 0.9), width: 1.2),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.03),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(label, style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.ink)),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: Colors.black.withValues(alpha: 0.06)),
                    ),
                    child: Text('${colTasks.length}', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.muted)),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              Expanded(
                child: ListView.builder(
                  itemCount: colTasks.length,
                  itemBuilder: (context, idx) {
                    final task = colTasks[idx];
                    final priority = task['priority'] as String? ?? 'medium';
                    final isUrgent = priority == 'urgent' || priority == 'high';
                    final assigneeName = task['assignee_details']?['full_name']?.toString() ?? 'Unassigned';

                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(15),
                      decoration: AppleGlass.decoration(radius: 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(task['key'] as String? ?? '', style: GoogleFonts.inter(fontSize: 10, fontWeight: FontWeight.w800, color: AppColors.teal)),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: isUrgent ? AppColors.amberPale : AppColors.soft,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(priority.toUpperCase(), style: GoogleFonts.inter(fontSize: 8, fontWeight: FontWeight.w800, color: isUrgent ? AppColors.amber : AppColors.ink)),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(task['title'] as String, style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w600, height: 1.35)),
                          const SizedBox(height: 12),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  'Assignee: $assigneeName',
                                  style: GoogleFonts.inter(fontSize: 10, color: AppColors.muted, fontWeight: FontWeight.w600),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              PopupMenuButton<String>(
                                icon: const Icon(Icons.more_horiz, size: 16),
                                onSelected: (action) {
                                  if (action == '__assign__') {
                                    _openReassignDialog(task);
                                  } else {
                                    _moveTask(task['id'], action);
                                  }
                                },
                                itemBuilder: (context) => [
                                  const PopupMenuItem(value: '__assign__', child: Text('Assign / Reassign User')),
                                  const PopupMenuDivider(),
                                  ..._columns
                                      .where((c) => c['key'] != statusKey)
                                      .map((c) => PopupMenuItem(value: c['key'], child: Text('Move to ${c['label']}'))),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
