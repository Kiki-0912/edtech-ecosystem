import 'dart:convert';

import 'package:edtech_app/auth/auth_provider.dart';
import 'package:edtech_app/models/material.dart';
import 'package:edtech_app/models/section.dart';
import 'package:edtech_app/screens/departments/departments_screen.dart';
import 'package:edtech_app/screens/materials/materials_screen.dart';
import 'package:edtech_app/screens/sections/department_structure_screen.dart';
import 'package:edtech_app/screens/sections/sections_screen.dart';
import 'package:edtech_app/services/api_service.dart';
import 'package:edtech_app/services/offline_client.dart';
import 'package:edtech_app/theme_controller.dart';
import 'package:edtech_app/ui/ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Signs in offline as a seeded account (the stored session is the caller).
Map<String, Object> _session(String id, String role) => {
      'auth_token': OfflineClient.legacyToken,
      'auth_user': jsonEncode({
        'id': id,
        'displayName': id,
        'email': '$id@example.edu',
        'phone': '',
        'role': role,
        'courseIds': <String>[],
        'createdAt': '2026-07-01T00:00:00.000Z',
      }),
    };

void _as(String id, String role) =>
    SharedPreferences.setMockInitialValues(_session(id, role));

/// A raw offline request, for status codes ApiService does not expose.
Future<(int, Map<String, dynamic>)> _call(String method, String path,
    {Object? body}) async {
  final request = http.Request(method, Uri.parse('http://offline/api/v1$path'));
  if (body != null) request.body = jsonEncode(body);
  final response =
      await http.Response.fromStream(await OfflineClient().send(request));
  return (
    response.statusCode,
    jsonDecode(response.body) as Map<String, dynamic>
  );
}

String? _code(Map<String, dynamic> body) =>
    (body['error'] as Map<String, dynamic>?)?['code'] as String?;

Future<AuthProvider> _signedIn(String id, String role) async {
  _as(id, role);
  final auth = AuthProvider();
  await auth.init();
  return auth;
}

Future<void> _settle(WidgetTester tester, [int frames = 8]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}

Future<void> _pump(WidgetTester tester, AuthProvider auth, Widget screen,
    {Size size = const Size(1440, 1000)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider<AuthProvider>.value(value: auth),
      ChangeNotifierProvider<ThemeController>.value(
          value: ThemeController.instance),
    ],
    child: MaterialApp(theme: lightTheme, home: Scaffold(body: screen)),
  ));
  await _settle(tester);
}

Future<SectionStudent> _placement(String studentId) async {
  final structure =
      await ApiService.instance.getDepartmentStructure('dept-cit');
  return structure.students.firstWhere((s) => s.id == studentId);
}

void main() {
  final api = ApiService.instance;

  setUp(() {
    api
      ..offlineMode = true
      ..httpClientOverride = null
      ..token = null;
  });
  tearDown(() {
    api
      ..offlineMode = null
      ..httpClientOverride = null
      ..token = null;
  });

  group('models', () {
    test('departmentYears rounds up and is at least 1', () {
      expect(departmentYears(36), 3);
      expect(departmentYears(24), 2);
      expect(departmentYears(13), 2);
      expect(departmentYears(6), 1);
      expect(departmentYears(0), 1);
    });

    test('section names sort naturally', () {
      final names = ['B', 'A10', 'a2', 'A1']..sort(compareSectionNames);
      expect(names, ['A1', 'a2', 'A10', 'B']);
    });

    test('DepartmentStructure.fromJson', () {
      final s = DepartmentStructure.fromJson({
        'department': {
          'id': 'dept-x',
          'collegeId': 'col',
          'name': 'X Tech',
          'code': 'XT',
          'category': '2 Years',
          'durationMonths': 24,
          'createdAt': '2026-01-01T00:00:00.000Z',
        },
        'years': 2,
        'sections': [
          {
            'id': 's1',
            'departmentId': 'dept-x',
            'departmentName': 'X Tech',
            'departmentCode': 'XT',
            'year': 2,
            'name': 'A',
            'teacherIds': ['t1'],
            'studentCount': 1,
            'createdAt': '2026-01-01T00:00:00.000Z',
          },
        ],
        'students': [
          {
            'id': 'u1',
            'displayName': 'Ann',
            'email': 'a@x',
            'phone': '',
            'departmentId': 'dept-x',
            'year': 2,
            'sectionId': 's1',
          },
          {
            'id': 'u2',
            'displayName': 'Bob',
            'email': '',
            'phone': '+1',
            'departmentId': 'dept-x',
            'year': null,
            'sectionId': null,
          },
        ],
      });
      expect(s.years, 2);
      expect(s.sections.single.displayName, 'XT · Year 2 · Section A');
      expect(s.sections.single.teacherIds, ['t1']);
      expect(s.studentsIn('s1').single.displayName, 'Ann');
      expect(s.unassigned(null).single.id, 'u2');
      expect(s.unassigned(2), isEmpty);
    });

    test('TeachingMaterial and UploadTicket fromJson', () {
      final m = TeachingMaterial.fromJson({
        'id': 'm1',
        'title': 'Lecture',
        'description': '',
        'kind': 'video',
        'source': 'upload',
        'url': 'https://x.public.blob.vercel-storage.com/a.mp4',
        'fileName': 'a.mp4',
        'contentType': 'video/mp4',
        'sizeBytes': 2048,
        'courseId': null,
        'sectionId': 's1',
        'uploadedBy': 'u-teacher-1',
        'uploadedByName': 'Tayyab',
        'createdAt': '2026-09-01T09:00:00.000Z',
      });
      expect(m.isVideo && m.isUpload, isTrue);
      expect(m.sizeBytes, 2048);
      expect(m.sectionId, 's1');
      final t = UploadTicket.fromJson({
        'uploadUrl': 'https://vercel.com/api/blob/?pathname=materials/x',
        'method': 'PUT',
        'headers': {'authorization': 'Bearer t', 'x-api-version': '11'},
        'pathname': 'materials/x',
        'maxBytes': 209715200,
      });
      expect(t.headers['x-api-version'], '11');
      expect(t.maxBytes, 209715200);
      expect(const StudentPlacement(departmentId: 'd').toJson(),
          {'departmentId': 'd', 'year': null, 'sectionId': null});
    });
  });

  group('offline sections and materials', () {
    test('seed: CIT Year 1 sections A (teacher) and B, two students in A',
        () async {
      _as('u-admin-1', 'admin');
      final s = await api.getDepartmentStructure('dept-cit');
      expect(s.years, 3);
      expect(s.sections.map((x) => x.name), ['A', 'B']);
      final a = s.sections.first;
      expect(a.id, 'sec-cit-1-a');
      expect(a.teacherIds, ['u-teacher-1']);
      expect(a.studentCount, 2);
      expect(s.studentsIn(a.id).map((x) => x.id),
          containsAll(['u-student-1', 'u-student-3']));
      final materials = await api.getMaterials(courseId: 'c-cs301');
      expect(materials.single.id, 'mat-001');
      expect(materials.single.uploadedByName, 'Tayyab');
    });

    test('role scoping', () async {
      _as('u-student-1', 'student');
      expect((await _call('GET', '/departments/dept-cit/structure')).$1, 403);
      expect((await api.getSections()).map((s) => s.id), ['sec-cit-1-a']);
      expect((await api.getMaterials()).map((m) => m.id), contains('mat-001'));
      expect((await _call('GET', '/sections/sec-cit-1-a/students')).$1, 403);

      _as('u-student-4', 'student'); // only CS 210, no section
      expect(await api.getMaterials(), isEmpty);
      expect(await api.getSections(), isEmpty);

      _as('u-teacher-1', 'teacher');
      expect((await api.getSections()).map((s) => s.id), ['sec-cit-1-a']);
      expect((await api.getSectionStudents('sec-cit-1-a')).length, 2);
      expect((await _call('GET', '/sections/sec-cit-1-b/students')).$1, 403);
      expect((await _call('GET', '/sections/nope/students')).$1, 404);
    });

    test('section validation mirrors the API', () async {
      _as('u-admin-1', 'admin');
      Future<(int, String?)> create(Map<String, dynamic> body) async {
        final r =
            await _call('POST', '/departments/dept-cit/sections', body: body);
        return (r.$1, _code(r.$2));
      }

      expect(await create({'year': 4, 'name': 'C'}), (400, 'VALIDATION_ERROR'));
      expect(
          await create({'year': 1, 'name': '  '}), (400, 'VALIDATION_ERROR'));
      expect(await create({'year': '1', 'name': 'C'}), (400, 'INVALID_BODY'));
      expect(await create({'year': 1, 'name': 'a'}), (409, 'SECTION_EXISTS'));
      expect(
          await create({
            'year': 1,
            'name': 'C',
            'teacherIds': ['u-student-1']
          }),
          (400, 'INVALID_TEACHER'));
      expect(
          (await _call('POST', '/departments/nope/sections',
                  body: {'year': 1, 'name': 'A'}))
              .$1,
          404);
      final created = await api.createSection(
          departmentId: 'dept-cit', year: 2, name: 'C', teacherIds: []);
      expect(created.displayName, 'CIT · Year 2 · Section C');

      _as('u-teacher-1', 'teacher');
      expect(await create({'year': 1, 'name': 'Z'}), (403, 'FORBIDDEN'));
    });

    test('placement, section year change and delete', () async {
      _as('u-admin-1', 'admin');
      // Into section B: year is forced to the section's.
      var p = await api.setStudentPlacement(
          'u-student-1',
          const StudentPlacement(
              departmentId: 'dept-cit', year: 3, sectionId: 'sec-cit-1-b'));
      expect((p.year, p.sectionId), (1, 'sec-cit-1-b'));

      final wrong = await _call('PUT', '/students/u-student-1/placement',
          body: {'departmentId': 'dept-eee', 'sectionId': 'sec-cit-1-b'});
      expect((wrong.$1, _code(wrong.$2)), (400, 'INVALID_SECTION'));
      final badYear = await _call('PUT', '/students/u-student-1/placement',
          body: {'departmentId': 'dept-cit', 'year': 9});
      expect((badYear.$1, _code(badYear.$2)), (400, 'VALIDATION_ERROR'));
      expect(
          (await _call('PUT', '/students/u-admin-1/placement',
                  body: {'departmentId': 'dept-cit'}))
              .$1,
          404);
      expect(
          (await _call('PUT', '/students/u-student-1/placement',
                  body: {'departmentId': 'nope'}))
              .$1,
          404);

      // Moving a section to another year moves its students.
      final b = await api.updateSection('sec-cit-1-b', year: 2);
      expect(b.year, 2);
      expect((await _placement('u-student-1')).year, 2);

      // Deleting it keeps them in the department and year.
      await api.deleteSection('sec-cit-1-b');
      p = await _placement('u-student-1');
      expect((p.year, p.sectionId), (2, null));

      // Moving departments drops the old row.
      p = await api.setStudentPlacement(
          'u-student-1',
          const StudentPlacement(
              departmentId: 'dept-eee', fromDepartmentId: 'dept-cit', year: 1));
      expect(p.departmentId, 'dept-eee');
      final depts = await api.getStudentDepartments('u-student-1');
      expect(depts.map((d) => d['id']), ['dept-eee']);
      expect(depts.single['year'], 1);
      expect(depts.single['sectionId'], isNull);
    });

    test('materials: validation, uploads disabled offline, ownership',
        () async {
      _as('u-teacher-1', 'teacher');
      expect((await api.getUploadConfig()).enabled, isFalse);
      final upload = await _call('POST', '/materials/uploads', body: {
        'fileName': 'a.mp4',
        'contentType': 'video/mp4',
        'sizeBytes': 10,
        'courseId': 'c-cs301',
      });
      expect((upload.$1, _code(upload.$2)), (503, 'UPLOADS_DISABLED'));

      Future<(int, String?)> post(Map<String, dynamic> extra) async {
        final r = await _call('POST', '/materials', body: {
          'title': 'T',
          'kind': 'video',
          'source': 'link',
          'url': 'https://youtu.be/x',
          ...extra,
        });
        return (r.$1, _code(r.$2));
      }

      expect(await post({}), (400, 'VALIDATION_ERROR')); // no target
      expect(await post({'courseId': 'c-cs301', 'url': 'ftp://x'}),
          (400, 'INVALID_URL'));
      expect(await post({'courseId': 'c-cs301', 'source': 'upload'}),
          (400, 'INVALID_URL'));
      expect(await post({'courseId': 'c-cs210'}), (403, 'FORBIDDEN'));
      final created = await api.createMaterial(
          title: 'Section notes',
          kind: 'file',
          source: 'link',
          url: 'https://drive.google.com/file/d/1',
          sectionId: 'sec-cit-1-a');
      expect(created.uploadedByName, 'Tayyab');

      _as('u-student-3', 'student');
      expect((await api.getMaterials(sectionId: 'sec-cit-1-a')).single.id,
          created.id);
      expect((await _call('DELETE', '/materials/${created.id}')).$1, 403);

      _as('u-teacher-1', 'teacher');
      final edited = await api.updateMaterial(created.id, title: 'Notes');
      expect(edited.title, 'Notes');
      await api.deleteMaterial(created.id);
      expect(await api.getMaterials(sectionId: 'sec-cit-1-a'), isEmpty);
    });
  });

  group('online upload', () {
    test('ticket → streamed PUT with ticket headers → material', () async {
      final calls = <String>[];
      Map<String, String>? putHeaders;
      List<int>? putBody;
      api
        ..offlineMode = false
        ..httpClientOverride = MockClient.streaming((request, body) async {
          final bytes = await body.toBytes();
          calls.add('${request.method} ${request.url}');
          http.StreamedResponse json(int status, Object data) =>
              http.StreamedResponse(
                  Stream.value(utf8.encode(jsonEncode(data))), status,
                  headers: {'content-type': 'application/json'});
          if (request.url.host == 'vercel.com') {
            putHeaders = request.headers;
            putBody = bytes;
            return json(200, {
              'url': 'https://s.public.blob.vercel-storage.com/m/a.mp4',
              'pathname': 'm/a.mp4',
            });
          }
          if (request.url.path == '/api/v1/materials/uploads') {
            return json(200, {
              'data': {
                'uploadUrl': 'https://vercel.com/api/blob/?pathname=m/a.mp4',
                'method': 'PUT',
                'headers': {'authorization': 'Bearer c', 'x-api-version': '11'},
                'pathname': 'm/a.mp4',
                'maxBytes': 100,
              }
            });
          }
          final sent = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
          return json(201, {
            'data': {
              'id': 'm9',
              ...sent,
              'uploadedBy': 'u-teacher-1',
              'uploadedByName': 'Tayyab',
              'createdAt': '2026-11-29T00:00:00.000Z',
            }
          });
        });
      final ticket = await api.requestUpload(
          fileName: 'a.mp4',
          contentType: 'video/mp4',
          sizeBytes: 6,
          courseId: 'c-001');
      final progress = <double>[];
      final url = await api.putUpload(
          ticket,
          Stream.fromIterable([
            [1, 2, 3],
            [4, 5, 6]
          ]),
          length: 6,
          onProgress: progress.add);
      expect(url, 'https://s.public.blob.vercel-storage.com/m/a.mp4');
      expect(putBody, [1, 2, 3, 4, 5, 6]);
      expect(putHeaders?['x-api-version'], '11');
      expect(putHeaders?['authorization'], 'Bearer c');
      expect(progress.last, 1);
      final m = await api.createMaterial(
          title: 'a',
          kind: 'video',
          source: 'upload',
          url: url,
          courseId: 'c-001');
      expect(m.source, 'upload');
      expect(calls, [
        'POST http://127.0.0.1:4000/api/v1/materials/uploads',
        'PUT https://vercel.com/api/blob/?pathname=m/a.mp4',
        'POST http://127.0.0.1:4000/api/v1/materials',
      ]);
    });
  });

  group('screens', () {
    testWidgets('redesign: sections and videos rows fade in', (tester) async {
      final auth = await _signedIn('u-admin-1', 'admin');
      await _pump(tester, auth, const SectionsScreen());
      final tile = find.byType(SectionTile).first;
      expect(find.ancestor(of: tile, matching: find.byType(FadeSlideIn)),
          findsWidgets);

      await _pump(tester, auth, const MaterialsScreen());
      final row = find.text('Usability heuristics explained');
      expect(find.ancestor(of: row, matching: find.byType(FadeSlideIn)),
          findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('structure: mouse drag into a section updates placement',
        (tester) async {
      final auth = await _signedIn('u-admin-1', 'admin');
      final d = (await tester.runAsync(() =>
          api.createSection(departmentId: 'dept-cit', year: 1, name: 'D')))!;
      await _pump(tester, auth,
          const DepartmentStructureScreen(initialDepartmentId: 'dept-cit'));
      expect(find.byKey(const Key('structure-section-sec-cit-1-a')),
          findsOneWidget);

      final chip = find.descendant(
          of: find.byKey(const Key('structure-student-u-student-3')),
          matching: find.byType(StudentDragChip));
      final target = find.byKey(Key('structure-section-${d.id}'));
      await tester.ensureVisible(target);
      await tester.pump();
      final gesture = await tester.startGesture(tester.getCenter(chip),
          kind: PointerDeviceKind.mouse);
      await gesture.moveBy(const Offset(12, 12));
      await tester.pump();
      await gesture.moveTo(tester.getCenter(target));
      await tester.pump();
      await gesture.up();
      await _settle(tester);

      final placed = await tester.runAsync(() => _placement('u-student-3'));
      expect(placed!.sectionId, d.id);
      expect(tester.takeException(), isNull);
    });

    testWidgets('structure: long-press drag on touch moves to "no section"',
        (tester) async {
      final auth = await _signedIn('u-admin-1', 'admin');
      await _pump(tester, auth,
          const DepartmentStructureScreen(initialDepartmentId: 'dept-cit'));
      final chip = find.descendant(
          of: find.byKey(const Key('structure-student-u-student-3')),
          matching: find.byType(StudentDragChip));
      final target = find.byKey(const Key('drop-year:1'));
      final gesture = await tester.startGesture(tester.getCenter(chip));
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
      await gesture.moveBy(const Offset(12, 12));
      await tester.pump();
      await gesture.moveTo(tester.getCenter(target));
      await tester.pump();
      await gesture.up();
      await _settle(tester);
      final placed = await tester.runAsync(() => _placement('u-student-3'));
      expect((placed!.year, placed.sectionId), (1, null));
    });

    testWidgets('structure: "Move to…" menu fallback', (tester) async {
      final auth = await _signedIn('u-admin-1', 'admin');
      await _pump(tester, auth,
          const DepartmentStructureScreen(initialDepartmentId: 'dept-cit'));
      final menu = find.byKey(const Key('student-move-u-student-3'));
      await tester.ensureVisible(menu);
      await tester.tap(menu);
      await _settle(tester, 4);
      await tester.tap(find.byKey(const Key('move-target-year:3')));
      await _settle(tester);
      final placed = await tester.runAsync(() => _placement('u-student-3'));
      expect((placed!.year, placed.sectionId), (3, null));
      expect(find.textContaining('Moved Saifi to Year 3'), findsOneWidget);
    });

    testWidgets('structure is read-only for teachers', (tester) async {
      final auth = await _signedIn('u-teacher-1', 'teacher');
      await _pump(tester, auth,
          const DepartmentStructureScreen(initialDepartmentId: 'dept-cit'));
      expect(find.byKey(const Key('structure-add-section')), findsNothing);
      expect(find.byType(StudentDropZone), findsNothing);
      expect(find.byKey(const Key('student-move-u-student-3')), findsNothing);
      expect(find.text('Section A'), findsOneWidget);
    });

    testWidgets('departments: move a student with the menu', (tester) async {
      final auth = await _signedIn('u-admin-1', 'admin');
      await _pump(tester, auth, const DepartmentsScreen());
      final menu = find.byKey(const Key('student-move-u-student-2'));
      await tester.ensureVisible(menu.first);
      await tester.tap(menu.first);
      await _settle(tester, 4);
      await tester.tap(find.byKey(const Key('move-target-dept-mec')).last);
      await _settle(tester);
      final depts =
          await tester.runAsync(() => api.getStudentDepartments('u-student-2'));
      expect(depts!.map((d) => d['id']), ['dept-mec']);
    });

    testWidgets('videos: teacher adds a link; upload tab is disabled offline',
        (tester) async {
      final auth = await _signedIn('u-teacher-1', 'teacher');
      await _pump(tester, auth, const MaterialsScreen());
      expect(find.text('Usability heuristics explained'), findsOneWidget);
      await tester.tap(find.byKey(const Key('material-add')));
      await _settle(tester, 4);
      expect(find.byKey(const Key('material-upload-disabled')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('material-url')),
          'https://www.youtube.com/watch?v=abc');
      await tester.enterText(
          find.byKey(const Key('material-title')), 'Week 2 lecture');
      await tester.tap(find.byKey(const Key('material-save')));
      await _settle(tester);
      expect(find.text('Week 2 lecture'), findsOneWidget);
      final all = await tester.runAsync(() => api.getMaterials());
      final added = all!.firstWhere((m) => m.title == 'Week 2 lecture');
      expect((added.kind, added.source, added.courseId),
          ('video', 'link', 'c-cs301'));
    });
  });
}
