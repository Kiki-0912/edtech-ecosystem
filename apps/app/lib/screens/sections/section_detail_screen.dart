import 'package:edtech_app/auth/auth_provider.dart';
import 'package:edtech_app/models/material.dart';
import 'package:edtech_app/models/section.dart';
import 'package:edtech_app/screens/materials/materials_screen.dart';
import 'package:edtech_app/services/api_service.dart';
import 'package:edtech_app/ui/ui.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// One section: a grid of its students and the section's materials.
class SectionDetailScreen extends StatefulWidget {
  const SectionDetailScreen({super.key, required this.sectionId});

  final String sectionId;

  @override
  State<SectionDetailScreen> createState() => _SectionDetailScreenState();
}

class _SectionDetailScreenState extends State<SectionDetailScreen> {
  Section? _section;
  List<SectionStudent> _students = const [];
  List<TeachingMaterial> _materials = const [];
  UploadConfig _uploads = UploadConfig.disabled;
  bool _loading = true;
  bool _loaded = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final api = ApiService.instance;
    setState(() {
      _loading = !_loaded;
      _error = null;
    });
    try {
      final sections = await api.getSections();
      final section =
          sections.where((s) => s.id == widget.sectionId).firstOrNull;
      if (section == null) {
        throw ApiException(404, 'This section does not exist or is not yours.',
            code: 'NOT_FOUND');
      }
      final results = await Future.wait<Object>([
        api.getSectionStudents(section.id),
        api.getMaterials(sectionId: section.id),
        loadUploadConfig(),
      ]);
      if (!mounted) return;
      setState(() {
        _section = section;
        _students = results[0] as List<SectionStudent>;
        _materials = results[1] as List<TeachingMaterial>;
        _uploads = results[2] as UploadConfig;
        _loading = false;
        _loaded = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Future<void> _addMaterial(Section section) async {
    final target = MaterialTarget.section(section.id, section.displayName);
    final saved = await showAddMaterialSheet(context,
        targets: [target], initial: target, uploads: _uploads);
    if (saved == true) {
      if (mounted) {
        showToast(context, 'Material added', kind: ToastKind.success);
      }
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    final section = _section;
    final canAdd = section != null &&
        user != null &&
        (user.isAdmin || section.teacherIds.contains(user.id));

    return AppPage(
      title: section?.displayName ?? 'Section',
      subtitle: section?.departmentName,
      onRefresh: _load,
      actions: [
        OutlinedButton.icon(
          key: const Key('section-back'),
          onPressed: () => context.go('/sections'),
          icon: const Icon(Icons.arrow_back_rounded, size: 18),
          label: const Text('All sections'),
        ),
        if (canAdd)
          FilledButton.icon(
            key: const Key('section-add-material'),
            onPressed: () => _addMaterial(section),
            icon: const Icon(Icons.video_call_outlined, size: 18),
            label: const Text('Add material'),
          ),
      ],
      children: [
        AsyncBody(
          loading: _loading,
          error: _error,
          onRetry: _load,
          isEmpty: false,
          builder: (_) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionCard(
                title: 'Students',
                subtitle: '${_students.length} in this section',
                child: _students.isEmpty
                    ? const EmptyState(
                        icon: Icons.school_outlined,
                        title: 'No students placed yet')
                    : ResponsiveGrid(
                        minItemWidth: 200,
                        spacing: AppSpacing.sm,
                        children: [
                          for (final (i, s) in _students.indexed)
                            FadeSlideIn(
                              delay: AppMotion.delayFor(i),
                              offset: 8,
                              child: StudentTile(student: s),
                            ),
                        ],
                      ),
              ),
              const SizedBox(height: AppSpacing.lg),
              SectionCard(
                title: 'Materials',
                subtitle: 'Videos and files for this section',
                child: _materials.isEmpty
                    ? const EmptyState(
                        icon: Icons.video_library_outlined,
                        title: 'No materials yet')
                    : MaterialList(materials: _materials, onChanged: _load),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A student in a grid: avatar, name and contact.
class StudentTile extends StatelessWidget {
  const StudentTile({super.key, required this.student});

  final SectionStudent student;

  @override
  Widget build(BuildContext context) {
    final contact = student.email.isNotEmpty ? student.email : student.phone;
    return Container(
      key: Key('student-tile-${student.id}'),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: context.colors.surfaceMuted,
        borderRadius: AppRadius.mdAll,
      ),
      child: Row(
        children: [
          Avatar(name: student.displayName, size: 32),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(student.displayName,
                    style: context.text.titleSmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
                if (contact.isNotEmpty)
                  Text(contact,
                      style: context.text.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
