import 'package:edtech_app/auth/auth_provider.dart';
import 'package:edtech_app/formats.dart';
import 'package:edtech_app/models/assignment.dart';
import 'package:edtech_app/models/attachment.dart';
import 'package:edtech_app/models/course.dart';
import 'package:edtech_app/models/submission.dart';
import 'package:edtech_app/screens/courses/assignment_form.dart';
import 'package:edtech_app/screens/courses/course_detail_screen.dart'
    show assignmentStatus, managesCourse;
import 'package:edtech_app/services/api_service.dart';
import 'package:edtech_app/ui/ui.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Assignment detail. Students submit work; staff see the class roster.
/// Managers (admins, the course's teacher) also edit, re-status and delete.
class AssignmentScreen extends StatefulWidget {
  const AssignmentScreen({
    super.key,
    required this.courseId,
    required this.assignmentId,
  });

  final String courseId;
  final String assignmentId;

  @override
  State<AssignmentScreen> createState() => _AssignmentScreenState();
}

class _AssignmentScreenState extends State<AssignmentScreen> {
  Assignment? _assignment;
  Course? _course;
  List<Map<String, dynamic>> _roster = const [];
  bool _statusBusy = false;

  /// The signed-in student's own submission, from the last submit response.
  /// The roster (which carries everyone's status) is staff-only in the API.
  Submission? _mine;
  bool _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final api = ApiService.instance;
    final isStudent = context.read<AuthProvider>().user?.isStudent ?? false;
    setState(() {
      _loading = _assignment == null;
      _error = null;
    });
    try {
      final results = await Future.wait([
        api.getAssignment(widget.assignmentId),
        isStudent
            ? Future.value(const <Map<String, dynamic>>[])
            : api.getRoster(widget.assignmentId),
        // Only to decide who manages it; students never manage a course.
        isStudent
            ? Future.value(const <Course>[])
            : api.getCourses().catchError((_) => const <Course>[]),
      ]);
      if (!mounted) return;
      final assignment = results[0] as Assignment;
      setState(() {
        _assignment = assignment;
        _course = (results[2] as List<Course>)
            .where((c) => c.id == assignment.courseId)
            .firstOrNull;
        _roster = results[1] as List<Map<String, dynamic>>;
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

  Future<void> _edit(Assignment a) async {
    final saved =
        await showAssignmentForm(context, courseId: a.courseId, initial: a);
    if (saved == null || !mounted) return;
    setState(() => _assignment = saved);
    showToast(context, 'Assignment updated', kind: ToastKind.success);
    await _load();
  }

  Future<void> _setStatus(Assignment a, String status) async {
    if (status == a.status) return;
    setState(() => _statusBusy = true);
    try {
      final saved =
          await ApiService.instance.updateAssignment(a.id, status: status);
      if (!mounted) return;
      setState(() => _assignment = saved);
      showToast(context, 'Marked ${kAssignmentStatuses[status]}',
          kind: ToastKind.success);
    } catch (e) {
      if (mounted) showToast(context, friendlyError(e), kind: ToastKind.error);
    } finally {
      if (mounted) setState(() => _statusBusy = false);
    }
  }

  Future<void> _delete(Assignment a) async {
    final ok = await confirmDialog(
      context,
      title: 'Delete assignment?',
      message: '"${a.title}" will be removed with all its submissions and '
          'its calendar deadline. This cannot be undone.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await ApiService.instance.deleteAssignment(a.id);
      if (!mounted) return;
      showToast(context, 'Assignment deleted', kind: ToastKind.success);
      context.go('/courses/${widget.courseId}');
    } catch (e) {
      if (mounted) showToast(context, friendlyError(e), kind: ToastKind.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    final a = _assignment;

    final back = Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        key: const Key('assignment-back'),
        onPressed: () => context.go('/courses/${widget.courseId}'),
        icon: const Icon(Icons.arrow_back_rounded, size: 18),
        label: const Text('Back to course'),
      ),
    );

    if (a == null) {
      return AppPage(title: 'Assignment', children: [
        back,
        AsyncBody(
          loading: _loading,
          error: _error,
          onRetry: _load,
          isEmpty: false,
          builder: (_) => const SizedBox.shrink(),
        ),
      ]);
    }

    final (statusLabel, statusTone) = assignmentStatus(a);
    final mine = _mine == null
        ? null
        : <String, dynamic>{
            'status': _mine!.status,
            'submittedAt': _mine!.submittedAt?.toUtc().toIso8601String(),
          };

    final manages = user?.isStudent == false && managesCourse(user, _course);

    return AppPage(
      title: a.title,
      subtitle: 'Due ${shortDate(a.dueAt)} at ${clockTime(a.dueAt)}',
      onRefresh: _load,
      actions: [
        StatusBadge(label: statusLabel, tone: statusTone),
        if (manages) ...[
          OutlinedButton.icon(
            key: const Key('assignment-edit'),
            onPressed: () => _edit(a),
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: const Text('Edit'),
          ),
          OutlinedButton.icon(
            key: const Key('assignment-delete'),
            onPressed: () => _delete(a),
            style: OutlinedButton.styleFrom(
                foregroundColor: context.colors.danger),
            icon: const Icon(Icons.delete_outline_rounded, size: 18),
            label: const Text('Delete'),
          ),
        ],
      ],
      children: [
        back,
        SectionCard(
          title: 'Instructions',
          child: Text(a.brief.isEmpty ? 'No instructions provided.' : a.brief,
              style: context.text.bodyLarge),
        ),
        if (manages)
          SectionCard(
            title: 'Status',
            subtitle: switch (a.status) {
              'draft' => 'Hidden from students',
              'closed' => 'Visible, no longer accepting work',
              _ => 'Visible and accepting work',
            },
            child: Align(
              alignment: Alignment.centerLeft,
              child: SegmentedButton<String>(
                key: const Key('assignment-status-quick'),
                showSelectedIcon: false,
                segments: [
                  for (final s in kAssignmentStatuses.entries)
                    ButtonSegment(
                      value: s.key,
                      label: Text(s.value, key: Key('assignment-set-${s.key}')),
                    ),
                ],
                selected: {a.status},
                onSelectionChanged: _statusBusy
                    ? null
                    : (selection) => _setStatus(a, selection.first),
              ),
            ),
          ),
        if (user?.isStudent == true)
          _SubmissionCard(
            assignment: a,
            studentId: user!.id,
            current: mine,
            onSubmitted: (submission) async {
              setState(() => _mine = submission);
              await _load();
            },
            onRefresh: _load,
          )
        else
          _RosterCard(
            roster: _roster,
            assignmentId: a.id,
          ),
      ],
    );
  }
}

Tone submissionTone(String? status) => switch (status) {
      'submitted' => Tone.success,
      'late' => Tone.warning,
      'pending' => Tone.info,
      _ => Tone.danger,
    };

String submissionLabel(String? status) => switch (status) {
      'submitted' => 'Submitted',
      'late' => 'Submitted late',
      'pending' => 'In progress',
      _ => 'Missing',
    };

class _SubmissionCard extends StatefulWidget {
  const _SubmissionCard({
    required this.assignment,
    required this.studentId,
    required this.current,
    required this.onSubmitted,
    required this.onRefresh,
  });

  final Assignment assignment;
  final String studentId;
  final Map<String, dynamic>? current;
  final Future<void> Function(Submission submission) onSubmitted;

  /// Reloads the assignment, e.g. after it was closed while the page was open.
  final Future<void> Function() onRefresh;

  @override
  State<_SubmissionCard> createState() => _SubmissionCardState();
}

class _SubmissionCardState extends State<_SubmissionCard> {
  final _link = TextEditingController();
  final _label = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _link.dispose();
    _label.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final url = _link.text.trim();
    final uri = Uri.tryParse(url);
    if (url.isEmpty || uri == null || !uri.hasScheme) {
      showToast(context, 'Paste a full link, e.g. https://docs.google.com/…',
          kind: ToastKind.error);
      return;
    }
    setState(() => _busy = true);
    try {
      final submission = await ApiService.instance.submitAssignment(
        assignmentId: widget.assignment.id,
        studentId: widget.studentId,
        attachments: [
          Attachment(
            id: 'att-${DateTime.now().microsecondsSinceEpoch}',
            fileName:
                _label.text.trim().isEmpty ? uri.host : _label.text.trim(),
            mimeType: 'text/uri-list',
            sizeBytes: 0,
            url: url,
          ),
        ],
      );
      if (!mounted) return;
      _link.clear();
      _label.clear();
      showToast(context, 'Work submitted', kind: ToastKind.success);
      await widget.onSubmitted(submission);
    } catch (e) {
      if (!mounted) return;
      showToast(context, friendlyError(e), kind: ToastKind.error);
      // Closed (or moved back to draft) since the page loaded: show that.
      if (e is ApiException &&
          (e.code == 'ASSIGNMENT_CLOSED' || e.code == 'ASSIGNMENT_DRAFT')) {
        await widget.onRefresh();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = widget.current?['status']?.toString();
    final submittedAt = parseServerTime(widget.current?['submittedAt']);
    final hasSubmission = status == 'submitted' || status == 'late';
    final open = widget.assignment.isOpen;

    return SectionCard(
      title: 'Your submission',
      trailing: StatusBadge(
          label: submissionLabel(status), tone: submissionTone(status)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (hasSubmission && submittedAt != null)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.md),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox.square(
                      dimension: 28,
                      child: Stack(
                        alignment: Alignment.center,
                        clipBehavior: Clip.none,
                        children: [
                          const OverflowBox(
                            maxWidth: 56,
                            maxHeight: 56,
                            child: SuccessBurst(size: 56),
                          ),
                          Container(
                            width: 28,
                            height: 28,
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: context.colors.successSoft,
                              shape: BoxShape.circle,
                            ),
                            child: AnimatedCheck(
                                size: 20,
                                color: context.colors.success,
                                stroke: 2.6),
                          ),
                        ],
                      )),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      'Handed in ${shortDate(submittedAt)} at ${clockTime(submittedAt)}.'
                      '${open ? ' You can resubmit until the assignment closes.' : ''}',
                      style: context.text.bodyMedium,
                    ),
                  ),
                ],
              ),
            ),
          if (!open)
            Row(
              key: const Key('assignment-closed'),
              children: [
                Icon(Icons.lock_outline_rounded,
                    size: 20, color: context.colors.textMuted),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text('This assignment is closed',
                      style: context.text.titleSmall),
                ),
              ],
            )
          else ...[
            TextField(
              key: const Key('submission-link'),
              controller: _link,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'Link to your work',
                hintText: 'https://…',
                prefixIcon: Icon(Icons.link_rounded, size: 20),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            TextField(
              key: const Key('submission-label'),
              controller: _label,
              decoration: const InputDecoration(
                labelText: 'Title (optional)',
                prefixIcon: Icon(Icons.title_rounded, size: 20),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Align(
              alignment: Alignment.centerLeft,
              child: BusyButton(
                key: const Key('submission-submit'),
                label: hasSubmission ? 'Resubmit' : 'Submit work',
                icon: Icons.upload_rounded,
                busy: _busy,
                onPressed: _busy ? null : _submit,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _RosterCard extends StatelessWidget {
  const _RosterCard({required this.roster, required this.assignmentId});

  final List<Map<String, dynamic>> roster;
  final String assignmentId;

  @override
  Widget build(BuildContext context) {
    final handedIn = roster
        .where((r) => r['status'] == 'submitted' || r['status'] == 'late')
        .length;
    return SectionCard(
      title: 'Submissions',
      subtitle: '$handedIn of ${roster.length} handed in',
      child: roster.isEmpty
          ? const EmptyState(
              icon: Icons.groups_outlined, title: 'No students enrolled')
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ProgressBar(
                    value: roster.isEmpty ? 0 : handedIn / roster.length,
                    tone: Tone.success),
                const SizedBox(height: AppSpacing.sm),
                for (final r in roster)
                  ListRow(
                    key: Key('roster-${r['studentId']}'),
                    leading: Avatar(
                        name: r['displayName']?.toString() ?? '?', size: 36),
                    title: r['displayName']?.toString() ?? 'Student',
                    subtitle: r['effortScore'] != null
                        ? 'Effort score ${r['effortScore']}'
                        : null,
                    trailing: StatusBadge(
                      label: submissionLabel(r['status']?.toString()),
                      tone: submissionTone(r['status']?.toString()),
                    ),
                    onTap: () => context.go(
                        '/integrity?assignment=$assignmentId&student=${r['studentId']}'),
                  ),
              ],
            ),
    );
  }
}
