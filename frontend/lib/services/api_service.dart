import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class ApiService {
  // Configurable base URLs via --dart-define=API_BASE_URL=... and --dart-define=WS_BASE_URL=...
  static const String _envApiBaseUrl = String.fromEnvironment('API_BASE_URL');
  static const String _envWsBaseUrl = String.fromEnvironment('WS_BASE_URL');

  static const String _defaultProductionUrl = 'https://centria-enterprise.onrender.com';
  static const String _defaultLocalUrl = 'http://127.0.0.1:8000';

  static String? _customBaseUrl;
  static set baseUrl(String url) => _customBaseUrl = url;

  // Dynamic Base URL: on web, if accessed from localhost or 127.0.0.1, use local backend
  static String get baseUrl {
    if (_customBaseUrl != null) return _customBaseUrl!;
    if (_envApiBaseUrl.isNotEmpty) return _envApiBaseUrl;

    if (kIsWeb) {
      final host = Uri.base.host;
      if (host == 'localhost' || host == '127.0.0.1' || host == '0.0.0.0' || host.isEmpty) {
        return _defaultLocalUrl;
      }
    }
    return kReleaseMode ? _defaultProductionUrl : _defaultLocalUrl;
  }

  // Persistent HTTP client with connection pooling and keep-alive (drastically cuts latency)
  static final http.Client _client = http.Client();

  // Hardware-backed secure storage for sensitive authentication credentials
  static const _secureStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: true),
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  );
  static String? _cachedAccessToken;
  static String? _cachedRefreshToken;

  // In-memory cache for ultra-fast instant UI rendering (0 ms latency)
  static Map<String, dynamic>? _cachedDashboard;
  static List<dynamic>? _cachedProjects;
  static List<dynamic>? _cachedTasks;
  static List<dynamic>? _cachedApprovals;
  static List<dynamic>? _cachedDocuments;
  static List<dynamic>? _cachedUsers;
  static List<dynamic>? _cachedDepartments;
  static List<dynamic>? _cachedRoles;
  static Map<String, dynamic>? _cachedMe;

  static Map<String, dynamic>? get cachedDashboard => _cachedDashboard;
  static List<dynamic>? get cachedProjects => _cachedProjects;
  static List<dynamic>? get cachedTasks => _cachedTasks;
  static List<dynamic>? get cachedApprovals => _cachedApprovals;
  static List<dynamic>? get cachedDocuments => _cachedDocuments;
  static List<dynamic>? get cachedUsers => _cachedUsers;
  static List<dynamic>? get cachedDepartments => _cachedDepartments;
  static List<dynamic>? get cachedRoles => _cachedRoles;
  static Map<String, dynamic>? get cachedMe => _cachedMe;

  static dynamic _parseJson(http.Response res) {
    if (res.body.isEmpty) return null;
    try {
      return jsonDecode(res.body);
    } catch (_) {
      return null;
    }
  }

  static String _extractError(dynamic data, String fallback) {
    if (data is Map) {
      if (data['error'] != null) return data['error'].toString();
      if (data['detail'] != null) return data['detail'].toString();
      for (final entry in data.entries) {
        final v = entry.value;
        if (v is List && v.isNotEmpty) return '${entry.key}: ${v.first}';
        if (v != null) return '${entry.key}: $v';
      }
    }
    return fallback;
  }

  static Future<String?> getToken() async {
    if (_cachedAccessToken != null) return _cachedAccessToken;
    try {
      _cachedAccessToken = await _secureStorage.read(key: 'access_token');
      if (_cachedAccessToken != null && _cachedAccessToken!.isNotEmpty) {
        return _cachedAccessToken;
      }
    } catch (_) {}

    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString('access_token');
      if (saved != null && saved.isNotEmpty) {
        _cachedAccessToken = saved;
        return _cachedAccessToken;
      }
    } catch (_) {}

    return _cachedAccessToken;
  }

  static Future<String?> getRefreshToken() async {
    if (_cachedRefreshToken != null) return _cachedRefreshToken;
    try {
      _cachedRefreshToken = await _secureStorage.read(key: 'refresh_token');
      if (_cachedRefreshToken != null && _cachedRefreshToken!.isNotEmpty) {
        return _cachedRefreshToken;
      }
    } catch (_) {}

    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString('refresh_token');
      if (saved != null && saved.isNotEmpty) {
        _cachedRefreshToken = saved;
        return _cachedRefreshToken;
      }
    } catch (_) {}

    return _cachedRefreshToken;
  }

  static Future<void> saveTokens({required String access, required String refresh}) async {
    _cachedAccessToken = access;
    _cachedRefreshToken = refresh;
    try {
      await _secureStorage.write(key: 'access_token', value: access);
      await _secureStorage.write(key: 'refresh_token', value: refresh);
    } catch (_) {}

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('access_token', access);
      await prefs.setString('refresh_token', refresh);
    } catch (_) {}
  }

  static Future<void> clearTokens() async {
    _cachedAccessToken = null;
    _cachedRefreshToken = null;
    _cachedDashboard = null;
    _cachedProjects = null;
    _cachedTasks = null;
    _cachedApprovals = null;
    _cachedDocuments = null;
    _cachedUsers = null;
    _cachedDepartments = null;
    _cachedRoles = null;
    _cachedMe = null;
    try {
      await _secureStorage.delete(key: 'access_token');
      await _secureStorage.delete(key: 'refresh_token');
    } catch (_) {}
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('access_token');
      await prefs.remove('refresh_token');
      await prefs.remove('user_data');
    } catch (_) {}
  }

  static Future<Map<String, String>> _headers({bool needsAuth = true}) async {
    final headers = {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (needsAuth) {
      final token = await getToken();
      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }
    }
    return headers;
  }

  // --- Auth APIs ---

  static Future<Map<String, dynamic>> login(String email, String password) async {
    try {
      final url = Uri.parse('$baseUrl/api/auth/login/');
      final res = await _client.post(
        url,
        headers: await _headers(needsAuth: false),
        body: jsonEncode({'email': email.trim(), 'password': password}),
      );
      final data = _parseJson(res);
      if (res.statusCode == 200 && data is Map<String, dynamic>) {
        await saveTokens(access: data['access'], refresh: data['refresh']);
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('user_data', jsonEncode(data['user']));
        prefetchWorkspace();
        return {'success': true, 'data': data};
      } else {
        final err = (data is Map)
            ? (data['detail'] ?? data['error'] ?? 'Sign in failed. Check your credentials.')
            : 'Server returned code ${res.statusCode}. Please verify backend is running.';
        return {'success': false, 'error': err.toString()};
      }
    } catch (e) {
      return {
        'success': false,
        'error': 'Connection error. Ensure the Centria backend server is running on $baseUrl',
      };
    }
  }

  static Future<Map<String, dynamic>> register({
    required String companyName,
    required String fullName,
    required String email,
    required String password,
  }) async {
    try {
      final url = Uri.parse('$baseUrl/api/auth/register/');
      final res = await _client.post(
        url,
        headers: await _headers(needsAuth: false),
        body: jsonEncode({
          'company_name': companyName.trim(),
          'full_name': fullName.trim(),
          'email': email.trim(),
          'password': password,
        }),
      );
      final data = _parseJson(res);
      if (res.statusCode == 201 && data is Map<String, dynamic>) {
        await saveTokens(access: data['access'], refresh: data['refresh']);
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('user_data', jsonEncode(data['user']));
        prefetchWorkspace();
        return {'success': true, 'data': data};
      } else {
        final err = (data is Map)
            ? (data['email'] ?? data['error'] ?? data['detail'] ?? 'Registration failed.')
            : 'Server returned code ${res.statusCode}.';
        return {'success': false, 'error': err is List ? err.first : err.toString()};
      }
    } catch (e) {
      return {
        'success': false,
        'error': 'Connection error. Ensure backend is running on $baseUrl',
      };
    }
  }

  static Future<Map<String, dynamic>> forgotPassword(String email) async {
    try {
      final url = Uri.parse('$baseUrl/api/auth/forgot-password/');
      final res = await _client.post(
        url,
        headers: await _headers(needsAuth: false),
        body: jsonEncode({'email': email.trim()}),
      );
      final data = _parseJson(res);
      return {'success': res.statusCode == 200, 'data': data};
    } catch (e) {
      return {'success': false, 'error': 'Connection error: $e'};
    }
  }

  static Future<Map<String, dynamic>> resetPassword({
    required String email,
    required String otpCode,
    required String newPassword,
  }) async {
    try {
      final url = Uri.parse('$baseUrl/api/auth/reset-password/');
      final res = await _client.post(
        url,
        headers: await _headers(needsAuth: false),
        body: jsonEncode({
          'email': email.trim(),
          'otp_code': otpCode.trim(),
          'new_password': newPassword,
        }),
      );
      final data = _parseJson(res);
      if (res.statusCode == 200) {
        return {'success': true, 'data': data};
      } else {
        final err = (data is Map) ? (data['error'] ?? data['detail'] ?? 'Reset failed.') : 'Reset failed.';
        return {'success': false, 'error': err.toString()};
      }
    } catch (e) {
      return {'success': false, 'error': 'Connection error: $e'};
    }
  }

  static Future<Map<String, dynamic>?> getMe({bool forceRefresh = false}) async {
    if (!forceRefresh && _cachedMe != null) {
      _fetchMeDirect();
      return _cachedMe;
    }
    return await _fetchMeDirect();
  }

  static Future<Map<String, dynamic>?> _fetchMeDirect() async {
    try {
      final url = Uri.parse('$baseUrl/api/auth/me/');
      final res = await _client.get(url, headers: await _headers());
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        _cachedMe = data;
        return data;
      }
    } catch (e) {
      debugPrint('getMe error: $e');
    }
    return _cachedMe;
  }

  // --- Roles, Users & Departments ---

  static Future<List<dynamic>> getRoles({bool forceRefresh = false}) async {
    if (!forceRefresh && _cachedRoles != null) {
      _fetchRolesDirect();
      return _cachedRoles!;
    }
    return await _fetchRolesDirect();
  }

  static Future<List<dynamic>> _fetchRolesDirect() async {
    try {
      final url = Uri.parse('$baseUrl/api/auth/roles/');
      final res = await _client.get(url, headers: await _headers());
      if (res.statusCode == 200) {
        final data = _parseJson(res);
        final list = (data is List ? data : (data?['results'] ?? [])) as List<dynamic>;
        _cachedRoles = list;
        return list;
      }
    } catch (e) {
      debugPrint('getRoles error: $e');
    }
    return _cachedRoles ?? [];
  }

  static Future<List<dynamic>> getTeamUsers({bool forceRefresh = false, bool includeInactive = false}) async {
    if (!includeInactive && !forceRefresh && _cachedUsers != null) {
      _fetchTeamUsersDirect(includeInactive: includeInactive);
      return _cachedUsers!;
    }
    return await _fetchTeamUsersDirect(includeInactive: includeInactive);
  }

  static Future<List<dynamic>> _fetchTeamUsersDirect({bool includeInactive = false}) async {
    try {
      final path = includeInactive ? '$baseUrl/api/auth/team/?include_inactive=1' : '$baseUrl/api/auth/team/';
      final res = await _client.get(Uri.parse(path), headers: await _headers());
      if (res.statusCode == 200) {
        final data = _parseJson(res);
        final list = (data is List ? data : (data?['results'] ?? [])) as List<dynamic>;
        if (!includeInactive) {
          _cachedUsers = list;
        }
        return list;
      }
    } catch (e) {
      debugPrint('getTeamUsers error: $e');
    }
    return _cachedUsers ?? [];
  }

  static Future<Map<String, dynamic>> createTeamUser({
    required String fullName,
    required String email,
    required String roleId,
    required String departmentId,
    String? password,
    List<String>? projectIds,
    List<String>? taskIds,
    List<Map<String, dynamic>>? newTasks,
  }) async {
    try {
      final url = Uri.parse('$baseUrl/api/auth/team/');
      final body = <String, dynamic>{
        'full_name': fullName.trim(),
        'email': email.trim(),
        'role_id': roleId,
        'department_id': departmentId,
      };
      if (password != null && password.trim().isNotEmpty) {
        body['password'] = password;
      }
      if (projectIds != null) body['project_ids'] = projectIds;
      if (taskIds != null) body['task_ids'] = taskIds;
      if (newTasks != null && newTasks.isNotEmpty) body['new_tasks'] = newTasks;

      final res = await _client.post(
        url,
        headers: await _headers(),
        body: jsonEncode(body),
      );
      final data = _parseJson(res);
      if (res.statusCode == 201 && data is Map<String, dynamic>) {
        _cachedUsers = null;
        _cachedDepartments = null;
        _cachedProjects = null;
        _cachedTasks = null;
        _cachedDashboard = null;
        return {'success': true, 'data': data};
      }
      return {'success': false, 'error': _extractError(data, 'Failed to create user.')};
    } catch (e) {
      return {'success': false, 'error': 'Connection error: $e'};
    }
  }

  static Future<Map<String, dynamic>> updateTeamUser(
    String userId, {
    String? fullName,
    String? roleId,
    String? departmentId,
    bool? isActive,
    String? password,
    List<String>? projectIds,
    List<String>? taskIds,
    List<Map<String, dynamic>>? newTasks,
  }) async {
    try {
      final url = Uri.parse('$baseUrl/api/auth/team/$userId/');
      final body = <String, dynamic>{};
      if (fullName != null) body['full_name'] = fullName.trim();
      if (roleId != null) body['role_id'] = roleId;
      if (departmentId != null) body['department_id'] = departmentId;
      if (isActive != null) body['is_active'] = isActive;
      if (password != null && password.trim().isNotEmpty) body['password'] = password;
      if (projectIds != null) body['project_ids'] = projectIds;
      if (taskIds != null) body['task_ids'] = taskIds;
      if (newTasks != null && newTasks.isNotEmpty) body['new_tasks'] = newTasks;

      final res = await _client.patch(
        url,
        headers: await _headers(),
        body: jsonEncode(body),
      );
      final data = _parseJson(res);
      if (res.statusCode == 200) {
        _cachedUsers = null;
        _cachedDepartments = null;
        _cachedProjects = null;
        _cachedTasks = null;
        _cachedDashboard = null;
        return {'success': true, 'data': data};
      }
      return {'success': false, 'error': _extractError(data, 'Failed to update user.')};
    } catch (e) {
      return {'success': false, 'error': 'Connection error: $e'};
    }
  }

  static Future<Map<String, dynamic>> assignWorkToUser(
    String userId, {
    List<String>? projectIds,
    List<String>? taskIds,
    List<Map<String, dynamic>>? newTasks,
    bool syncProjects = true,
  }) async {
    try {
      final url = Uri.parse('$baseUrl/api/auth/team/$userId/assign/');
      final body = <String, dynamic>{'sync_projects': syncProjects};
      if (projectIds != null) body['project_ids'] = projectIds;
      if (taskIds != null) body['task_ids'] = taskIds;
      if (newTasks != null && newTasks.isNotEmpty) body['new_tasks'] = newTasks;

      final res = await _client.post(
        url,
        headers: await _headers(),
        body: jsonEncode(body),
      );
      final data = _parseJson(res);
      if (res.statusCode == 200) {
        _cachedUsers = null;
        _cachedProjects = null;
        _cachedTasks = null;
        _cachedDashboard = null;
        return {'success': true, 'data': data};
      }
      return {'success': false, 'error': _extractError(data, 'Failed to assign work.')};
    } catch (e) {
      return {'success': false, 'error': 'Connection error: $e'};
    }
  }

  static Future<bool> deactivateTeamUser(String userId) async {
    try {
      final url = Uri.parse('$baseUrl/api/auth/team/$userId/');
      final res = await _client.delete(url, headers: await _headers());
      if (res.statusCode == 204 || res.statusCode == 200) {
        _cachedUsers = null;
        _cachedDepartments = null;
        _cachedDashboard = null;
        return true;
      }
    } catch (e) {
      debugPrint('deactivateTeamUser error: $e');
    }
    return false;
  }

  static Future<List<dynamic>> getDepartments({bool forceRefresh = false}) async {
    if (!forceRefresh && _cachedDepartments != null) {
      _fetchDepartmentsDirect();
      return _cachedDepartments!;
    }
    return await _fetchDepartmentsDirect();
  }

  static Future<List<dynamic>> _fetchDepartmentsDirect() async {
    try {
      final url = Uri.parse('$baseUrl/api/auth/departments/');
      final res = await _client.get(url, headers: await _headers());
      if (res.statusCode == 200) {
        final data = _parseJson(res);
        final list = (data is List ? data : (data?['results'] ?? [])) as List<dynamic>;
        _cachedDepartments = list;
        return list;
      }
    } catch (e) {
      debugPrint('getDepartments error: $e');
    }
    return _cachedDepartments ?? [];
  }

  static Future<Map<String, dynamic>> createDepartment({
    required String name,
    String description = '',
    String? headId,
    List<String>? memberIds,
  }) async {
    try {
      final url = Uri.parse('$baseUrl/api/auth/departments/');
      final body = <String, dynamic>{
        'name': name.trim(),
        'description': description.trim(),
      };
      if (headId != null && headId.isNotEmpty) body['head_id'] = headId;
      if (memberIds != null && memberIds.isNotEmpty) body['member_ids'] = memberIds;

      final res = await _client.post(
        url,
        headers: await _headers(),
        body: jsonEncode(body),
      );
      final data = _parseJson(res);
      if (res.statusCode == 201 && data is Map<String, dynamic>) {
        _cachedDepartments = null;
        _cachedUsers = null;
        _cachedDashboard = null;
        return {'success': true, 'data': data};
      }
      return {'success': false, 'error': _extractError(data, 'Failed to create department.')};
    } catch (e) {
      return {'success': false, 'error': 'Connection error: $e'};
    }
  }

  static Future<Map<String, dynamic>> updateDepartment(
    String deptId, {
    String? name,
    String? description,
    String? headId,
  }) async {
    try {
      final url = Uri.parse('$baseUrl/api/auth/departments/$deptId/');
      final body = <String, dynamic>{};
      if (name != null) body['name'] = name.trim();
      if (description != null) body['description'] = description.trim();
      if (headId != null) body['head_id'] = headId.isEmpty ? null : headId;

      final res = await _client.patch(
        url,
        headers: await _headers(),
        body: jsonEncode(body),
      );
      final data = _parseJson(res);
      if (res.statusCode == 200) {
        _cachedDepartments = null;
        _cachedUsers = null;
        return {'success': true, 'data': data};
      }
      return {'success': false, 'error': _extractError(data, 'Failed to update department.')};
    } catch (e) {
      return {'success': false, 'error': 'Connection error: $e'};
    }
  }

  static Future<bool> deleteDepartment(String deptId) async {
    try {
      final url = Uri.parse('$baseUrl/api/auth/departments/$deptId/');
      final res = await _client.delete(url, headers: await _headers());
      if (res.statusCode == 204 || res.statusCode == 200) {
        _cachedDepartments = null;
        _cachedUsers = null;
        _cachedDashboard = null;
        return true;
      }
    } catch (e) {
      debugPrint('deleteDepartment error: $e');
    }
    return false;
  }

  static Future<Map<String, dynamic>> addDepartmentMembers(String deptId, List<String> userIds) async {
    try {
      final url = Uri.parse('$baseUrl/api/auth/departments/$deptId/members/');
      final res = await _client.post(
        url,
        headers: await _headers(),
        body: jsonEncode({'user_ids': userIds}),
      );
      final data = _parseJson(res);
      if (res.statusCode == 200) {
        _cachedDepartments = null;
        _cachedUsers = null;
        return {'success': true, 'data': data};
      }
      return {'success': false, 'error': _extractError(data, 'Failed to add members.')};
    } catch (e) {
      return {'success': false, 'error': 'Connection error: $e'};
    }
  }

  static Future<Map<String, dynamic>> removeDepartmentMember(String deptId, String userId) async {
    try {
      final url = Uri.parse('$baseUrl/api/auth/departments/$deptId/members/$userId/');
      final res = await _client.delete(url, headers: await _headers());
      final data = _parseJson(res);
      if (res.statusCode == 200) {
        _cachedDepartments = null;
        _cachedUsers = null;
        return {'success': true, 'data': data};
      }
      return {'success': false, 'error': _extractError(data, 'Failed to remove member.')};
    } catch (e) {
      return {'success': false, 'error': 'Connection error: $e'};
    }
  }

  // --- Dashboard & Projects ---

  static Future<Map<String, dynamic>?> getDashboard({bool forceRefresh = false}) async {
    if (!forceRefresh && _cachedDashboard != null) {
      _fetchDashboardDirect();
      return _cachedDashboard;
    }
    return await _fetchDashboardDirect();
  }

  static Future<Map<String, dynamic>?> _fetchDashboardDirect() async {
    try {
      final url = Uri.parse('$baseUrl/api/projects/dashboard/');
      final res = await _client.get(url, headers: await _headers());
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        _cachedDashboard = data;
        return data;
      }
    } catch (e) {
      debugPrint('getDashboard error: $e');
    }
    return _cachedDashboard;
  }

  static Future<List<dynamic>> getProjects({bool forceRefresh = false}) async {
    if (!forceRefresh && _cachedProjects != null) {
      _fetchProjectsDirect();
      return _cachedProjects!;
    }
    return await _fetchProjectsDirect();
  }

  static Future<List<dynamic>> _fetchProjectsDirect() async {
    try {
      final url = Uri.parse('$baseUrl/api/projects/items/');
      final res = await _client.get(url, headers: await _headers());
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final list = (data is List ? data : (data['results'] ?? [])) as List<dynamic>;
        _cachedProjects = list;
        return list;
      }
    } catch (e) {
      debugPrint('getProjects error: $e');
    }
    return _cachedProjects ?? [];
  }

  static Future<Map<String, dynamic>?> createProject({
    required String name,
    required String key,
    String description = '',
    String? departmentId,
    String? leadId,
    List<String>? memberIds,
  }) async {
    final url = Uri.parse('$baseUrl/api/projects/items/');
    final body = <String, dynamic>{
      'name': name,
      'key': key.toUpperCase(),
      'description': description,
    };
    if (departmentId != null && departmentId.isNotEmpty) body['department'] = departmentId;
    if (leadId != null && leadId.isNotEmpty) body['lead'] = leadId;
    if (memberIds != null) body['members'] = memberIds;

    final res = await _client.post(
      url,
      headers: await _headers(),
      body: jsonEncode(body),
    );
    if (res.statusCode == 201) {
      final data = jsonDecode(res.body);
      _cachedDashboard = null;
      _cachedUsers = null;
      if (_cachedProjects != null) {
        _cachedProjects = [data, ..._cachedProjects!];
      }
      return data;
    }
    return null;
  }

  static Future<bool> updateProject(
    String projectId, {
    String? name,
    String? description,
    String? status,
    String? departmentId,
    String? leadId,
    List<String>? memberIds,
  }) async {
    try {
      final url = Uri.parse('$baseUrl/api/projects/items/$projectId/');
      final body = <String, dynamic>{};
      if (name != null) body['name'] = name;
      if (description != null) body['description'] = description;
      if (status != null) body['status'] = status;
      if (departmentId != null) body['department'] = departmentId.isEmpty ? null : departmentId;
      if (leadId != null) body['lead'] = leadId.isEmpty ? null : leadId;
      if (memberIds != null) body['members'] = memberIds;

      final res = await _client.patch(
        url,
        headers: await _headers(),
        body: jsonEncode(body),
      );
      if (res.statusCode == 200) {
        _cachedProjects = null;
        _cachedUsers = null;
        _cachedDashboard = null;
        return true;
      }
    } catch (e) {
      debugPrint('updateProject error: $e');
    }
    return false;
  }

  static Future<List<dynamic>> getTasks({String? projectId, String? status, bool forceRefresh = false}) async {
    final isUnfiltered = (projectId == null && status == null);
    if (isUnfiltered && !forceRefresh && _cachedTasks != null) {
      _fetchTasksDirect(projectId: projectId, status: status);
      return _cachedTasks!;
    }
    return await _fetchTasksDirect(projectId: projectId, status: status);
  }

  static Future<List<dynamic>> _fetchTasksDirect({String? projectId, String? status}) async {
    try {
      String path = '$baseUrl/api/projects/tasks/?';
      if (projectId != null) path += 'project=$projectId&';
      if (status != null) path += 'status=$status&';
      final res = await _client.get(Uri.parse(path), headers: await _headers());
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final list = (data is List ? data : (data['results'] ?? [])) as List<dynamic>;
        if (projectId == null && status == null) {
          _cachedTasks = list;
        }
        return list;
      }
    } catch (e) {
      debugPrint('getTasks error: $e');
    }
    return (projectId == null && status == null) ? (_cachedTasks ?? []) : [];
  }

  static Future<Map<String, dynamic>?> createTask({
    required String projectId,
    required String title,
    String description = '',
    String priority = 'medium',
    String taskType = 'task',
    String? assigneeId,
  }) async {
    final url = Uri.parse('$baseUrl/api/projects/tasks/');
    final body = <String, dynamic>{
      'project': projectId,
      'title': title,
      'description': description,
      'priority': priority,
      'task_type': taskType,
    };
    if (assigneeId != null && assigneeId.isNotEmpty) {
      body['assignee'] = assigneeId;
    }

    final res = await _client.post(
      url,
      headers: await _headers(),
      body: jsonEncode(body),
    );
    if (res.statusCode == 201) {
      final data = jsonDecode(res.body);
      _cachedDashboard = null;
      _cachedUsers = null;
      _cachedProjects = null;
      if (_cachedTasks != null) {
        _cachedTasks = [data, ..._cachedTasks!];
      }
      return data;
    }
    return null;
  }

  static Future<bool> updateTask(
    String taskId, {
    String? status,
    String? priority,
    String? assigneeId,
    String? title,
    String? description,
  }) async {
    try {
      final url = Uri.parse('$baseUrl/api/projects/tasks/$taskId/');
      final body = <String, dynamic>{};
      if (status != null) body['status'] = status;
      if (priority != null) body['priority'] = priority;
      if (assigneeId != null) body['assignee'] = assigneeId.isEmpty ? null : assigneeId;
      if (title != null) body['title'] = title;
      if (description != null) body['description'] = description;

      final res = await _client.patch(
        url,
        headers: await _headers(),
        body: jsonEncode(body),
      );
      if (res.statusCode == 200) {
        _cachedTasks = null;
        _cachedUsers = null;
        _cachedDashboard = null;
        return true;
      }
    } catch (e) {
      debugPrint('updateTask error: $e');
    }
    return false;
  }

  static Future<bool> updateTaskStatus(String taskId, String newStatus) async {
    // Optimistic cache update
    if (_cachedTasks != null) {
      final idx = _cachedTasks!.indexWhere((t) => t['id'] == taskId);
      if (idx != -1) {
        final updated = Map<String, dynamic>.from(_cachedTasks![idx]);
        updated['status'] = newStatus;
        _cachedTasks![idx] = updated;
      }
    }
    _cachedDashboard = null;

    try {
      final url = Uri.parse('$baseUrl/api/projects/tasks/$taskId/');
      final res = await _client.patch(
        url,
        headers: await _headers(),
        body: jsonEncode({'status': newStatus}),
      );
      return res.statusCode == 200;
    } catch (e) {
      return false;
    }
  }

  // --- Documents & RAG ---

  static Future<List<dynamic>> getDocuments({bool forceRefresh = false}) async {
    if (!forceRefresh && _cachedDocuments != null) {
      _fetchDocumentsDirect();
      return _cachedDocuments!;
    }
    return await _fetchDocumentsDirect();
  }

  static Future<List<dynamic>> _fetchDocumentsDirect() async {
    try {
      final url = Uri.parse('$baseUrl/api/documents/items/');
      final res = await _client.get(url, headers: await _headers());
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final list = (data is List ? data : (data['results'] ?? [])) as List<dynamic>;
        _cachedDocuments = list;
        return list;
      }
    } catch (e) {
      debugPrint('getDocuments error: $e');
    }
    return _cachedDocuments ?? [];
  }

  static Future<List<dynamic>> searchKnowledge(String query) async {
    try {
      final url = Uri.parse('$baseUrl/api/documents/items/search/?q=${Uri.encodeComponent(query)}');
      final res = await _client.get(url, headers: await _headers());
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        return data['results'] ?? [];
      }
    } catch (e) {
      debugPrint('searchKnowledge error: $e');
    }
    return [];
  }

  // --- Approvals ---

  static Future<List<dynamic>> getApprovals({String? status, bool forceRefresh = false}) async {
    final isUnfiltered = (status == null || status == 'all');
    if (isUnfiltered && !forceRefresh && _cachedApprovals != null) {
      _fetchApprovalsDirect(status: status);
      return _cachedApprovals!;
    }
    return await _fetchApprovalsDirect(status: status);
  }

  static Future<List<dynamic>> _fetchApprovalsDirect({String? status}) async {
    try {
      String path = '$baseUrl/api/approvals/requests/?';
      if (status != null && status != 'all') path += 'status=$status&';
      final res = await _client.get(Uri.parse(path), headers: await _headers());
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final list = (data is List ? data : (data['results'] ?? [])) as List<dynamic>;
        if (status == null || status == 'all') {
          _cachedApprovals = list;
        }
        return list;
      }
    } catch (e) {
      debugPrint('getApprovals error: $e');
    }
    return (status == null || status == 'all') ? (_cachedApprovals ?? []) : [];
  }

  static Future<bool> decideApproval(String id, bool approve, {String note = ''}) async {
    _cachedDashboard = null;
    try {
      final action = approve ? 'approve' : 'reject';
      final url = Uri.parse('$baseUrl/api/approvals/requests/$id/$action/');
      final res = await _client.post(
        url,
        headers: await _headers(),
        body: jsonEncode({'decision_note': note}),
      );
      if (res.statusCode == 200 && _cachedApprovals != null) {
        final idx = _cachedApprovals!.indexWhere((a) => a['id'] == id);
        if (idx != -1) {
          final updated = Map<String, dynamic>.from(_cachedApprovals![idx]);
          updated['status'] = approve ? 'approved' : 'rejected';
          _cachedApprovals![idx] = updated;
        }
      }
      return res.statusCode == 200;
    } catch (e) {
      return false;
    }
  }

  static Future<Map<String, dynamic>?> createApproval({
    required String title,
    required String description,
    required String category,
  }) async {
    final url = Uri.parse('$baseUrl/api/approvals/requests/');
    final res = await _client.post(
      url,
      headers: await _headers(),
      body: jsonEncode({
        'title': title,
        'description': description,
        'category': category,
      }),
    );
    if (res.statusCode == 201) {
      final data = jsonDecode(res.body);
      _cachedDashboard = null;
      if (_cachedApprovals != null) {
        _cachedApprovals = [data, ..._cachedApprovals!];
      }
      return data;
    }
    return null;
  }

  // --- Centria AI Assistant ---

  static Future<Map<String, dynamic>> askAI({
    required String prompt,
    String? conversationId,
    String contextType = 'general',
    String? contextId,
  }) async {
    try {
      final url = Uri.parse('$baseUrl/api/ai/ask/');
      final res = await _client.post(
        url,
        headers: await _headers(),
        body: jsonEncode({
          'prompt': prompt,
          'conversation_id': conversationId,
          'context_type': contextType,
          'context_id': contextId ?? '',
        }),
      );
      final data = jsonDecode(res.body);
      if (res.statusCode == 200) {
        return {'success': true, 'data': data};
      } else {
        return {'success': false, 'error': data['error'] ?? 'AI query failed.'};
      }
    } catch (e) {
      return {'success': false, 'error': e.toString()};
    }
  }

  // --- Platform Admin ---

  static Future<Map<String, dynamic>?> getPlatformAdminOverview() async {
    try {
      final url = Uri.parse('$baseUrl/api/auth/platform-admin/');
      final res = await _client.get(url, headers: await _headers());
      if (res.statusCode == 200) {
        return jsonDecode(res.body);
      }
    } catch (e) {
      debugPrint('Platform admin error: $e');
    }
    return null;
  }

  static String get wsBaseUrl {
    if (_envWsBaseUrl.isNotEmpty) return _envWsBaseUrl;
    final uri = Uri.parse(baseUrl);
    final scheme = uri.scheme == 'https' ? 'wss' : 'ws';
    final portStr = uri.hasPort ? ':${uri.port}' : '';
    return '$scheme://${uri.host}$portStr';
  }

  // --- Realtime Configuration ---

  static Future<Map<String, dynamic>?> getRealtimeConfig() async {
    try {
      final url = Uri.parse('$baseUrl/api/auth/realtime/config/');
      final res = await _client.get(url, headers: await _headers());
      if (res.statusCode == 200) {
        return jsonDecode(res.body);
      }
    } catch (e) {
      debugPrint('Realtime config fetch error: $e');
    }
    return null;
  }

  // --- Workspace Prefetching & Keep-Alive ---

  static bool _isPrefetching = false;
  static Future<void> prefetchWorkspace() async {
    if (_isPrefetching) return;
    _isPrefetching = true;
    try {
      final token = await getToken();
      if (token == null || token.isEmpty) {
        _isPrefetching = false;
        return;
      }
      await Future.wait([
        _fetchDashboardDirect(),
        _fetchProjectsDirect(),
        _fetchTasksDirect(),
        _fetchApprovalsDirect(),
        _fetchDocumentsDirect(),
        _fetchTeamUsersDirect(),
        _fetchDepartmentsDirect(),
        _fetchRolesDirect(),
      ]).timeout(const Duration(seconds: 8), onTimeout: () => []);
    } catch (_) {} finally {
      _isPrefetching = false;
    }
  }
}
