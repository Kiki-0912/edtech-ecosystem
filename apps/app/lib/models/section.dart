/// Sections of a department year, students' placements, and the department
/// structure (`/departments/:id/structure`, `/sections`). Immutable, with
/// `fromJson` / `toJson` matching `@edtech/shared`.
library;

import 'package:edtech_app/formats.dart';
import 'package:edtech_app/models/college.dart';

List<String> _strings(Object? value) =>
    (value as List<dynamic>? ?? const []).map((e) => e.toString()).toList();

int? _intOrNull(Object? value) => (value as num?)?.toInt();

/// Number of study years a department runs: `max(1, ceil(months / 12))`.
int departmentYears(int durationMonths) =>
    durationMonths <= 12 ? 1 : (durationMonths + 11) ~/ 12;

/// Natural, case-insensitive order for section names ("A2" before "A10").
int compareSectionNames(String a, String b) {
  final pattern = RegExp(r'(\d+)|(\D+)');
  final pa = pattern.allMatches(a.toLowerCase()).map((m) => m[0]!).toList();
  final pb = pattern.allMatches(b.toLowerCase()).map((m) => m[0]!).toList();
  for (var i = 0; i < pa.length && i < pb.length; i++) {
    final na = int.tryParse(pa[i]);
    final nb = int.tryParse(pb[i]);
    final c =
        (na != null && nb != null) ? na.compareTo(nb) : pa[i].compareTo(pb[i]);
    if (c != 0) return c;
  }
  return pa.length.compareTo(pb.length);
}

class Section {
  const Section({
    required this.id,
    required this.departmentId,
    required this.departmentName,
    required this.departmentCode,
    required this.year,
    required this.name,
    required this.teacherIds,
    required this.studentCount,
    this.createdAt,
  });

  final String id;
  final String departmentId;
  final String departmentName;
  final String departmentCode;
  final int year;
  final String name;
  final List<String> teacherIds;
  final int studentCount;
  final DateTime? createdAt;

  /// "CIT · Year 1 · Section A".
  String get displayName =>
      '${departmentCode.isEmpty ? departmentName : departmentCode} · '
      'Year $year · Section $name';

  factory Section.fromJson(Map<String, dynamic> json) => Section(
        id: json['id'] as String,
        departmentId: json['departmentId'] as String? ?? '',
        departmentName: json['departmentName'] as String? ?? '',
        departmentCode: json['departmentCode'] as String? ?? '',
        year: _intOrNull(json['year']) ?? 1,
        name: json['name'] as String? ?? '',
        teacherIds: _strings(json['teacherIds']),
        studentCount: _intOrNull(json['studentCount']) ?? 0,
        createdAt: parseServerTime(json['createdAt']),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'departmentId': departmentId,
        'departmentName': departmentName,
        'departmentCode': departmentCode,
        'year': year,
        'name': name,
        'teacherIds': teacherIds,
        'studentCount': studentCount,
        'createdAt': createdAt?.toUtc().toIso8601String(),
      };
}

/// A student's placement in one department (year and section are optional).
class SectionStudent {
  const SectionStudent({
    required this.id,
    required this.displayName,
    required this.email,
    required this.phone,
    required this.departmentId,
    this.year,
    this.sectionId,
  });

  final String id;
  final String displayName;
  final String email;
  final String phone;
  final String departmentId;
  final int? year;
  final String? sectionId;

  factory SectionStudent.fromJson(Map<String, dynamic> json) => SectionStudent(
        id: json['id'] as String,
        displayName: json['displayName'] as String? ?? '',
        email: json['email'] as String? ?? '',
        phone: json['phone'] as String? ?? '',
        departmentId: json['departmentId'] as String? ?? '',
        year: _intOrNull(json['year']),
        sectionId: json['sectionId'] as String?,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'displayName': displayName,
        'email': email,
        'phone': phone,
        'departmentId': departmentId,
        'year': year,
        'sectionId': sectionId,
      };
}

/// A department with its years, sections and placed students.
class DepartmentStructure {
  const DepartmentStructure({
    required this.department,
    required this.years,
    required this.sections,
    required this.students,
  });

  final Department department;
  final int years;
  final List<Section> sections;
  final List<SectionStudent> students;

  List<Section> sectionsInYear(int year) =>
      sections.where((s) => s.year == year).toList();

  /// Students of [sectionId] (A-Z, as the API sends them).
  List<SectionStudent> studentsIn(String sectionId) =>
      students.where((s) => s.sectionId == sectionId).toList();

  /// Students in [year] with no section; `null` = students with no year.
  List<SectionStudent> unassigned(int? year) =>
      students.where((s) => s.sectionId == null && s.year == year).toList();

  factory DepartmentStructure.fromJson(Map<String, dynamic> json) {
    final department =
        Department.fromJson(json['department'] as Map<String, dynamic>);
    return DepartmentStructure(
      department: department,
      years: _intOrNull(json['years']) ??
          departmentYears(department.durationMonths),
      sections: (json['sections'] as List<dynamic>? ?? const [])
          .map((e) => Section.fromJson(e as Map<String, dynamic>))
          .toList(),
      students: (json['students'] as List<dynamic>? ?? const [])
          .map((e) => SectionStudent.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

/// Body of `PUT /students/:id/placement`.
class StudentPlacement {
  const StudentPlacement({
    required this.departmentId,
    this.fromDepartmentId,
    this.year,
    this.sectionId,
  });

  final String departmentId;
  final String? fromDepartmentId;
  final int? year;
  final String? sectionId;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'departmentId': departmentId,
        if (fromDepartmentId != null) 'fromDepartmentId': fromDepartmentId,
        'year': year,
        'sectionId': sectionId,
      };
}
