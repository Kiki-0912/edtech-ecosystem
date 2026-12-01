import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Local, persistent data store used when [AppConfig.offlineMode] is true.
///
/// It mirrors the shape of the JSON returned by the Fastify API so the rest of
/// the app does not need to know whether it is talking to a server or to this
/// on-device demo store. Data is persisted with shared_preferences and survives
/// app restarts.
class OfflineStore {
  OfflineStore._();
  static final OfflineStore instance = OfflineStore._();

  static const _studentsKey = 'offline_students_v1';
  static const _departmentsKey = 'offline_departments_v1';
  static const _enrollmentsKey = 'offline_enrollments_v1';
  static const _attendanceKey = 'offline_attendance_v1';
  static const _notesKey = 'offline_notes_v1';
  static const _submissionsKey = 'offline_submissions_v1';
  static const _messagesKey = 'offline_messages_v1';
  static const _calendarKey = 'offline_calendar_v1';
  static const _integrityKey = 'offline_integrity_v1';
  static const _assignmentsKey = 'offline_assignments_v1';
  static const _sectionsKey = 'offline_sections_v1';
  static const _materialsKey = 'offline_materials_v1';

  SharedPreferences? _prefs;
  bool _loaded = false;

  List<Map<String, dynamic>> _students = [];
  List<Map<String, dynamic>> _departments = [];
  List<Map<String, dynamic>> _enrollments = [];
  List<Map<String, dynamic>> _attendance = [];
  List<Map<String, dynamic>> _notes = [];
  List<Map<String, dynamic>> _submissions = [];
  List<Map<String, dynamic>> _messages = [];
  List<Map<String, dynamic>> _calendar = [];
  List<Map<String, dynamic>> _integrity = [];
  List<Map<String, dynamic>> _assignments = [];
  List<Map<String, dynamic>> _sections = [];
  List<Map<String, dynamic>> _materials = [];

  Future<void>? _loadFuture;

  /// Single-flight loader.
  ///
  /// Screens fetch calendar/courses/attendance in parallel, so several
  /// requests hit this at once. Without memoising the in-flight future, a
  /// late caller re-reads the prefs while an earlier one is still mid-persist
  /// and sees half a store (e.g. students written, attendance not yet),
  /// skips the seed and latches `_loaded` with empty data.
  Future<void> _ensureLoaded() {
    if (_loaded) return Future<void>.value();
    return _loadFuture ??= _load();
  }

  Future<void> _load() async {
    _prefs = await SharedPreferences.getInstance();
    _students = _read(_studentsKey);
    _departments = _read(_departmentsKey);
    _enrollments = _read(_enrollmentsKey);
    _attendance = _read(_attendanceKey);
    _notes = _read(_notesKey);
    _submissions = _read(_submissionsKey);
    _messages = _read(_messagesKey);
    _calendar = _read(_calendarKey);
    _integrity = _read(_integrityKey);
    _assignments = _read(_assignmentsKey);
    _sections = _read(_sectionsKey);
    _materials = _read(_materialsKey);
    final seedSections = !(_prefs?.containsKey(_sectionsKey) ?? false);
    // Keyed on presence, not emptiness: a teacher may delete every
    // assignment, and that must survive a restart.
    if (!(_prefs?.containsKey(_assignmentsKey) ?? false)) {
      _seedAssignments();
      await _persist(_assignmentsKey, _assignments);
    }
    if (_students.isEmpty && _departments.isEmpty) {
      _seed();
      await _persistAll();
    } else if (_calendar.isEmpty) {
      _seedCalendar();
      await _persist(_calendarKey, _calendar);
    }
    // Keyed on presence too (an admin may delete every section). Runs after
    // the main seed so the placements land on its enrolments.
    if (seedSections) {
      _seedSections();
      await _persistAll();
    }
    _loaded = true;
  }

  List<Map<String, dynamic>> _read(String key) {
    final raw = _prefs?.getString(key);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _persist(String key, List<Map<String, dynamic>> rows) async {
    await _prefs?.setString(key, jsonEncode(rows));
  }

  Future<void> _persistAll() async {
    await _persist(_studentsKey, _students);
    await _persist(_departmentsKey, _departments);
    await _persist(_enrollmentsKey, _enrollments);
    await _persist(_attendanceKey, _attendance);
    await _persist(_notesKey, _notes);
    await _persist(_submissionsKey, _submissions);
    await _persist(_messagesKey, _messages);
    await _persist(_calendarKey, _calendar);
    await _persist(_integrityKey, _integrity);
    await _persist(_assignmentsKey, _assignments);
    await _persist(_sectionsKey, _sections);
    await _persist(_materialsKey, _materials);
  }

  String _id(String prefix) =>
      '$prefix-${DateTime.now().microsecondsSinceEpoch}';

  String _today() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  void _seed() {
    const createdAt = '2026-08-15T00:00:00.000Z';
    _students = [
      {
        'id': 'u-student-1',
        'displayName': 'Aeliya',
        'email': 'aeliya@example.edu',
        'phone': '+15550001002',
        'role': 'student',
        'courseIds': ['c-cs301', 'c-cs210', 'c-des150'],
        'rollNumber': 'CIT-2026-001',
        'isPhoneVerified': true,
        'createdAt': createdAt,
      },
      {
        'id': 'u-student-2',
        'displayName': 'Sameer',
        'email': 'sameer@example.edu',
        'phone': '+15550001003',
        'role': 'student',
        'courseIds': ['c-cs301'],
        'rollNumber': 'CIT-2026-002',
        'isPhoneVerified': true,
        'createdAt': createdAt,
      },
      {
        'id': 'u-student-3',
        'displayName': 'Saifi',
        'email': 'saifi@example.edu',
        'phone': '+15550001004',
        'role': 'student',
        'courseIds': ['c-cs301', 'c-des150'],
        'rollNumber': 'CIT-2026-003',
        'isPhoneVerified': true,
        'createdAt': createdAt,
      },
      {
        'id': 'u-student-4',
        'displayName': 'Shakeel',
        'email': 'shakeel@example.edu',
        'phone': '+15550001006',
        'role': 'student',
        'courseIds': ['c-cs210'],
        'rollNumber': 'CIT-2026-004',
        'isPhoneVerified': true,
        'createdAt': createdAt,
      },
      {
        'id': 'u-student-5',
        'displayName': 'Noah Ahmed',
        'email': 'noah.ahmed@example.edu',
        'phone': '+15550001007',
        'role': 'student',
        'courseIds': ['c-des150'],
        'rollNumber': 'CIT-2026-005',
        'isPhoneVerified': true,
        'createdAt': createdAt,
      },
    ];

    _departments = [
      {
        'id': 'dept-cit',
        'collegeId': 'col-cttc',
        'name': 'Computer Info Tech.',
        'code': 'CIT',
        'category': '3 Years',
        'durationMonths': 36,
        'createdAt': '2026-01-01T00:00:00.000Z',
      },
      {
        'id': 'dept-eee',
        'collegeId': 'col-cttc',
        'name': 'Electrical Technology',
        'code': 'EEE',
        'category': '3 Years',
        'durationMonths': 36,
        'createdAt': '2026-01-01T00:00:00.000Z',
      },
      {
        'id': 'dept-mec',
        'collegeId': 'col-cttc',
        'name': 'Mechanical',
        'code': 'MEC',
        'category': '3 Years',
        'durationMonths': 36,
        'createdAt': '2026-01-01T00:00:00.000Z',
      },
      {
        'id': 'dept-cnc',
        'collegeId': 'col-cttc',
        'name': 'CNC Programmer',
        'code': 'CNC',
        'category': '6 Months',
        'durationMonths': 6,
        'createdAt': '2026-01-01T00:00:00.000Z',
      },
      {
        'id': 'dept-mlt',
        'collegeId': 'col-cttc',
        'name': 'Medical Laboratory Technology',
        'code': 'MLT',
        'category': '2 Years Paramedical',
        'durationMonths': 24,
        'createdAt': '2026-01-01T00:00:00.000Z',
      },
      {
        'id': 'dept-ott',
        'collegeId': 'col-cttc',
        'name': 'Operation Theatre Technology',
        'code': 'OTT',
        'category': '2 Years Paramedical',
        'durationMonths': 24,
        'createdAt': '2026-01-01T00:00:00.000Z',
      },
    ];

    _enrollments = [
      {
        'id': _id('enr'),
        'studentId': 'u-student-1',
        'departmentId': 'dept-cit',
        'enrolledAt': createdAt,
        'enrolledBy': 'u-admin-1',
      },
      {
        'id': _id('enr'),
        'studentId': 'u-student-2',
        'departmentId': 'dept-cit',
        'enrolledAt': createdAt,
        'enrolledBy': 'u-admin-1',
      },
      {
        'id': _id('enr'),
        'studentId': 'u-student-4',
        'departmentId': 'dept-eee',
        'enrolledAt': createdAt,
        'enrolledBy': 'u-admin-1',
      },
    ];

    _attendance = [
      {
        'id': _id('att'),
        'courseId': 'c-cs301',
        'studentId': 'u-student-1',
        'date': _today(),
        'status': 'present',
        'markedBy': 'u-teacher-1',
        'notes': '',
        'createdAt': DateTime.now().toIso8601String(),
      },
      {
        'id': _id('att'),
        'courseId': 'c-cs301',
        'studentId': 'u-student-2',
        'date': _today(),
        'status': 'present',
        'markedBy': 'u-teacher-1',
        'notes': '',
        'createdAt': DateTime.now().toIso8601String(),
      },
      {
        'id': _id('att'),
        'courseId': 'c-cs301',
        'studentId': 'u-student-3',
        'date': _today(),
        'status': 'absent',
        'markedBy': 'u-teacher-1',
        'notes': 'Sick leave',
        'createdAt': DateTime.now().toIso8601String(),
      },
    ];

    _notes = [
      {
        'id': 'note-1',
        'courseId': 'c-cs301',
        'bookName': 'Interaction Design: Beyond Human-Computer Interaction',
        'courseCode': 'CIT-301',
        'title': 'Week 1 - Foundations of HCI',
        'content':
            'Covers usability goals, user experience goals, and the difference between interaction design and human-computer interaction.',
        'authorId': 'u-teacher-1',
        'createdAt': '2026-09-02T08:00:00.000Z',
        'updatedAt': '2026-09-02T08:00:00.000Z',
      },
      {
        'id': 'note-2',
        'courseId': 'c-cs210',
        'bookName': 'Data Structures and Algorithm Analysis',
        'courseCode': 'CIT-302',
        'title': 'Binary Search Trees',
        'content':
            'Insert, search, delete, and traversal algorithms for binary search trees with complexity analysis.',
        'authorId': 'u-teacher-2',
        'createdAt': '2026-09-05T08:00:00.000Z',
        'updatedAt': '2026-09-05T08:00:00.000Z',
      },
    ];

    _submissions = [
      for (final (student, effort) in [
        ('u-student-1', 79),
        ('u-student-2', 68)
      ])
        {
          'id': 'sub-a1-$student',
          'assignmentId': 'a1',
          'studentId': student,
          'status': 'submitted',
          'submittedAt': '2026-09-10T10:00:00.000Z',
          'attachments': <Map<String, dynamic>>[],
          'grade': null,
          'effortScore': effort,
        },
    ];
    _messages = [
      {
        'id': 'm-1',
        'channelId': 'ch-general',
        'authorId': 'u-teacher-1',
        'body': 'Welcome to the course!',
        'sentAt':
            DateTime.now().subtract(const Duration(hours: 2)).toIso8601String(),
      },
      {
        'id': 'm-2',
        'channelId': 'ch-general',
        'authorId': 'u-student-1',
        'body': 'Thanks, excited to start.',
        'sentAt':
            DateTime.now().subtract(const Duration(hours: 1)).toIso8601String(),
      },
    ];

    _seedCalendar();
  }

  /// The API seed's assignments, due relative to the first launch.
  void _seedAssignments() {
    String due(int days) =>
        DateTime.now().add(Duration(days: days)).toUtc().toIso8601String();
    _assignments = [
      {
        'id': 'a1',
        'courseId': 'c-cs301',
        'title': 'Heuristic Evaluation',
        'brief': 'Evaluate a web UI against Nielsen heuristics.',
        'dueAt': due(3),
        'status': 'open',
        'createdAt': '2026-09-01T00:00:00.000Z',
      },
      {
        'id': 'a2',
        'courseId': 'c-cs301',
        'title': 'Usability Study Report',
        'brief': 'Write up findings from a usability test.',
        'dueAt': due(10),
        'status': 'open',
        'createdAt': '2026-09-05T00:00:00.000Z',
      },
      {
        'id': 'a3',
        'courseId': 'c-cs210',
        'title': 'Binary Search Trees',
        'brief': 'Implement BST insert, delete, traverse.',
        'dueAt': due(5),
        'status': 'open',
        'createdAt': '2026-09-03T00:00:00.000Z',
      },
    ];
  }

  void _seedCalendar() {
    String day(int offset) =>
        DateTime.now().add(Duration(days: offset)).toIso8601String();

    _calendar = [
      {
        'id': 'ev-cit-orientation',
        'courseId': null,
        'departmentId': 'dept-cit',
        'title': 'CIT Orientation',
        'kind': 'institution',
        'startsAt': day(1),
        'endsAt': DateTime.now()
            .add(const Duration(days: 1, hours: 2))
            .toIso8601String(),
      },
      {
        'id': 'ev-eee-safety',
        'courseId': null,
        'departmentId': 'dept-eee',
        'title': 'EEE Safety Workshop',
        'kind': 'class',
        'startsAt': day(2),
        'endsAt': DateTime.now()
            .add(const Duration(days: 2, hours: 3))
            .toIso8601String(),
      },
      {
        'id': 'ev-arc-studio',
        'courseId': null,
        'departmentId': 'dept-arc',
        'title': 'Architecture Studio Review',
        'kind': 'class',
        'startsAt': day(4),
        'endsAt': null,
      },
      {
        'id': 'ev1',
        'courseId': 'c-cs301',
        'departmentId': 'dept-cit',
        'title': 'HCI Quiz 1',
        'kind': 'quiz',
        'startsAt': day(3),
        'endsAt': DateTime.now()
            .add(const Duration(days: 3, hours: 1))
            .toIso8601String(),
      },
      {
        'id': 'ev2',
        'courseId': 'c-cs301',
        'departmentId': 'dept-cit',
        'title': 'Heuristic Evaluation due',
        'kind': 'assignment',
        'startsAt': day(5),
        'endsAt': null,
      },
      {
        'id': 'ev3',
        'courseId': 'c-cs210',
        'departmentId': 'dept-cit',
        'title': 'BST Lab',
        'kind': 'class',
        'startsAt': day(6),
        'endsAt': null,
      },
      {
        'id': 'ev4',
        'courseId': 'c-des150',
        'departmentId': 'dept-arc',
        'title': 'Design Critique',
        'kind': 'institution',
        'startsAt': day(7),
        'endsAt': DateTime.now()
            .add(const Duration(days: 7, hours: 2))
            .toIso8601String(),
      },
      {
        'id': 'ev5',
        'courseId': null,
        'departmentId': null,
        'title': 'College Foundation Day',
        'kind': 'institution',
        'startsAt': day(14),
        'endsAt': DateTime.now()
            .add(const Duration(days: 14, hours: 2))
            .toIso8601String(),
      },
    ];
  }

  /* ============================================
     STUDENTS
     ============================================ */

  Future<List<Map<String, dynamic>>> getStudents() async {
    await _ensureLoaded();
    final rows = _students.map((s) => Map<String, dynamic>.from(s)).toList();
    rows.sort((a, b) => (a['displayName'] ?? '')
        .toString()
        .compareTo((b['displayName'] ?? '').toString()));
    return rows;
  }

  Future<Map<String, dynamic>> getStudent(String studentId) async {
    await _ensureLoaded();
    final student = _students.firstWhere(
      (s) => s['id'] == studentId,
      orElse: () => <String, dynamic>{},
    );
    if (student.isEmpty) {
      throw Exception('Student not found');
    }
    return Map<String, dynamic>.from(student);
  }

  Future<Map<String, dynamic>> createStudent({
    required String displayName,
    required String email,
    required String phone,
    String? courseId,
    String? departmentId,
    String enrolledBy = 'u-admin-1',
  }) async {
    await _ensureLoaded();
    final id = _id('u');
    final student = <String, dynamic>{
      'id': id,
      'displayName': displayName,
      'email': email,
      'phone': phone,
      'role': 'student',
      'courseIds': courseId == null ? <String>[] : [courseId],
      'rollNumber':
          'STU-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}',
      'isPhoneVerified': false,
      'createdAt': DateTime.now().toIso8601String(),
    };
    _students.add(student);
    if (departmentId != null && departmentId.isNotEmpty) {
      _enrollments.add({
        'id': _id('enr'),
        'studentId': id,
        'departmentId': departmentId,
        'enrolledAt': DateTime.now().toIso8601String(),
        'enrolledBy': enrolledBy,
        'year': null,
        'sectionId': null,
      });
    }
    await _persistAll();
    return Map<String, dynamic>.from(student);
  }

  Future<Map<String, dynamic>> updateStudent({
    required String studentId,
    String? displayName,
    String? email,
    String? phone,
    String? courseId,
  }) async {
    await _ensureLoaded();
    final student = _students.firstWhere(
      (s) => s['id'] == studentId,
      orElse: () => <String, dynamic>{},
    );
    if (student.isEmpty) throw Exception('Student not found');
    if (displayName != null) student['displayName'] = displayName;
    if (email != null) student['email'] = email;
    if (phone != null) student['phone'] = phone;
    if (courseId != null) student['courseIds'] = [courseId];
    await _persistAll();
    return Map<String, dynamic>.from(student);
  }

  Future<void> deleteStudent(String studentId) async {
    await _ensureLoaded();
    _students.removeWhere((s) => s['id'] == studentId);
    _enrollments.removeWhere((e) => e['studentId'] == studentId);
    _attendance.removeWhere((a) => a['studentId'] == studentId);
    await _persistAll();
  }

  /* ============================================
     DEPARTMENTS
     ============================================ */

  Future<List<Map<String, dynamic>>> getDepartments() async {
    await _ensureLoaded();
    final rows = _departments.map((d) => Map<String, dynamic>.from(d)).toList();
    rows.sort((a, b) =>
        (a['name'] ?? '').toString().compareTo((b['name'] ?? '').toString()));
    return rows;
  }

  Future<Map<String, dynamic>> createDepartment({
    required String name,
    required String code,
    required String category,
    required int durationMonths,
  }) async {
    await _ensureLoaded();
    final department = <String, dynamic>{
      'id': _id('dept'),
      'collegeId': 'col-cttc',
      'name': name,
      'code': code,
      'category': category,
      'durationMonths': durationMonths,
      'createdAt': DateTime.now().toIso8601String(),
    };
    _departments.add(department);
    await _persistAll();
    return Map<String, dynamic>.from(department);
  }

  Future<Map<String, dynamic>?> updateDepartment(
      String id, Map<String, dynamic> changes) async {
    await _ensureLoaded();
    final index = _departments.indexWhere((d) => d['id'] == id);
    if (index < 0) return null;
    const editable = {'name', 'code', 'category', 'durationMonths'};
    _departments[index] = {
      ..._departments[index],
      for (final e in changes.entries)
        if (editable.contains(e.key) && e.value != null) e.key: e.value,
    };
    await _persistAll();
    return Map<String, dynamic>.from(_departments[index]);
  }

  /// Removes the department and its enrolments. Returns false if missing.
  Future<bool> deleteDepartment(String id) async {
    await _ensureLoaded();
    final before = _departments.length;
    _departments.removeWhere((d) => d['id'] == id);
    if (_departments.length == before) return false;
    _enrollments.removeWhere((e) => e['departmentId'] == id);
    final sectionIds = {
      for (final s in _sections)
        if (s['departmentId'] == id) s['id'],
    };
    _sections.removeWhere((s) => sectionIds.contains(s['id']));
    _materials.removeWhere((m) => sectionIds.contains(m['sectionId']));
    await _persistAll();
    return true;
  }

  Future<List<Map<String, dynamic>>> getStudentsByDepartment(
      String departmentId) async {
    await _ensureLoaded();
    final ids = _enrollments
        .where((e) => e['departmentId'] == departmentId)
        .map((e) => e['studentId'])
        .toSet();
    return _students
        .where((s) => ids.contains(s['id']))
        .map((s) => Map<String, dynamic>.from(s))
        .toList();
  }

  Future<List<Map<String, dynamic>>> getStudentDepartments(
      String studentId) async {
    await _ensureLoaded();
    final rows = {
      for (final e in _enrollments)
        if (e['studentId'] == studentId) e['departmentId']: e,
    };
    // Departments, plus the student's year and section in each.
    return _departments
        .where((d) => rows.containsKey(d['id']))
        .map((d) => {
              ...d,
              'year': rows[d['id']]!['year'],
              'sectionId': rows[d['id']]!['sectionId'],
            })
        .toList();
  }

  /// Adds [studentId] to [departmentId], keeping any other departments, like
  /// the API. Enrolling twice returns the existing enrolment.
  Future<Map<String, dynamic>> enrollStudentInDepartment({
    required String studentId,
    required String departmentId,
    String enrolledBy = 'u-admin-1',
  }) async {
    await _ensureLoaded();
    final existing = _enrollments
        .where((e) =>
            e['studentId'] == studentId && e['departmentId'] == departmentId)
        .firstOrNull;
    if (existing != null) return Map<String, dynamic>.from(existing);
    final enrollment = <String, dynamic>{
      'id': _id('enr'),
      'studentId': studentId,
      'departmentId': departmentId,
      'enrolledAt': DateTime.now().toIso8601String(),
      'enrolledBy': enrolledBy,
      'year': null,
      'sectionId': null,
    };
    _enrollments.add(enrollment);
    await _persistAll();
    return Map<String, dynamic>.from(enrollment);
  }

  Future<void> unenrollStudentFromDepartment({
    required String studentId,
    required String departmentId,
  }) async {
    await _ensureLoaded();
    _enrollments.removeWhere(
      (e) => e['studentId'] == studentId && e['departmentId'] == departmentId,
    );
    await _persistAll();
  }

  Future<List<Map<String, dynamic>>> getStudentsByCourse(
      String courseId) async {
    await _ensureLoaded();
    return _students
        .where((s) {
          final ids = List<dynamic>.from(s['courseIds'] as List? ?? const []);
          return ids.contains(courseId);
        })
        .map((s) => Map<String, dynamic>.from(s))
        .toList();
  }

  /* ============================================
     ATTENDANCE
     ============================================ */

  Future<List<Map<String, dynamic>>> getAttendanceRecords({
    String? courseId,
    String? date,
  }) async {
    await _ensureLoaded();
    final rows = _attendance
        .where((r) {
          if (courseId != null && r['courseId'] != courseId) return false;
          if (date != null && r['date'] != date) return false;
          return true;
        })
        .map((r) => Map<String, dynamic>.from(r))
        .toList();
    rows.sort((a, b) =>
        (b['date'] ?? '').toString().compareTo((a['date'] ?? '').toString()));
    return rows;
  }

  Future<Map<String, dynamic>> markAttendance({
    required String courseId,
    required String studentId,
    required String date,
    required String status,
    String? notes,
    String markedBy = 'u-teacher-1',
  }) async {
    await _ensureLoaded();
    final existing = _attendance
        .where(
          (r) =>
              r['courseId'] == courseId &&
              r['studentId'] == studentId &&
              r['date'] == date,
        )
        .toList();
    if (existing.isNotEmpty) {
      final row = existing.first;
      row['status'] = status;
      row['notes'] = notes ?? '';
      row['markedBy'] = markedBy;
      await _persistAll();
      return Map<String, dynamic>.from(row);
    }
    final row = <String, dynamic>{
      'id': _id('att'),
      'courseId': courseId,
      'studentId': studentId,
      'date': date,
      'status': status,
      'markedBy': markedBy,
      'notes': notes ?? '',
      'createdAt': DateTime.now().toIso8601String(),
    };
    _attendance.add(row);
    await _persistAll();
    return Map<String, dynamic>.from(row);
  }

  Future<List<Map<String, dynamic>>> bulkMarkAttendance({
    required String courseId,
    required String date,
    required List<Map<String, dynamic>> records,
    String markedBy = 'u-teacher-1',
  }) async {
    final results = <Map<String, dynamic>>[];
    for (final record in records) {
      results.add(await markAttendance(
        courseId: courseId,
        studentId: record['studentId']?.toString() ?? '',
        date: date,
        status: record['status']?.toString() ?? 'absent',
        notes: record['notes']?.toString() ?? '',
        markedBy: markedBy,
      ));
    }
    return results;
  }

  Future<List<Map<String, dynamic>>> getCourseStudentsWithAttendance({
    required String courseId,
    String? date,
  }) async {
    await _ensureLoaded();
    final students = await getStudentsByCourse(courseId);
    final effectiveDate = date ?? _today();
    final records = _attendance.where(
      (r) => r['courseId'] == courseId && r['date'] == effectiveDate,
    );
    return students.map((student) {
      final record =
          records.where((r) => r['studentId'] == student['id']).toList();
      return <String, dynamic>{
        ...student,
        'status': record.isNotEmpty ? record.first['status'] : 'absent',
        'notes': record.isNotEmpty ? (record.first['notes'] ?? '') : '',
        'date': effectiveDate,
      };
    }).toList();
  }

  /* ============================================
     TEACHER NOTES
     ============================================ */

  Future<List<Map<String, dynamic>>> getTeacherNotes({
    String? courseId,
    String? courseCode,
  }) async {
    await _ensureLoaded();
    final rows = _notes
        .where((n) {
          if (courseId != null && n['courseId'] != courseId) return false;
          if (courseCode != null &&
              !(n['courseCode'] ?? '')
                  .toString()
                  .toLowerCase()
                  .contains(courseCode.toLowerCase())) {
            return false;
          }
          return true;
        })
        .map((n) => Map<String, dynamic>.from(n))
        .toList();
    rows.sort((a, b) => (b['createdAt'] ?? '')
        .toString()
        .compareTo((a['createdAt'] ?? '').toString()));
    return rows;
  }

  Future<Map<String, dynamic>> createTeacherNote({
    required String courseId,
    required String bookName,
    required String courseCode,
    required String title,
    required String content,
    String authorId = 'u-teacher-1',
  }) async {
    await _ensureLoaded();
    final now = DateTime.now().toIso8601String();
    final note = <String, dynamic>{
      'id': _id('note'),
      'courseId': courseId,
      'bookName': bookName,
      'courseCode': courseCode,
      'title': title,
      'content': content,
      'authorId': authorId,
      'createdAt': now,
      'updatedAt': now,
    };
    _notes.add(note);
    await _persistAll();
    return Map<String, dynamic>.from(note);
  }

  Future<Map<String, dynamic>> updateTeacherNote({
    required String id,
    String? bookName,
    String? courseCode,
    String? title,
    String? content,
  }) async {
    await _ensureLoaded();
    final note = _notes.firstWhere(
      (n) => n['id'] == id,
      orElse: () => <String, dynamic>{},
    );
    if (note.isEmpty) throw Exception('Note not found');
    if (bookName != null) note['bookName'] = bookName;
    if (courseCode != null) note['courseCode'] = courseCode;
    if (title != null) note['title'] = title;
    if (content != null) note['content'] = content;
    note['updatedAt'] = DateTime.now().toIso8601String();
    await _persistAll();
    return Map<String, dynamic>.from(note);
  }

  Future<void> deleteTeacherNote(String id) async {
    await _ensureLoaded();
    _notes.removeWhere((n) => n['id'] == id);
    await _persistAll();
  }

  /* ============================================
     CALENDAR
     ============================================ */

  /// Events visible for [courseIds], like the API's `getCalendarEvents`:
  /// course-less events plus those of the given courses. With
  /// [departmentId], events of that department or of none (any course).
  /// `null` [courseIds] means every course.
  Future<List<Map<String, dynamic>>> getCalendarEvents({
    Set<String>? courseIds,
    String? departmentId,
    String? courseId,
  }) async {
    await _ensureLoaded();
    final rows = _calendar
        .where((e) {
          if (departmentId != null) {
            if (e['departmentId'] != null &&
                e['departmentId'] != departmentId) {
              return false;
            }
          } else if (courseIds != null &&
              e['courseId'] != null &&
              !courseIds.contains(e['courseId'])) {
            return false;
          }
          if (courseId != null && e['courseId'] != courseId) return false;
          return true;
        })
        .map((e) => {...e, 'assignmentId': e['assignmentId']})
        .toList();
    rows.sort((a, b) => (a['startsAt'] ?? '')
        .toString()
        .compareTo((b['startsAt'] ?? '').toString()));
    return rows;
  }

  Future<Map<String, dynamic>> createCalendarEvent({
    required String title,
    required String kind,
    required DateTime startsAt,
    DateTime? endsAt,
    String? departmentId,
    String? courseId,
  }) async {
    await _ensureLoaded();
    final event = <String, dynamic>{
      'id': _id('ev'),
      'courseId': courseId,
      'departmentId': departmentId,
      'title': title,
      'kind': kind,
      'startsAt': startsAt.toIso8601String(),
      'endsAt': endsAt?.toIso8601String(),
      'assignmentId': null,
    };
    _calendar.add(event);
    await _persist(_calendarKey, _calendar);
    return Map<String, dynamic>.from(event);
  }

  Future<Map<String, dynamic>> updateCalendarEvent({
    required String id,
    String? title,
    String? kind,
    DateTime? startsAt,
    DateTime? endsAt,
    String? departmentId,
    bool clearDepartment = false,
    bool clearEndsAt = false,
    String? courseId,
    bool clearCourse = false,
  }) async {
    await _ensureLoaded();
    final event = _calendar.firstWhere(
      (e) => e['id'] == id,
      orElse: () => <String, dynamic>{},
    );
    if (event.isEmpty) throw Exception('Calendar event not found');
    if (title != null) event['title'] = title;
    if (kind != null) event['kind'] = kind;
    if (startsAt != null) event['startsAt'] = startsAt.toIso8601String();
    if (endsAt != null) {
      event['endsAt'] = endsAt.toIso8601String();
    } else if (clearEndsAt) {
      event['endsAt'] = null;
    }
    if (departmentId != null) {
      event['departmentId'] = departmentId;
    } else if (clearDepartment) {
      event['departmentId'] = null;
    }
    if (courseId != null) {
      event['courseId'] = courseId;
    } else if (clearCourse) {
      event['courseId'] = null;
    }
    await _persist(_calendarKey, _calendar);
    return Map<String, dynamic>.from(event);
  }

  Future<Map<String, dynamic>?> getCalendarEvent(String id) async {
    await _ensureLoaded();
    final event = _calendar.where((e) => e['id'] == id).firstOrNull;
    return event == null ? null : Map<String, dynamic>.from(event);
  }

  Future<void> deleteCalendarEvent(String id) async {
    await _ensureLoaded();
    _calendar.removeWhere((e) => e['id'] == id);
    await _persist(_calendarKey, _calendar);
  }

  /* ============================================
     ASSIGNMENTS
     ============================================ */

  /// Every assignment (optionally of one course), sorted by due date.
  Future<List<Map<String, dynamic>>> getAssignments({String? courseId}) async {
    await _ensureLoaded();
    final rows = _assignments
        .where((a) => courseId == null || a['courseId'] == courseId)
        .map((a) => Map<String, dynamic>.from(a))
        .toList()
      ..sort((a, b) => a['dueAt'].toString().compareTo(b['dueAt'].toString()));
    return rows;
  }

  Future<Map<String, dynamic>?> getAssignment(String id) async {
    await _ensureLoaded();
    final row = _assignments.where((a) => a['id'] == id).firstOrNull;
    return row == null ? null : Map<String, dynamic>.from(row);
  }

  Future<Map<String, dynamic>> createAssignment({
    required String courseId,
    required String title,
    required String brief,
    required DateTime dueAt,
    required String status,
  }) async {
    await _ensureLoaded();
    final assignment = <String, dynamic>{
      'id': _id('a'),
      'courseId': courseId,
      'title': title,
      'brief': brief,
      'dueAt': dueAt.toUtc().toIso8601String(),
      'status': status,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    };
    _assignments.add(assignment);
    _syncDeadline(assignment);
    await _persist(_assignmentsKey, _assignments);
    await _persist(_calendarKey, _calendar);
    return Map<String, dynamic>.from(assignment);
  }

  /// Changes only the given fields. Returns null when [id] is unknown.
  Future<Map<String, dynamic>?> updateAssignment(
    String id, {
    String? title,
    String? brief,
    DateTime? dueAt,
    String? status,
  }) async {
    await _ensureLoaded();
    final assignment = _assignments.where((a) => a['id'] == id).firstOrNull;
    if (assignment == null) return null;
    if (title != null) assignment['title'] = title;
    if (brief != null) assignment['brief'] = brief;
    if (dueAt != null) assignment['dueAt'] = dueAt.toUtc().toIso8601String();
    if (status != null) assignment['status'] = status;
    _syncDeadline(assignment);
    await _persist(_assignmentsKey, _assignments);
    await _persist(_calendarKey, _calendar);
    return Map<String, dynamic>.from(assignment);
  }

  /// Removes the assignment with its submissions, integrity reports and
  /// calendar deadline.
  Future<void> deleteAssignment(String id) async {
    await _ensureLoaded();
    _assignments.removeWhere((a) => a['id'] == id);
    _submissions.removeWhere((s) => s['assignmentId'] == id);
    _integrity.removeWhere((r) => r['assignmentId'] == id);
    _calendar.removeWhere((e) => e['assignmentId'] == id);
    await _persistAll();
  }

  /// Like the API: a non-draft assignment owns exactly one calendar event
  /// (`<title> due` at its due time); a draft owns none.
  void _syncDeadline(Map<String, dynamic> assignment) {
    final id = assignment['id'];
    if (assignment['status'] == 'draft') {
      _calendar.removeWhere((e) => e['assignmentId'] == id);
      return;
    }
    final event = _calendar.where((e) => e['assignmentId'] == id).firstOrNull;
    final fields = <String, dynamic>{
      'courseId': assignment['courseId'],
      'departmentId': null,
      'title': '${assignment['title']} due',
      'kind': 'assignment',
      'startsAt': assignment['dueAt'],
      'endsAt': null,
      'assignmentId': id,
    };
    if (event == null) {
      _calendar.add({'id': _id('ev'), ...fields});
    } else {
      event.addAll(fields);
    }
  }

  /* ============================================
     EXCEL IMPORT / EXPORT
     ============================================ */

  Future<Map<String, dynamic>> importStudents({
    required String courseId,
    required List<Map<String, dynamic>> rows,
    String enrolledBy = 'u-admin-1',
  }) async {
    await _ensureLoaded();
    final imported = <Map<String, dynamic>>[];
    final errors = <Map<String, dynamic>>[];
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      final name = row['name']?.toString().trim() ?? '';
      final roll = row['rollNumber']?.toString().trim() ?? '';
      final contact = row['contact']?.toString().trim() ?? '';
      if (name.isEmpty || roll.isEmpty || contact.isEmpty) {
        errors.add({
          'row': i + 2,
          'message': 'Missing name, roll number, or contact',
        });
        continue;
      }
      final id = _id('u');
      final student = <String, dynamic>{
        'id': id,
        'displayName': name,
        'email': (row['email']?.toString().isNotEmpty ?? false)
            ? row['email'].toString()
            : '${roll.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '')}@example.edu',
        'phone': contact,
        'role': 'student',
        'courseIds': courseId.isEmpty ? <String>[] : [courseId],
        'rollNumber': roll,
        'isPhoneVerified': false,
        'createdAt': DateTime.now().toIso8601String(),
      };
      _students.add(student);
      final departmentId = row['departmentId']?.toString();
      if (departmentId != null && departmentId.isNotEmpty) {
        _enrollments.add({
          'id': _id('enr'),
          'studentId': id,
          'departmentId': departmentId,
          'enrolledAt': DateTime.now().toIso8601String(),
          'enrolledBy': enrolledBy,
        });
      }
      imported.add({
        'id': id,
        'name': name,
        'rollNumber': roll,
        'contact': contact,
      });
    }
    await _persistAll();
    return {
      'imported': imported.length,
      'errors': errors,
      'students': imported
    };
  }

  /// [onlyIds] limits the export to those students (a teacher's rosters).
  Future<Map<String, dynamic>> exportStudents({
    String? courseId,
    Set<String>? onlyIds,
  }) async {
    await _ensureLoaded();
    final students = (courseId == null || courseId.isEmpty
            ? _students
            : _students.where((s) {
                final ids =
                    List<dynamic>.from(s['courseIds'] as List? ?? const []);
                return ids.contains(courseId);
              }))
        .where((s) => onlyIds == null || onlyIds.contains(s['id']));
    final rows = students
        .map((s) => {
              'name': s['displayName'],
              'rollNumber': s['rollNumber'] ?? s['id'],
              'contact': s['phone'],
              'email': s['email'],
              'courseIds': jsonEncode(s['courseIds'] ?? const []),
            })
        .toList();
    return {
      'headers': ['name', 'rollNumber', 'contact', 'email', 'courseIds'],
      'rows': rows,
    };
  }

  /// [courseIds] limits the export to those courses (a teacher's own).
  Future<Map<String, dynamic>> exportAttendance({
    String? courseId,
    String? date,
    Set<String>? courseIds,
  }) async {
    await _ensureLoaded();
    final records = [
      for (final r
          in await getAttendanceRecords(courseId: courseId, date: date))
        if (courseIds == null || courseIds.contains(r['courseId'])) r,
    ];
    final rows = records
        .map((r) => {
              'id': r['id'],
              'courseId': r['courseId'],
              'studentId': r['studentId'],
              'date': r['date'],
              'status': r['status'],
              'markedBy': r['markedBy'],
              'notes': r['notes'],
            })
        .toList();
    return {
      'headers': [
        'id',
        'courseId',
        'studentId',
        'date',
        'status',
        'markedBy',
        'notes'
      ],
      'rows': rows,
    };
  }

  /// [courseIds] limits the export to those courses (a teacher's own).
  Future<Map<String, dynamic>> exportNotes({
    String? courseId,
    String? courseCode,
    Set<String>? courseIds,
  }) async {
    await _ensureLoaded();
    final notes = [
      for (final n
          in await getTeacherNotes(courseId: courseId, courseCode: courseCode))
        if (courseIds == null || courseIds.contains(n['courseId'])) n,
    ];
    final rows = notes
        .map((n) => {
              'id': n['id'],
              'courseId': n['courseId'],
              'bookName': n['bookName'],
              'courseCode': n['courseCode'],
              'title': n['title'],
              'content': n['content'],
              'authorId': n['authorId'],
              'createdAt': n['createdAt'],
              'updatedAt': n['updatedAt'],
            })
        .toList();
    return {
      'headers': [
        'id',
        'courseId',
        'bookName',
        'courseCode',
        'title',
        'content',
        'authorId',
        'createdAt',
        'updatedAt'
      ],
      'rows': rows,
    };
  }

  /* ============================================
     INTEGRITY
     ============================================ */

  /// The telemetry report for one assignment + student, or `null` when the
  /// Integrity Lens extension has not produced one yet. Nothing is seeded:
  /// a report only exists once it has actually been captured.
  Future<Map<String, dynamic>?> getIntegrityReport(
    String assignmentId,
    String studentId,
  ) async {
    await _ensureLoaded();
    for (final row in _integrity) {
      if (row['assignmentId'] == assignmentId &&
          row['studentId'] == studentId) {
        return Map<String, dynamic>.from(row);
      }
    }
    return null;
  }

  /// Persists a captured report, replacing any earlier one for the same
  /// assignment and student.
  Future<void> setIntegrityReport(Map<String, dynamic> report) async {
    await _ensureLoaded();
    _integrity.removeWhere(
      (row) =>
          row['assignmentId'] == report['assignmentId'] &&
          row['studentId'] == report['studentId'],
    );
    _integrity.add(Map<String, dynamic>.from(report));
    await _persist(_integrityKey, _integrity);
  }

  /* ============================================
     SUBMISSIONS
     ============================================ */

  /// Creates or replaces the student's submission for an assignment, like the
  /// API's upsert. [status] is 'submitted' or 'late'.
  Future<Map<String, dynamic>> createSubmission({
    required String assignmentId,
    required String studentId,
    required List<Map<String, dynamic>> attachments,
    String status = 'submitted',
  }) async {
    await _ensureLoaded();
    final now = DateTime.now().toIso8601String();
    final index = _submissions.indexWhere((s) =>
        s['assignmentId'] == assignmentId && s['studentId'] == studentId);
    final submission = <String, dynamic>{
      'id': index >= 0 ? _submissions[index]['id'] : _id('sub'),
      'assignmentId': assignmentId,
      'studentId': studentId,
      'status': status,
      'submittedAt': now,
      'attachments': attachments,
      'grade': index >= 0 ? _submissions[index]['grade'] : null,
      'effortScore': index >= 0 ? _submissions[index]['effortScore'] : null,
    };
    if (index >= 0) {
      _submissions[index] = submission;
    } else {
      _submissions.add(submission);
    }
    await _persistAll();
    return Map<String, dynamic>.from(submission);
  }

  Future<List<Map<String, dynamic>>> getSubmissions() async {
    await _ensureLoaded();
    return _submissions.map((s) => Map<String, dynamic>.from(s)).toList();
  }

  /* ============================================
     CHAT
     ============================================ */

  Future<List<Map<String, dynamic>>> getMessages(String channelId) async {
    await _ensureLoaded();
    var rows = _messages
        .where((m) => m['channelId'] == channelId)
        .map((m) => Map<String, dynamic>.from(m))
        .toList();
    if (rows.isEmpty) {
      rows = [
        {
          'id': _id('m'),
          'channelId': channelId,
          'authorId': 'u-teacher-1',
          'body': 'Welcome to the course!',
          'sentAt': DateTime.now()
              .subtract(const Duration(hours: 2))
              .toIso8601String(),
        },
      ];
    }
    rows.sort((a, b) => (a['sentAt'] ?? '')
        .toString()
        .compareTo((b['sentAt'] ?? '').toString()));
    return rows;
  }

  Future<Map<String, dynamic>> postMessage({
    required String channelId,
    required String authorId,
    required String body,
  }) async {
    await _ensureLoaded();
    final message = <String, dynamic>{
      'id': _id('m'),
      'channelId': channelId,
      'authorId': authorId,
      'body': body,
      'sentAt': DateTime.now().toIso8601String(),
    };
    _messages.add(message);
    await _persistAll();
    return Map<String, dynamic>.from(message);
  }

  /* ============================================
     SECTIONS AND PLACEMENTS
     A placement is the student's enrolment row in a department, with an
     optional `year` and `sectionId`, exactly like `student_departments`.
     ============================================ */

  /// Mirrors the API seed: CIT Year 1 sections A (taught by the seeded
  /// teacher) and B, two seeded students placed in A, and one link video.
  void _seedSections() {
    const createdAt = '2026-08-15T00:00:00.000Z';
    _sections = [
      {
        'id': 'sec-cit-1-a',
        'departmentId': 'dept-cit',
        'year': 1,
        'name': 'A',
        'teacherIds': ['u-teacher-1'],
        'createdAt': createdAt,
      },
      {
        'id': 'sec-cit-1-b',
        'departmentId': 'dept-cit',
        'year': 1,
        'name': 'B',
        'teacherIds': <String>[],
        'createdAt': createdAt,
      },
    ];
    if (!_departments.any((d) => d['id'] == 'dept-cit')) _sections = [];
    for (final studentId in ['u-student-1', 'u-student-3']) {
      if (_sections.isEmpty || !_students.any((s) => s['id'] == studentId)) {
        continue;
      }
      var row = _placementRow(studentId, 'dept-cit');
      if (row == null) {
        row = <String, dynamic>{
          'id': _id('enr'),
          'studentId': studentId,
          'departmentId': 'dept-cit',
          'enrolledAt': createdAt,
          'enrolledBy': 'u-admin-1',
        };
        _enrollments.add(row);
      }
      row['year'] = 1;
      row['sectionId'] = 'sec-cit-1-a';
    }
    _materials = [
      {
        'id': 'mat-001',
        'title': 'Usability heuristics explained',
        'description': "Nielsen's ten usability heuristics, with examples.",
        'kind': 'video',
        'source': 'link',
        'url': 'https://www.youtube.com/results'
            '?search_query=nielsen+10+usability+heuristics',
        'fileName': null,
        'contentType': null,
        'sizeBytes': null,
        'courseId': 'c-cs301',
        'sectionId': null,
        'uploadedBy': 'u-teacher-1',
        'createdAt': '2026-09-01T09:00:00.000Z',
      },
    ];
  }

  Map<String, dynamic>? _placementRow(String studentId, String departmentId) =>
      _enrollments
          .where((e) =>
              e['studentId'] == studentId && e['departmentId'] == departmentId)
          .firstOrNull;

  Map<String, dynamic> _sectionJson(Map<String, dynamic> section) {
    final dept = _departments
        .where((d) => d['id'] == section['departmentId'])
        .firstOrNull;
    return {
      ...section,
      'teacherIds':
          List<String>.from(section['teacherIds'] as List? ?? const []),
      'departmentName': dept?['name'] ?? '',
      'departmentCode': dept?['code'] ?? '',
      'studentCount':
          _enrollments.where((e) => e['sectionId'] == section['id']).length,
    };
  }

  static int _naturalCompare(String a, String b) {
    final pattern = RegExp(r'(\d+)|(\D+)');
    final pa = pattern.allMatches(a.toLowerCase()).map((m) => m[0]!).toList();
    final pb = pattern.allMatches(b.toLowerCase()).map((m) => m[0]!).toList();
    for (var i = 0; i < pa.length && i < pb.length; i++) {
      final na = int.tryParse(pa[i]);
      final nb = int.tryParse(pb[i]);
      final c = (na != null && nb != null)
          ? na.compareTo(nb)
          : pa[i].compareTo(pb[i]);
      if (c != 0) return c;
    }
    return pa.length.compareTo(pb.length);
  }

  static int _bySection(Map<String, dynamic> a, Map<String, dynamic> b) {
    final byYear = (a['year'] as num).compareTo(b['year'] as num);
    return byYear != 0
        ? byYear
        : _naturalCompare(a['name'].toString(), b['name'].toString());
  }

  /// Sections of one department by year then name; all sections by
  /// department code, year, name (like the API).
  Future<List<Map<String, dynamic>>> getSections({String? departmentId}) async {
    await _ensureLoaded();
    return _sections
        .where((s) => departmentId == null || s['departmentId'] == departmentId)
        .map(_sectionJson)
        .toList()
      ..sort((a, b) {
        final byCode = departmentId == null
            ? a['departmentCode']
                .toString()
                .toLowerCase()
                .compareTo(b['departmentCode'].toString().toLowerCase())
            : 0;
        return byCode != 0 ? byCode : _bySection(a, b);
      });
  }

  Future<Map<String, dynamic>?> getSection(String id) async {
    await _ensureLoaded();
    final row = _sections.where((s) => s['id'] == id).firstOrNull;
    return row == null ? null : _sectionJson(row);
  }

  Future<Map<String, dynamic>> createSection({
    required String departmentId,
    required int year,
    required String name,
    List<String> teacherIds = const [],
  }) async {
    await _ensureLoaded();
    final section = <String, dynamic>{
      'id': _id('sec'),
      'departmentId': departmentId,
      'year': year,
      'name': name,
      'teacherIds': [...teacherIds],
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    };
    _sections.add(section);
    await _persist(_sectionsKey, _sections);
    return _sectionJson(section);
  }

  /// Changes only the given fields; a new year moves the section's students
  /// too. Returns null when [id] is unknown.
  Future<Map<String, dynamic>?> updateSection(
    String id, {
    String? name,
    int? year,
    List<String>? teacherIds,
  }) async {
    await _ensureLoaded();
    final section = _sections.where((s) => s['id'] == id).firstOrNull;
    if (section == null) return null;
    if (name != null) section['name'] = name;
    if (teacherIds != null) section['teacherIds'] = [...teacherIds];
    if (year != null && year != section['year']) {
      section['year'] = year;
      for (final e in _enrollments.where((e) => e['sectionId'] == id)) {
        e['year'] = year;
      }
    }
    await _persistAll();
    return _sectionJson(section);
  }

  /// Removes the section and its materials; its students stay in their
  /// department and year with no section. Returns false when unknown.
  Future<bool> deleteSection(String id) async {
    await _ensureLoaded();
    final before = _sections.length;
    _sections.removeWhere((s) => s['id'] == id);
    if (_sections.length == before) return false;
    for (final e in _enrollments.where((e) => e['sectionId'] == id)) {
      e['sectionId'] = null;
    }
    _materials.removeWhere((m) => m['sectionId'] == id);
    await _persistAll();
    return true;
  }

  Map<String, dynamic> _sectionStudentJson(
          Map<String, dynamic> student, Map<String, dynamic> placement) =>
      {
        'id': student['id'],
        'displayName': student['displayName'] ?? '',
        'email': student['email'] ?? '',
        'phone': student['phone'] ?? '',
        'departmentId': placement['departmentId'],
        'year': placement['year'],
        'sectionId': placement['sectionId'],
      };

  /// Every student placed in [departmentId] (A-Z), as `SectionStudent`s.
  Future<List<Map<String, dynamic>>> getPlacements(String departmentId) async {
    await _ensureLoaded();
    final rows = <Map<String, dynamic>>[];
    for (final e
        in _enrollments.where((e) => e['departmentId'] == departmentId)) {
      final student =
          _students.where((s) => s['id'] == e['studentId']).firstOrNull;
      if (student != null) rows.add(_sectionStudentJson(student, e));
    }
    rows.sort((a, b) => _byName(a, b));
    return rows;
  }

  /// The students placed in section [sectionId] (A-Z).
  Future<List<Map<String, dynamic>>> getSectionStudents(
      String sectionId) async {
    await _ensureLoaded();
    final rows = <Map<String, dynamic>>[];
    for (final e in _enrollments.where((e) => e['sectionId'] == sectionId)) {
      final student =
          _students.where((s) => s['id'] == e['studentId']).firstOrNull;
      if (student != null) rows.add(_sectionStudentJson(student, e));
    }
    rows.sort((a, b) => _byName(a, b));
    return rows;
  }

  static int _byName(Map<String, dynamic> a, Map<String, dynamic> b) {
    final x = a['displayName'].toString();
    final y = b['displayName'].toString();
    final c = x.toLowerCase().compareTo(y.toLowerCase());
    return c != 0 ? c : x.compareTo(y);
  }

  /// Section ids [studentId] is placed in.
  Future<Set<String>> sectionIdsOf(String studentId) async {
    await _ensureLoaded();
    return {
      for (final e in _enrollments)
        if (e['studentId'] == studentId && e['sectionId'] != null)
          e['sectionId'].toString(),
    };
  }

  /// Upserts the (student, department) placement; when [fromDepartmentId]
  /// differs, the student leaves that department first. Validation is the
  /// caller's job (OfflineClient mirrors the API's checks).
  Future<Map<String, dynamic>> setPlacement({
    required String studentId,
    required String departmentId,
    String? fromDepartmentId,
    int? year,
    String? sectionId,
    String enrolledBy = 'u-admin-1',
  }) async {
    await _ensureLoaded();
    if (fromDepartmentId != null && fromDepartmentId != departmentId) {
      _enrollments.removeWhere((e) =>
          e['studentId'] == studentId && e['departmentId'] == fromDepartmentId);
    }
    var row = _placementRow(studentId, departmentId);
    if (row == null) {
      row = <String, dynamic>{
        'id': _id('enr'),
        'studentId': studentId,
        'departmentId': departmentId,
        'enrolledAt': DateTime.now().toIso8601String(),
        'enrolledBy': enrolledBy,
      };
      _enrollments.add(row);
    }
    row['year'] = year;
    row['sectionId'] = sectionId;
    await _persistAll();
    final student = _students.firstWhere((s) => s['id'] == studentId);
    return _sectionStudentJson(student, row);
  }

  /* ============================================
     TEACHING MATERIALS
     ============================================ */

  /// Every material, newest first.
  Future<List<Map<String, dynamic>>> getMaterials() async {
    await _ensureLoaded();
    return _materials.map((m) => Map<String, dynamic>.from(m)).toList()
      ..sort((a, b) =>
          b['createdAt'].toString().compareTo(a['createdAt'].toString()));
  }

  Future<Map<String, dynamic>?> getMaterial(String id) async {
    await _ensureLoaded();
    final row = _materials.where((m) => m['id'] == id).firstOrNull;
    return row == null ? null : Map<String, dynamic>.from(row);
  }

  Future<Map<String, dynamic>> createMaterial(
      Map<String, dynamic> fields) async {
    await _ensureLoaded();
    final material = <String, dynamic>{
      'id': _id('mat'),
      'description': '',
      'fileName': null,
      'contentType': null,
      'sizeBytes': null,
      'courseId': null,
      'sectionId': null,
      ...fields,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    };
    _materials.add(material);
    await _persist(_materialsKey, _materials);
    return Map<String, dynamic>.from(material);
  }

  Future<Map<String, dynamic>?> updateMaterial(String id,
      {String? title, String? description}) async {
    await _ensureLoaded();
    final material = _materials.where((m) => m['id'] == id).firstOrNull;
    if (material == null) return null;
    if (title != null) material['title'] = title;
    if (description != null) material['description'] = description;
    await _persist(_materialsKey, _materials);
    return Map<String, dynamic>.from(material);
  }

  Future<void> deleteMaterial(String id) async {
    await _ensureLoaded();
    _materials.removeWhere((m) => m['id'] == id);
    await _persist(_materialsKey, _materials);
  }
}
