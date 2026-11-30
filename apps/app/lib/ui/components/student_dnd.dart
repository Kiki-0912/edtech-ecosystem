import 'package:edtech_app/ui/components/content.dart';
import 'package:edtech_app/ui/tokens.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';

/// What a dragged student carries: who it is and where it came from.
@immutable
class StudentDragData {
  const StudentDragData({
    required this.studentId,
    required this.displayName,
    this.fromDepartmentId,
    this.fromSectionId,
    this.fromCourseId,
  });

  final String studentId;
  final String displayName;
  final String? fromDepartmentId;
  final String? fromSectionId;
  final String? fromCourseId;
}

/// A destination offered by the "Move to…" menu. [id] is the same id the
/// matching [StudentDropZone] reports, so one callback handles both.
@immutable
class StudentMoveTarget {
  const StudentMoveTarget({required this.id, required this.label});

  final String id;
  final String label;
}

const _mouseDevices = {PointerDeviceKind.mouse, PointerDeviceKind.trackpad};
const _touchDevices = {
  PointerDeviceKind.touch,
  PointerDeviceKind.stylus,
  PointerDeviceKind.invertedStylus,
  PointerDeviceKind.unknown,
};

/// Starts at once with a mouse or trackpad (web/desktop).
class _MouseDraggable<T extends Object> extends Draggable<T> {
  const _MouseDraggable({
    super.key,
    required super.child,
    required super.feedback,
    super.data,
    super.childWhenDragging,
    super.onDragStarted,
    super.onDragEnd,
  });

  @override
  MultiDragGestureRecognizer createRecognizer(
          GestureMultiDragStartCallback onStart) =>
      ImmediateMultiDragGestureRecognizer(supportedDevices: _mouseDevices)
        ..onStart = onStart;
}

/// Starts after a long press on touch, so the page still scrolls normally.
class _TouchDraggable<T extends Object> extends LongPressDraggable<T> {
  const _TouchDraggable({
    super.key,
    required super.child,
    required super.feedback,
    super.data,
    super.childWhenDragging,
    super.onDragStarted,
    super.onDragEnd,
  });

  @override
  DelayedMultiDragGestureRecognizer createRecognizer(
          GestureMultiDragStartCallback onStart) =>
      DelayedMultiDragGestureRecognizer(
          delay: kLongPressTimeout, supportedDevices: _touchDevices)
        ..onStart = (position) {
          final result = onStart(position);
          if (result != null) HapticFeedback.selectionClick();
          return result;
        };
}

/// A student that can be dragged onto a [StudentDropZone]: immediately with a
/// mouse, after a long press on touch. When [moveTargets] is not empty it
/// also gets a "Move to…" menu (the keyboard / screen-reader / small-screen
/// fallback) that reports the chosen target through [onMove].
class DraggableStudent extends StatefulWidget {
  const DraggableStudent({
    super.key,
    required this.data,
    required this.child,
    this.moveTargets = const [],
    this.onMove,
    this.enabled = true,
  });

  final StudentDragData data;
  final Widget child;
  final List<StudentMoveTarget> moveTargets;
  final void Function(StudentDragData data, StudentMoveTarget target)? onMove;

  /// False renders [child] only (read-only views).
  final bool enabled;

  @override
  State<DraggableStudent> createState() => _DraggableStudentState();
}

class _DraggableStudentState extends State<DraggableStudent> {
  bool _dragging = false;

  void _setDragging(bool value) {
    if (mounted && _dragging != value) setState(() => _dragging = value);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    final id = widget.data.studentId;
    final feedback = StudentDragChip(name: widget.data.displayName);
    final placeholder = Opacity(opacity: 0.4, child: widget.child);

    Widget body = _MouseDraggable<StudentDragData>(
      data: widget.data,
      feedback: feedback,
      childWhenDragging: placeholder,
      onDragStarted: () => _setDragging(true),
      onDragEnd: (_) => _setDragging(false),
      child: _TouchDraggable<StudentDragData>(
        data: widget.data,
        feedback: feedback,
        childWhenDragging: placeholder,
        onDragStarted: () => _setDragging(true),
        onDragEnd: (_) => _setDragging(false),
        child: MouseRegion(
          cursor:
              _dragging ? SystemMouseCursors.grabbing : SystemMouseCursors.grab,
          child: widget.child,
        ),
      ),
    );

    if (widget.moveTargets.isNotEmpty && widget.onMove != null) {
      body = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: body),
          PopupMenuButton<StudentMoveTarget>(
            key: Key('student-move-$id'),
            tooltip: 'Move ${widget.data.displayName} to…',
            icon: const Icon(Icons.drive_file_move_outline, size: 18),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 200),
            onSelected: (target) => widget.onMove!(widget.data, target),
            itemBuilder: (_) => [
              PopupMenuItem<StudentMoveTarget>(
                enabled: false,
                child: Text('Move to…', style: context.text.labelMedium),
              ),
              for (final t in widget.moveTargets)
                PopupMenuItem<StudentMoveTarget>(
                  key: Key('move-target-${t.id}'),
                  value: t,
                  child: Text(t.label, overflow: TextOverflow.ellipsis),
                ),
            ],
          ),
        ],
      );
    }
    return Semantics(
      label: widget.data.displayName,
      hint: 'Long press and drag to move',
      child: body,
    );
  }
}

/// The floating chip shown under the pointer while dragging, also handy as
/// a compact draggable student label.
class StudentDragChip extends StatelessWidget {
  const StudentDragChip({super.key, required this.name, this.elevated = true});

  final String name;
  final bool elevated;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.xxs, AppSpacing.xxs, AppSpacing.sm, AppSpacing.xxs),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: AppRadius.pillAll,
          border: Border.all(color: elevated ? c.accent : c.border),
          boxShadow: elevated ? appShadow(c) : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Avatar(name: name, size: 24),
            const SizedBox(width: AppSpacing.xs),
            Flexible(
              child: Text(name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      context.text.labelMedium?.copyWith(color: c.textPrimary)),
            ),
          ],
        ),
      ),
    );
  }
}

/// A place students can be dropped. [builder] gets `true` while a student
/// that [canAccept] allows hovers over it, to draw the highlight; or use the
/// default [StudentDropZone.decorated] look.
class StudentDropZone extends StatelessWidget {
  const StudentDropZone({
    super.key,
    required this.onAccept,
    required this.builder,
    this.canAccept,
  });

  /// A bordered zone that tints with the accent while hovered.
  factory StudentDropZone.decorated({
    Key? key,
    required void Function(StudentDragData data) onAccept,
    required Widget child,
    bool Function(StudentDragData data)? canAccept,
    EdgeInsetsGeometry padding = const EdgeInsets.all(AppSpacing.sm),
  }) =>
      StudentDropZone(
        key: key,
        onAccept: onAccept,
        canAccept: canAccept,
        builder: (context, active) =>
            DropHighlight(active: active, padding: padding, child: child),
      );

  final void Function(StudentDragData data) onAccept;
  final bool Function(StudentDragData data)? canAccept;
  final Widget Function(BuildContext context, bool active) builder;

  @override
  Widget build(BuildContext context) {
    return DragTarget<StudentDragData>(
      onWillAcceptWithDetails: (details) =>
          canAccept?.call(details.data) ?? true,
      onAcceptWithDetails: (details) => onAccept(details.data),
      builder: (context, candidates, _) =>
          builder(context, candidates.isNotEmpty),
    );
  }
}

/// The drop-zone surface: muted at rest, accent-tinted while [active].
class DropHighlight extends StatelessWidget {
  const DropHighlight({
    super.key,
    required this.active,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.sm),
  });

  final bool active;
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      padding: padding,
      decoration: BoxDecoration(
        color: active ? c.accentSoft : c.surfaceMuted,
        borderRadius: AppRadius.mdAll,
        border: Border.all(
            color: active ? c.accent : c.border, width: active ? 2 : 1),
      ),
      child: child,
    );
  }
}
