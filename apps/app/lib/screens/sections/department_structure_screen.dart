import 'package:edtech_app/auth/auth_provider.dart';
import 'package:edtech_app/models/admin.dart';
import 'package:edtech_app/models/section.dart';
import 'package:edtech_app/services/api_service.dart';
import 'package:edtech_app/ui/ui.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Drop-target ids. The "Move to…" menu reports the same ids.
const _noYear = 'none';
String _yearTarget(int year) => 'year:$year';
String _sectionTarget(String id) => 'section:$id';
String _departmentTarget(String id) => 'dept:$id';

/// One department's years and sections. Admins create, rename and delete
/// sections, assign teachers, and drag students between sections, years,
/// "no section", and other departments (long-press on touch, or the
/// "Move to…" menu). Teachers get a read-only view.
class DepartmentStructureScreen extends StatefulWidget {
  const DepartmentStructureScreen({super.key, this.initialDepartmentId});

  final String? initialDepartmentId;

  @override
  State<DepartmentStructureScreen> createState() =>
      _DepartmentStructureScreenState();
}

class _DepartmentStructureScreenState extends State<DepartmentStructureScreen> {
  List<Map<String, dynamic>> _departments = const [];
  String? _departmentId;
  DepartmentStructure? _structure;
  List<AdminUser> _teachers = const [];
  int _year = 1;
  bool _loading = true;
  bool _moving = false;
  Object? _error;

  bool get _admin => context.read<AuthProvider>().user?.isAdmin ?? false;

  @override
  void initState() {
    super.initState();
    _departmentId = widget.initialDepartmentId;
    _load();
  }

  Future<void> _load() async {
    final api = ApiService.instance;
    setState(() {
      _loading = _structure == null;
      _error = null;
    });
    try {
      if (_departments.isEmpty) {
        final results = await Future.wait<Object>([
          api.getDepartments(),
          api.getSections().catchError((_) => <Section>[]),
          if (_admin)
            api
                .adminListUsers(role: 'teacher', status: 'active')
                .catchError((_) => <AdminUser>[]),
        ]);
        _departments = results[0] as List<Map<String, dynamic>>;
        if (results.length > 2) _teachers = results[2] as List<AdminUser>;
        final ids = _departments.map((d) => d['id'].toString()).toSet();
        if (_departmentId == null || !ids.contains(_departmentId)) {
          // Start where the sections are, else the first department.
          final sections = results[1] as List<Section>;
          _departmentId = sections
                  .map((s) => s.departmentId)
                  .where(ids.contains)
                  .firstOrNull ??
              ids.firstOrNull;
        }
      }
      final id = _departmentId;
      final structure =
          id == null ? null : await api.getDepartmentStructure(id);
      if (!mounted) return;
      setState(() {
        _structure = structure;
        if (structure != null && _year > structure.years) _year = 1;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  void _pickDepartment(String? id) {
    if (id == null || id == _departmentId) return;
    setState(() {
      _departmentId = id;
      _structure = null;
      _year = 1;
    });
    _load();
  }

  String _teacherName(String id) {
    final user = context.read<AuthProvider>().user;
    if (user?.id == id) return 'You';
    return _teachers.where((t) => t.id == id).firstOrNull?.displayName ??
        'Teacher';
  }

  String _deptLabel(Map<String, dynamic> d) =>
      '${d['code'] ?? ''} · ${d['name'] ?? ''}';

  /// Every place a student in this department can go, in board order.
  List<StudentMoveTarget> _targets(DepartmentStructure s) => [
        const StudentMoveTarget(id: _noYear, label: 'No year yet'),
        for (var y = 1; y <= s.years; y++) ...[
          StudentMoveTarget(id: _yearTarget(y), label: 'Year $y · no section'),
          for (final sec in s.sectionsInYear(y))
            StudentMoveTarget(
                id: _sectionTarget(sec.id),
                label: 'Year $y · Section ${sec.name}'),
        ],
        for (final d in _departments)
          if (d['id'] != s.department.id)
            StudentMoveTarget(
                id: _departmentTarget(d['id'].toString()),
                label: 'Department ${_deptLabel(d)}'),
      ];

  String _currentTarget(SectionStudent st) => st.sectionId != null
      ? _sectionTarget(st.sectionId!)
      : st.year != null
          ? _yearTarget(st.year!)
          : _noYear;

  Future<void> _move(StudentDragData data, String target) async {
    final structure = _structure;
    if (structure == null || _moving) return;
    final student =
        structure.students.where((s) => s.id == data.studentId).firstOrNull;
    if (student == null || _currentTarget(student) == target) return;
    final deptId = structure.department.id;
    late final StudentPlacement placement;
    late final String where;
    if (target.startsWith('section:')) {
      final section = structure.sections
          .firstWhere((s) => s.id == target.substring('section:'.length));
      placement = StudentPlacement(
          departmentId: deptId, year: section.year, sectionId: section.id);
      where = 'Year ${section.year} · Section ${section.name}';
    } else if (target.startsWith('year:')) {
      final year = int.parse(target.substring('year:'.length));
      placement = StudentPlacement(departmentId: deptId, year: year);
      where = 'Year $year';
    } else if (target.startsWith('dept:')) {
      final other = target.substring('dept:'.length);
      placement =
          StudentPlacement(departmentId: other, fromDepartmentId: deptId);
      final d = _departments.where((d) => d['id'] == other).firstOrNull;
      where = d?['code']?.toString() ?? 'another department';
    } else {
      placement = StudentPlacement(departmentId: deptId);
      where = 'no year';
    }
    setState(() => _moving = true);
    try {
      await ApiService.instance.setStudentPlacement(student.id, placement);
      if (mounted) {
        showToast(context, 'Moved ${student.displayName} to $where',
            kind: ToastKind.success);
      }
    } catch (e) {
      if (mounted) showToast(context, friendlyError(e), kind: ToastKind.error);
    }
    if (mounted) setState(() => _moving = false);
    await _load();
  }

  Future<void> _openSectionForm(
      {Section? section, bool teachersOnly = false}) async {
    final structure = _structure;
    if (structure == null) return;
    final saved = await showFormSheet<bool>(
      context,
      title: teachersOnly
          ? 'Teachers for Section ${section!.name}'
          : section == null
              ? 'New section'
              : 'Edit Section ${section.name}',
      builder: (_) => _SectionForm(
        departmentId: structure.department.id,
        years: structure.years,
        initialYear: _year,
        section: section,
        teachers: _teachers,
        teachersOnly: teachersOnly,
      ),
    );
    if (saved == true) {
      if (mounted) {
        showToast(
            context, section == null ? 'Section created' : 'Section saved',
            kind: ToastKind.success);
      }
      await _load();
    }
  }

  Future<void> _deleteSection(Section section) async {
    final count = _structure?.studentsIn(section.id).length ?? 0;
    final ok = await confirmDialog(
      context,
      title: 'Delete Section ${section.name}?',
      message:
          '${count == 0 ? 'It has no students.' : '$count students stay in Year ${section.year} without a section.'} '
          "The section's materials are deleted.",
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await ApiService.instance.deleteSection(section.id);
      if (mounted) {
        showToast(context, 'Section deleted', kind: ToastKind.success);
      }
    } catch (e) {
      if (mounted) showToast(context, friendlyError(e), kind: ToastKind.error);
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final admin = context.watch<AuthProvider>().user?.isAdmin ?? false;
    final structure = _structure;
    final ids = _departments.map((d) => d['id'].toString()).toSet();

    return AppPage(
      title: 'Department structure',
      subtitle: structure == null
          ? 'Years and sections'
          : '${structure.department.name} · ${structure.years} '
              '${structure.years == 1 ? 'year' : 'years'} · '
              '${structure.students.length} students',
      onRefresh: _load,
      actions: [
        OutlinedButton.icon(
          key: const Key('structure-back'),
          onPressed: () => context.go('/sections'),
          icon: const Icon(Icons.arrow_back_rounded, size: 18),
          label: const Text('Sections'),
        ),
        if (admin)
          FilledButton.icon(
            key: const Key('structure-add-section'),
            onPressed: structure == null ? null : () => _openSectionForm(),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('New section'),
          ),
      ],
      children: [
        if (_departments.isNotEmpty)
          DropdownButtonFormField<String>(
            key: ValueKey('structure-department-$_departmentId'),
            initialValue: ids.contains(_departmentId) ? _departmentId : null,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Department'),
            items: [
              for (final d in _departments)
                DropdownMenuItem(
                  value: d['id'].toString(),
                  child: Text(_deptLabel(d), overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: _pickDepartment,
          ),
        AsyncBody(
          loading: _loading,
          error: _error,
          onRetry: _load,
          isEmpty: structure == null,
          empty: const EmptyState(
              icon: Icons.account_tree_outlined, title: 'No departments yet'),
          builder: (_) => _board(structure!, admin),
        ),
      ],
    );
  }

  Widget _board(DepartmentStructure s, bool admin) {
    final targets = _targets(s);
    final others = [
      for (final d in _departments)
        if (d['id'] != s.department.id) d,
    ];

    Widget zone(String target, Widget Function(bool active) child) => admin
        ? StudentDropZone(
            key: Key('drop-$target'),
            onAccept: (data) => _move(data, target),
            builder: (context, active) => child(active),
          )
        : child(false);

    Widget students(List<SectionStudent> list, {String empty = 'Empty'}) {
      if (list.isEmpty) {
        return Text(admin ? 'Drop students here' : empty,
            style: context.text.bodySmall);
      }
      return Wrap(
        spacing: AppSpacing.xs,
        runSpacing: AppSpacing.xs,
        children: [
          for (final st in list)
            DraggableStudent(
              key: Key('structure-student-${st.id}'),
              enabled: admin && !_moving,
              data: StudentDragData(
                studentId: st.id,
                displayName: st.displayName,
                fromDepartmentId: s.department.id,
                fromSectionId: st.sectionId,
              ),
              moveTargets: [
                for (final t in targets)
                  if (t.id != _currentTarget(st)) t,
              ],
              onMove: (data, t) => _move(data, t.id),
              child: StudentDragChip(name: st.displayName, elevated: false),
            ),
        ],
      );
    }

    Widget sectionCard(Section sec) {
      final list = s.studentsIn(sec.id);
      final teacherNames = sec.teacherIds.map(_teacherName).toList();
      return zone(
        _sectionTarget(sec.id),
        (active) => DropHighlight(
          key: Key('structure-section-${sec.id}'),
          active: active,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Section ${sec.name}',
                            style: context.text.titleSmall,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                        Text(
                          teacherNames.isEmpty
                              ? 'No teacher assigned'
                              : teacherNames.join(', '),
                          style: context.text.bodySmall,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  StatusBadge(
                      label: '${list.length}', icon: Icons.school_outlined),
                  if (admin)
                    PopupMenuButton<String>(
                      key: Key('section-menu-${sec.id}'),
                      tooltip: 'Section actions',
                      onSelected: (v) => switch (v) {
                        'edit' => _openSectionForm(section: sec),
                        'teachers' =>
                          _openSectionForm(section: sec, teachersOnly: true),
                        _ => _deleteSection(sec),
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                            key: Key('section-action-edit'),
                            value: 'edit',
                            child: Text('Rename or move year')),
                        PopupMenuItem(
                            key: Key('section-action-teachers'),
                            value: 'teachers',
                            child: Text('Assign teachers')),
                        PopupMenuItem(
                            key: Key('section-action-delete'),
                            value: 'delete',
                            child: Text('Delete')),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              students(list, empty: 'No students yet'),
            ],
          ),
        ),
      );
    }

    Widget yearColumn(int year) {
      final unassigned = s.unassigned(year);
      final sections = s.sectionsInYear(year);
      return Column(
        key: Key('structure-year-$year'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'Year $year',
            subtitle: '${sections.length} '
                '${sections.length == 1 ? 'section' : 'sections'}',
          ),
          zone(
            _yearTarget(year),
            (active) => DropHighlight(
              active: active,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('No section · ${unassigned.length}',
                      style: context.text.labelMedium),
                  const SizedBox(height: AppSpacing.xs),
                  students(unassigned, empty: 'Everyone has a section'),
                ],
              ),
            ),
          ),
          for (final sec in sections) ...[
            const SizedBox(height: AppSpacing.sm),
            sectionCard(sec),
          ],
          if (sections.isEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Text('No sections in Year $year yet.',
                style: context.text.bodySmall),
          ],
        ],
      );
    }

    final noYear = s.unassigned(null);
    final noYearZone = zone(
      _noYear,
      (active) => DropHighlight(
        key: const Key('structure-no-year'),
        active: active,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('No year yet · ${noYear.length}',
                style: context.text.labelMedium),
            const SizedBox(height: AppSpacing.xs),
            students(noYear, empty: 'Everyone has a year'),
          ],
        ),
      ),
    );

    // Compact drop chips: other departments (and, when one year is shown at a
    // time, the other years).
    Widget dropChip(String target, String label, IconData icon) => zone(
          target,
          (active) => DropHighlight(
            key: Key('structure-chip-$target'),
            active: active,
            padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: context.colors.textSecondary),
                const SizedBox(width: AppSpacing.xs),
                Flexible(
                  child: Text(label,
                      style: context.text.labelMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
          ),
        );

    Widget departmentsPanel() => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeader(
              title: 'Other departments',
              subtitle: admin ? 'Drop a student to move them' : null,
            ),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                for (final d in others)
                  dropChip(_departmentTarget(d['id'].toString()),
                      d['code']?.toString() ?? '', Icons.account_tree_outlined),
              ],
            ),
          ],
        );

    final hint = admin
        ? 'Drag students between years, sections and departments. On touch, '
            'long-press a student first; or use the move button next to a name.'
        : 'Read-only: an admin organises sections and students.';

    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= 1000;
      final year = _year.clamp(1, s.years);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(hint, style: context.text.bodySmall),
          const SizedBox(height: AppSpacing.md),
          noYearZone,
          const SizedBox(height: AppSpacing.lg),
          if (wide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var y = 1; y <= s.years; y++) ...[
                  if (y > 1) const SizedBox(width: AppSpacing.md),
                  Expanded(child: yearColumn(y)),
                ],
                if (others.isNotEmpty) ...[
                  const SizedBox(width: AppSpacing.md),
                  SizedBox(width: 220, child: departmentsPanel()),
                ],
              ],
            )
          else ...[
            if (s.years > 1) ...[
              FilterChips<int>(
                key: const Key('structure-years'),
                options: [
                  for (var y = 1; y <= s.years; y++) FilterOption(y, 'Year $y'),
                ],
                selected: year,
                onSelected: (v) => setState(() => _year = v),
              ),
              if (admin) ...[
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    for (var y = 1; y <= s.years; y++)
                      if (y != year)
                        dropChip(_yearTarget(y), 'Drop into Year $y',
                            Icons.calendar_view_month_outlined),
                  ],
                ),
              ],
              const SizedBox(height: AppSpacing.md),
            ],
            yearColumn(year),
            if (others.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.lg),
              departmentsPanel(),
            ],
          ],
        ],
      );
    });
  }
}

/// Create a section, edit its name/year, or (with [teachersOnly]) pick its
/// teachers.
class _SectionForm extends StatefulWidget {
  const _SectionForm({
    required this.departmentId,
    required this.years,
    required this.initialYear,
    required this.teachers,
    this.section,
    this.teachersOnly = false,
  });

  final String departmentId;
  final int years;
  final int initialYear;
  final List<AdminUser> teachers;
  final Section? section;
  final bool teachersOnly;

  @override
  State<_SectionForm> createState() => _SectionFormState();
}

class _SectionFormState extends State<_SectionForm> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.section?.name ?? '');
  late int _year =
      (widget.section?.year ?? widget.initialYear).clamp(1, widget.years);
  late final Set<String> _teacherIds = {...?widget.section?.teacherIds};
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final api = ApiService.instance;
    final teacherIds = [
      for (final t in widget.teachers)
        if (_teacherIds.contains(t.id)) t.id,
      // Keep assignments to teachers this list does not show.
      for (final id in _teacherIds)
        if (!widget.teachers.any((t) => t.id == id)) id,
    ];
    try {
      final s = widget.section;
      if (s == null) {
        await api.createSection(
          departmentId: widget.departmentId,
          year: _year,
          name: _name.text.trim(),
          teacherIds: teacherIds,
        );
      } else if (widget.teachersOnly) {
        await api.updateSection(s.id, teacherIds: teacherIds);
      } else {
        final name = _name.text.trim();
        await api.updateSection(
          s.id,
          name: name != s.name ? name : null,
          year: _year != s.year ? _year : null,
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = friendlyError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final details = !widget.teachersOnly;
    final teachers = widget.section == null || widget.teachersOnly;
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error != null) ...[
            FormErrorBanner(key: const Key('section-error'), message: _error!),
            const SizedBox(height: AppSpacing.md),
          ],
          if (details) ...[
            DropdownButtonFormField<int>(
              key: const Key('section-year'),
              initialValue: _year,
              decoration: const InputDecoration(labelText: 'Year'),
              items: [
                for (var y = 1; y <= widget.years; y++)
                  DropdownMenuItem(value: y, child: Text('Year $y')),
              ],
              onChanged: (v) => setState(() => _year = v ?? _year),
            ),
            const SizedBox(height: AppSpacing.md),
            TextFormField(
              key: const Key('section-name'),
              controller: _name,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                  labelText: 'Section name', hintText: 'e.g. A'),
              validator: (v) {
                final t = v?.trim() ?? '';
                if (t.isEmpty) return 'Enter a name';
                if (t.length > 40) return 'Keep it under 40 characters';
                return null;
              },
            ),
          ],
          if (teachers) ...[
            if (details) const SizedBox(height: AppSpacing.md),
            Text('TEACHERS', style: context.text.labelSmall),
            const SizedBox(height: AppSpacing.xxs),
            if (widget.teachers.isEmpty)
              Text('No active teacher accounts.',
                  style: context.text.bodyMedium)
            else
              for (final t in widget.teachers)
                CheckboxListTile(
                  key: Key('section-teacher-${t.id}'),
                  value: _teacherIds.contains(t.id),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(t.displayName,
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  onChanged: (v) => setState(() => v == true
                      ? _teacherIds.add(t.id)
                      : _teacherIds.remove(t.id)),
                ),
          ],
          const SizedBox(height: AppSpacing.lg),
          Align(
            alignment: Alignment.centerRight,
            child: BusyButton(
              key: const Key('section-save'),
              label: widget.section == null ? 'Create section' : 'Save',
              busy: _busy,
              onPressed: _save,
            ),
          ),
        ],
      ),
    );
  }
}
