import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:centria/theme/app_theme.dart';
import 'package:centria/services/auth_state.dart';
import 'package:centria/services/api_service.dart';
import 'package:centria/services/realtime_service.dart';
import 'package:centria/screens/dashboard_screen.dart';
import 'package:centria/screens/projects_screen.dart';
import 'package:centria/screens/tasks_screen.dart';
import 'package:centria/screens/knowledge_screen.dart';
import 'package:centria/screens/approvals_screen.dart';
import 'package:centria/screens/users_screen.dart';
import 'package:centria/screens/departments_screen.dart';
import 'package:centria/screens/platform_admin_screen.dart';
import 'package:centria/widgets/ai_assistant_sheet.dart';
import 'package:centria/widgets/app_download_dialog.dart';
import 'package:centria/widgets/app_icons.dart';

class AppShell extends StatefulWidget {
  final int initialIndex;
  final String? initialTab;
  const AppShell({super.key, this.initialIndex = 0, this.initialTab});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  late String _currentTab;
  StreamSubscription? _notifSub;
  int _unreadNotifs = 1;
  final List<Map<String, dynamic>> _liveNotifications = [
    {
      'title': 'Neon DB Realtime Connected',
      'message': 'Live synchronization active for tasks, approvals, and Gemini token streaming.',
      'time': 'Just now',
      'type': 'system',
    }
  ];

  @override
  void initState() {
    super.initState();
    _currentTab = widget.initialTab ?? _tabFromIndex(widget.initialIndex);
    ApiService.prefetchWorkspace();
    RealtimeService.instance.connect();
    _subscribeNotifications();
    AuthState().addListener(_onAuthChanged);
  }

  void _onAuthChanged() {
    if (mounted) setState(() {});
  }

  String _tabFromIndex(int idx) {
    switch (idx) {
      case 1:
        return 'projects';
      case 2:
        return 'tasks';
      case 3:
        return 'knowledge';
      case 4:
        return 'approvals';
      case 5:
        return 'users';
      case 6:
        return 'departments';
      case 7:
        return 'admin';
      default:
        return 'dashboard';
    }
  }

  void _subscribeNotifications() {
    _notifSub = RealtimeService.instance.notificationsStream.listen((event) {
      if (mounted) {
        final data = event['data'] as Map<String, dynamic>? ?? {};
        final title = data['title'] ?? 'Workspace Notification';
        final msg = data['message'] ?? '';
        setState(() {
          _unreadNotifs++;
          _liveNotifications.insert(0, {
            'title': title,
            'message': msg,
            'time': 'Just now',
            'type': data['resource_type'] ?? 'alert',
          });
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            backgroundColor: AppColors.ink,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            content: Row(
              children: [
                AppIcons.bell(color: AppColors.lime, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: GoogleFonts.inter(fontWeight: FontWeight.w700, color: Colors.white, fontSize: 13)),
                      if (msg.isNotEmpty)
                        Text(msg, style: GoogleFonts.inter(color: AppColors.muted, fontSize: 12), maxLines: 2, overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
              ],
            ),
            duration: const Duration(seconds: 4),
          ),
        );
      }
    });
  }

  void _openNotificationsSheet() {
    setState(() => _unreadNotifs = 0);
    final width = MediaQuery.of(context).size.width;
    final isDesktop = width >= 860;

    Widget buildSheetContent(BuildContext ctx, StateSetter setSheetState) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        constraints: BoxConstraints(maxHeight: isDesktop ? 520 : MediaQuery.of(context).size.height * 0.7),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    AppIcons.bell(color: AppColors.ink, size: 20),
                    const SizedBox(width: 10),
                    Text('Live Notifications', style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.ink)),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_liveNotifications.isNotEmpty)
                      TextButton(
                        onPressed: () {
                          setState(() => _liveNotifications.clear());
                          setSheetState(() {});
                        },
                        child: Text('Clear All', style: GoogleFonts.inter(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w600)),
                      ),
                    if (isDesktop)
                      IconButton(
                        onPressed: () => Navigator.pop(ctx),
                        icon: AppIcons.close(size: 18, color: AppColors.ink),
                        tooltip: 'Close',
                      ),
                  ],
                ),
              ],
            ),
            const Divider(height: 20, color: AppColors.line),
            if (_liveNotifications.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: Center(
                  child: Column(
                    children: [
                      AppIcons.bell(size: 36, color: AppColors.muted),
                      const SizedBox(height: 12),
                      Text('No new notifications', style: GoogleFonts.inter(fontSize: 14, color: AppColors.muted)),
                    ],
                  ),
                ),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _liveNotifications.length,
                  separatorBuilder: (context, index) => const Divider(height: 1, color: AppColors.line),
                  itemBuilder: (ctx, i) {
                    final n = _liveNotifications[i];
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                      leading: Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: n['type'] == 'task' ? const Color(0xFFE8F5E9) : const Color(0xFFEDE7F6),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Center(
                          child: n['type'] == 'task'
                              ? AppIcons.checkCircle(size: 18, color: AppColors.teal, filled: true)
                              : AppIcons.bolt(size: 18, color: AppColors.violet),
                        ),
                      ),
                      title: Text(n['title'] ?? '', style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.ink)),
                      subtitle: Text(n['message'] ?? '', style: GoogleFonts.inter(fontSize: 12, color: AppColors.muted)),
                      trailing: Text(n['time'] ?? '', style: GoogleFonts.inter(fontSize: 11, color: AppColors.muted)),
                    );
                  },
                ),
              ),
          ],
        ),
      );
    }

    if (isDesktop) {
      showDialog(
        context: context,
        barrierColor: Colors.black.withValues(alpha: 0.35),
        builder: (dialogCtx) => StatefulBuilder(
          builder: (dialogCtx, setSheetState) => Dialog(
            backgroundColor: Colors.transparent,
            elevation: 0,
            insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.90),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.9), width: 1.5),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.15),
                          blurRadius: 36,
                          offset: const Offset(0, 12),
                        ),
                      ],
                    ),
                    child: buildSheetContent(dialogCtx, setSheetState),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    } else {
      showModalBottomSheet(
        context: context,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        backgroundColor: Colors.white,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setSheetState) => buildSheetContent(ctx, setSheetState),
        ),
      );
    }
  }

  @override
  void dispose() {
    AuthState().removeListener(_onAuthChanged);
    _notifSub?.cancel();
    super.dispose();
  }

  void _openAiAssistant() {
    String ctx = 'general';
    if (_currentTab == 'dashboard') ctx = 'reporting';
    if (_currentTab == 'projects') ctx = 'project';
    if (_currentTab == 'tasks') ctx = 'task';
    if (_currentTab == 'knowledge') ctx = 'document';

    final width = MediaQuery.of(context).size.width;
    final isDesktop = width >= 860;

    if (isDesktop) {
      showDialog(
        context: context,
        barrierColor: Colors.black.withValues(alpha: 0.35),
        builder: (dialogCtx) => Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620, maxHeight: 680),
            child: AiAssistantSheet(contextType: ctx, isDialog: true),
          ),
        ),
      );
    } else {
      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (ctx2) => AiAssistantSheet(contextType: ctx),
      );
    }
  }

  Widget _buildActiveScreen(bool canManageUsers, bool isSuper) {
    switch (_currentTab) {
      case 'projects':
        return const ProjectsScreen();
      case 'tasks':
        return const TasksScreen();
      case 'knowledge':
        return const KnowledgeScreen();
      case 'approvals':
        return const ApprovalsScreen();
      case 'users':
        return canManageUsers ? const UsersScreen() : const DashboardScreen();
      case 'departments':
        return canManageUsers
            ? DepartmentsScreen(onOpenUsers: () => setState(() => _currentTab = 'users'))
            : const DashboardScreen();
      case 'admin':
        return isSuper ? const PlatformAdminScreen() : const DashboardScreen();
      case 'dashboard':
      default:
        return const DashboardScreen();
    }
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final isMobile = width < 860;
    final auth = AuthState();
    final isSuper = auth.isPlatformAdmin;
    final canManageUsers = auth.canManageUsers;

    return Scaffold(
      backgroundColor: AppColors.paper,
      appBar: isMobile
          ? PreferredSize(
              preferredSize: const Size.fromHeight(56),
              child: ClipRRect(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                  child: AppBar(
                    backgroundColor: Colors.white.withValues(alpha: 0.72),
                    elevation: 0,
                    centerTitle: false,
                    title: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.asset(
                            'assets/images/logo.png',
                            width: 32,
                            height: 32,
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stackTrace) => Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(color: AppColors.teal, borderRadius: BorderRadius.circular(8)),
                              child: const Center(child: Text('c', style: TextStyle(color: AppColors.lime, fontSize: 18, fontWeight: FontWeight.bold))),
                            ),
                          ),
                        ),
                        Text('Centria', style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w800)),
                      ],
                    ),
                    actions: [
                      IconButton(
                        icon: Badge(
                          isLabelVisible: _unreadNotifs > 0,
                          label: Text('$_unreadNotifs', style: const TextStyle(fontSize: 10)),
                          child: AppIcons.bell(color: AppColors.ink, size: 20),
                        ),
                        onPressed: _openNotificationsSheet,
                      ),
                      IconButton(
                        icon: AppIcons.sparkles(color: AppColors.violet, size: 20),
                        onPressed: _openAiAssistant,
                      ),
                    ],
                  ),
                ),
              ),
            )
          : null,
      drawer: isMobile ? Drawer(child: _buildSidebar(auth, canManageUsers, isSuper)) : null,
      body: Stack(
        children: [
          Row(
            children: [
              if (!isMobile)
                SizedBox(
                  width: 240,
                  child: _buildSidebar(auth, canManageUsers, isSuper),
                ),
              Expanded(
                child: Column(
                  children: [
                    if (!isMobile) _buildTopBar(auth),
                    Expanded(child: _buildActiveScreen(canManageUsers, isSuper)),
                  ],
                ),
              ),
            ],
          ),
          const Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: AppDownloadHoverDialog(),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openAiAssistant,
        backgroundColor: AppColors.violet,
        foregroundColor: Colors.white,
        icon: AppIcons.sparkles(size: 18, color: Colors.white),
        label: Text('Ask AI', style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 13)),
      ),
    );
  }

  Widget _buildTopBar(AuthState auth) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 650;
        return ClipRRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
            child: Container(
              height: 64,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.72),
                border: Border(
                  bottom: BorderSide(
                    color: Colors.white.withValues(alpha: 0.8),
                    width: 1,
                  ),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.03),
                    blurRadius: 16,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      _getPageTitle(),
                      style: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.ink),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ValueListenableBuilder<bool>(
                        valueListenable: RealtimeService.instance.isConnected,
                        builder: (ctx, connected, _) {
                          if (!connected) return const SizedBox.shrink();
                          return Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: const Color(0xFFE8F5E9),
                              borderRadius: BorderRadius.circular(16),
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
                                if (!compact) ...[
                                  const SizedBox(width: 6),
                                  Text(
                                    'Neon DB Live',
                                    style: GoogleFonts.inter(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: const Color(0xFF2E7D32),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
                      const SizedBox(width: 10),
                      compact
                          ? IconButton(
                              onPressed: _openAiAssistant,
                              icon: AppIcons.sparkles(size: 18, color: AppColors.violet),
                              tooltip: 'Centria Assistant',
                            )
                          : OutlinedButton.icon(
                              onPressed: _openAiAssistant,
                              icon: AppIcons.sparkles(size: 14, color: AppColors.violet),
                              label: Text('Centria Assistant', style: GoogleFonts.inter(color: AppColors.violet, fontWeight: FontWeight.w700)),
                            ),
                      const SizedBox(width: 6),
                      IconButton(
                        icon: Badge(
                          isLabelVisible: _unreadNotifs > 0,
                          label: Text('$_unreadNotifs', style: const TextStyle(fontSize: 10)),
                          child: AppIcons.bell(color: AppColors.ink, size: 20),
                        ),
                        tooltip: 'Notifications',
                        onPressed: _openNotificationsSheet,
                      ),
                      const SizedBox(width: 10),
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(color: const Color(0xFFDFEAD5), borderRadius: BorderRadius.circular(10)),
                        child: Center(
                          child: Text(
                            auth.userName.isNotEmpty ? auth.userName[0].toUpperCase() : 'U',
                            style: GoogleFonts.inter(fontWeight: FontWeight.w800, color: const Color(0xFF45643D)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  String _getPageTitle() {
    switch (_currentTab) {
      case 'dashboard':
        return 'Workspace Overview';
      case 'projects':
        return 'Active Projects';
      case 'tasks':
        return 'Task Execution & Kanban';
      case 'knowledge':
        return 'Knowledge Base & Citations';
      case 'approvals':
        return 'Operational Approvals';
      case 'users':
        return 'Company Users & Work Assignments';
      case 'departments':
        return 'Departments & Members';
      case 'admin':
        return 'Platform Administration';
      default:
        return 'Centria Platform';
    }
  }

  Widget _buildSidebar(AuthState auth, bool canManageUsers, bool isSuper) {
    final roleLine = auth.departmentName != null && auth.departmentName!.isNotEmpty
        ? '${auth.roleName} · ${auth.departmentName}'
        : auth.roleName;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.76),
        border: Border(
          right: BorderSide(
            color: Colors.black.withValues(alpha: 0.06),
            width: 1,
          ),
        ),
      ),
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.asset(
                  'assets/images/logo.png',
                  width: 38,
                  height: 38,
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stackTrace) => Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(color: AppColors.teal, borderRadius: BorderRadius.circular(10)),
                    child: const Center(child: Text('c', style: TextStyle(color: AppColors.lime, fontSize: 22, fontWeight: FontWeight.bold))),
                  ),
                ),
              ),
              Text('Centria', style: GoogleFonts.inter(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -1.0, color: AppColors.ink)),
            ],
          ),
          const SizedBox(height: 10),

          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: const Color(0xFFF0F3EE), borderRadius: BorderRadius.circular(10)),
            child: Row(
              children: [
                Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(color: const Color(0xFFDFEAD5), borderRadius: BorderRadius.circular(6)),
                  child: Center(child: Text(auth.companyName.isNotEmpty ? auth.companyName[0].toUpperCase() : 'N', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: Color(0xFF45643D)))),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(auth.companyName, style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700), overflow: TextOverflow.ellipsis),
                      Text(roleLine, style: GoogleFonts.inter(fontSize: 9, color: AppColors.muted), overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          Text('WORKSPACE', style: GoogleFonts.inter(fontSize: 9, fontWeight: FontWeight.w800, color: AppColors.muted, letterSpacing: 0.8)),
          const SizedBox(height: 4),

          _navItem('dashboard', 'My Day', iconWidget: AppIcons.calendar(size: 19, color: _currentTab == 'dashboard' ? AppColors.teal : const Color(0xFF708078))),
          _navItem('projects', 'Projects', iconWidget: AppIcons.folder(size: 19, color: _currentTab == 'projects' ? AppColors.teal : const Color(0xFF708078))),
          _navItem('tasks', 'Issues & Tasks', iconWidget: AppIcons.checklist(size: 19, color: _currentTab == 'tasks' ? AppColors.teal : const Color(0xFF708078))),
          _navItem('knowledge', 'Knowledge', iconWidget: AppIcons.book(size: 19, color: _currentTab == 'knowledge' ? AppColors.teal : const Color(0xFF708078))),
          _navItem('approvals', 'Approvals', iconWidget: AppIcons.shieldCheck(size: 19, color: _currentTab == 'approvals' ? AppColors.amber : const Color(0xFF708078))),

          if (canManageUsers) ...[
            const SizedBox(height: 12),
            Text('COMPANY ADMIN', style: GoogleFonts.inter(fontSize: 9, fontWeight: FontWeight.w800, color: AppColors.teal, letterSpacing: 0.8)),
            const SizedBox(height: 4),
            _navItem('users', 'Users', iconWidget: AppIcons.users(size: 19, color: _currentTab == 'users' ? AppColors.teal : const Color(0xFF708078))),
            _navItem('departments', 'Departments', iconWidget: AppIcons.department(size: 19, color: _currentTab == 'departments' ? AppColors.teal : const Color(0xFF708078))),
          ],

          if (isSuper) ...[
            const SizedBox(height: 12),
            Text('PLATFORM', style: GoogleFonts.inter(fontSize: 9, fontWeight: FontWeight.w800, color: AppColors.teal, letterSpacing: 0.8)),
            const SizedBox(height: 4),
            _navItem('admin', 'Platform Admin', iconWidget: AppIcons.shieldCheck(size: 19, color: _currentTab == 'admin' ? AppColors.teal : const Color(0xFF708078))),
          ],

          const Spacer(),

          Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.line))),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(auth.userName, style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700), overflow: TextOverflow.ellipsis),
                      Text(auth.userEmail, style: GoogleFonts.inter(fontSize: 10, color: AppColors.muted), overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
                IconButton(
                  icon: AppIcons.close(size: 18, color: AppColors.muted),
                  tooltip: 'Logout',
                  onPressed: () async {
                    await auth.logout();
                    if (mounted) Navigator.pushReplacementNamed(context, '/');
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _navItem(String tabKey, String label, {Widget? iconWidget, IconData? icon}) {
    final active = _currentTab == tabKey;
    final color = active ? AppColors.teal : const Color(0xFF708078);
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 2),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        tileColor: active ? AppColors.teal.withValues(alpha: 0.12) : Colors.transparent,
        leading: iconWidget ?? Icon(icon, size: 19, color: color),
        title: Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 13,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? AppColors.teal2 : const Color(0xFF708078),
          ),
        ),
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        onTap: () {
          setState(() => _currentTab = tabKey);
          if (MediaQuery.of(context).size.width < 860) {
            Navigator.pop(context);
          }
        },
      ),
    );
  }
}
