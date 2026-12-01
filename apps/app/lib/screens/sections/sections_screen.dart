import 'package:edtech_app/auth/auth_provider.dart';
import 'package:edtech_app/models/section.dart';
import 'package:edtech_app/services/api_service.dart';
import 'package:edtech_app/ui/ui.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// "Sections": a teacher's assigned sections (every section for an admin,
/// plus the way into the department structure board). Tap a section to see
/// its students and materials.
class SectionsScreen extends StatefulWidget {
  const SectionsScreen({super.key});

  @override
  State<SectionsScreen> createState() => _SectionsScreenState();
}

class _SectionsScreenState extends State<SectionsScreen> {
  List<Section> _sections = const [];
  bool _loading = true;
  bool _loaded = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = !_loaded;
      _error = null;
    });
    try {
      final sections = await ApiService.instance.getSections();
      if (!mounted) return;
      setState(() {
        _sections = sections;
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

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    final admin = user?.isAdmin ?? false;
    final staff = admin || (user?.isTeacher ?? false);
    final byDepartment = <String, List<Section>>{};
    for (final s in _sections) {
      byDepartment.putIfAbsent(s.departmentName, () => []).add(s);
    }

    return AppPage(
      title: 'Sections',
      subtitle: admin
          ? 'Every section, by department and year'
          : staff
              ? 'The sections you teach'
              : 'Your class sections',
      onRefresh: _load,
      actions: [
        if (staff)
          FilledButton.icon(
            key: const Key('sections-structure'),
            onPressed: () => context.go('/sections/structure'),
            icon: const Icon(Icons.account_tree_outlined, size: 18),
            label: Text(admin ? 'Organise sections' : 'Department structure'),
          ),
      ],
      children: [
        AsyncBody(
          loading: _loading,
          error: _error,
          onRetry: _load,
          isEmpty: _sections.isEmpty,
          empty: EmptyState(
            icon: Icons.groups_2_outlined,
            illustration: IllustrationKind.nothing,
            title: 'No sections yet',
            message: admin
                ? 'Create sections for each department year, then drag '
                    'students into them.'
                : staff
                    ? 'An admin assigns teachers to sections.'
                    : 'You have not been placed in a section yet.',
          ),
          builder: (_) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final entry in byDepartment.entries) ...[
                SectionHeader(title: entry.key),
                ResponsiveGrid(
                  minItemWidth: 260,
                  children: [
                    for (final (i, s) in entry.value.indexed)
                      FadeSlideIn(
                        delay: AppMotion.delayFor(i),
                        offset: 8,
                        child: SectionTile(
                          section: s,
                          isMine:
                              user != null && s.teacherIds.contains(user.id),
                          onTap: staff
                              ? () => context.go('/sections/${s.id}')
                              : null,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Summary card for one section.
class SectionTile extends StatelessWidget {
  const SectionTile({
    super.key,
    required this.section,
    this.isMine = false,
    this.onTap,
  });

  final Section section;
  final bool isMine;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final s = section;
    final teachers = s.teacherIds.length;
    return AppCard(
      key: Key('section-${s.id}'),
      onTap: onTap,
      child: Row(
        children: [
          IconBadge(
            icon: Icons.groups_2_outlined,
            tone: isMine ? Tone.accent : Tone.info,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.displayName,
                    style: context.text.titleSmall,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis),
                const SizedBox(height: AppSpacing.xxs),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xxs,
                  children: [
                    StatusBadge(
                      label: '${s.studentCount} '
                          '${s.studentCount == 1 ? 'student' : 'students'}',
                      icon: Icons.school_outlined,
                    ),
                    StatusBadge(
                      label: teachers == 0
                          ? 'No teacher'
                          : '$teachers ${teachers == 1 ? 'teacher' : 'teachers'}',
                      tone: teachers == 0 ? Tone.warning : Tone.neutral,
                      icon: Icons.person_outline_rounded,
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (onTap != null)
            Icon(Icons.chevron_right_rounded, color: context.colors.textMuted),
        ],
      ),
    );
  }
}
