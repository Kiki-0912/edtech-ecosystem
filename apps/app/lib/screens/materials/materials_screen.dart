import 'package:edtech_app/auth/auth_provider.dart';
import 'package:edtech_app/formats.dart';
import 'package:edtech_app/models/course.dart';
import 'package:edtech_app/models/material.dart';
import 'package:edtech_app/models/section.dart';
import 'package:edtech_app/models/user.dart';
import 'package:edtech_app/screens/home/home_data.dart' show myCourses;
import 'package:edtech_app/services/api_service.dart';
import 'package:edtech_app/ui/ui.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

/// Where a material lives: one course or one section.
@immutable
class MaterialTarget {
  const MaterialTarget.course(String id, this.label)
      : courseId = id,
        sectionId = null;
  const MaterialTarget.section(String id, this.label)
      : sectionId = id,
        courseId = null;

  final String? courseId;
  final String? sectionId;
  final String label;

  String get key =>
      courseId != null ? 'course:$courseId' : 'section:$sectionId';

  @override
  bool operator ==(Object other) => other is MaterialTarget && other.key == key;

  @override
  int get hashCode => key.hashCode;
}

String _materialKey(TeachingMaterial m) =>
    m.courseId != null ? 'course:${m.courseId}' : 'section:${m.sectionId}';

String courseLabel(Course c) => '${c.code} · ${c.title}';

/// Courses and sections [user] may add materials to.
List<MaterialTarget> materialTargetsFor(
    User user, List<Course> courses, List<Section> sections) {
  if (user.isStudent) return const [];
  return [
    for (final c in courses)
      if (user.isAdmin || c.teacherId == user.id)
        MaterialTarget.course(c.id, courseLabel(c)),
    for (final s in sections)
      if (user.isAdmin || s.teacherIds.contains(user.id))
        MaterialTarget.section(s.id, s.displayName),
  ];
}

/// Uploads are off offline and whenever the server says so.
Future<UploadConfig> loadUploadConfig() async {
  final api = ApiService.instance;
  if (api.isOffline) return UploadConfig.disabled;
  try {
    return await api.getUploadConfig();
  } catch (_) {
    return UploadConfig.disabled;
  }
}

Future<void> openMaterial(BuildContext context, TeachingMaterial m) async {
  final uri = Uri.tryParse(m.url);
  var opened = false;
  if (uri != null) {
    try {
      opened = await launchUrl(uri,
          mode: LaunchMode.externalApplication, webOnlyWindowName: '_blank');
    } catch (_) {
      opened = false;
    }
  }
  if (!opened && context.mounted) {
    showToast(context, 'Could not open ${m.url}', kind: ToastKind.error);
  }
}

/// "Videos": teaching materials (videos and files) for the caller's courses
/// and sections. Teachers and admins add links or upload files.
class MaterialsScreen extends StatefulWidget {
  const MaterialsScreen({super.key});

  @override
  State<MaterialsScreen> createState() => _MaterialsScreenState();
}

class _MaterialsScreenState extends State<MaterialsScreen> {
  List<TeachingMaterial> _materials = const [];
  List<Course> _courses = const [];
  List<Section> _sections = const [];
  UploadConfig _uploads = UploadConfig.disabled;
  String? _filter;
  bool _loading = true;
  bool _loaded = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final user = context.read<AuthProvider>().user;
    if (user == null) return;
    final api = ApiService.instance;
    setState(() {
      _loading = !_loaded;
      _error = null;
    });
    try {
      final results = await Future.wait<Object>([
        api.getMaterials(),
        api.getCourses(),
        api.getSections().catchError((_) => <Section>[]),
        loadUploadConfig(),
      ]);
      if (!mounted) return;
      setState(() {
        _materials = results[0] as List<TeachingMaterial>;
        _courses = myCourses(user, results[1] as List<Course>);
        _sections = results[2] as List<Section>;
        _uploads = results[3] as UploadConfig;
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

  String _label(String key) {
    final id = key.substring(key.indexOf(':') + 1);
    if (key.startsWith('course:')) {
      final c = _courses.where((c) => c.id == id).firstOrNull;
      return c == null ? 'Course' : courseLabel(c);
    }
    return _sections.where((s) => s.id == id).firstOrNull?.displayName ??
        'Section';
  }

  Future<void> _add(List<MaterialTarget> targets) async {
    final saved = await showAddMaterialSheet(context,
        targets: targets, uploads: _uploads);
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
    final targets = user == null
        ? const <MaterialTarget>[]
        : materialTargetsFor(user, _courses, _sections);
    final groups = <String, List<TeachingMaterial>>{};
    for (final m in _materials) {
      groups.putIfAbsent(_materialKey(m), () => []).add(m);
    }
    final filter = groups.containsKey(_filter) ? _filter : null;
    final shown = filter == null ? groups.keys.toList() : [filter];
    final videos = _materials.where((m) => m.isVideo).length;

    return AppPage(
      title: 'Videos',
      subtitle: _loaded
          ? '$videos ${videos == 1 ? 'video' : 'videos'} · '
              '${_materials.length - videos} files'
          : 'Lectures, links and files from your teachers',
      onRefresh: _load,
      actions: [
        if (user != null && !user.isStudent)
          FilledButton.icon(
            key: const Key('material-add'),
            onPressed:
                _loaded && targets.isNotEmpty ? () => _add(targets) : null,
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Add material'),
          ),
      ],
      children: [
        if (groups.length > 1)
          FilterChips<String?>(
            key: const Key('materials-filter'),
            options: [
              const FilterOption(null, 'All'),
              for (final key in groups.keys) FilterOption(key, _label(key)),
            ],
            selected: filter,
            onSelected: (v) => setState(() => _filter = v),
          ),
        AsyncBody(
          loading: _loading,
          error: _error,
          onRetry: _load,
          isEmpty: _materials.isEmpty,
          empty: EmptyState(
            icon: Icons.video_library_outlined,
            illustration: IllustrationKind.nothing,
            title: 'No materials yet',
            message: user?.isStudent ?? true
                ? 'Videos and files your teachers share will appear here.'
                : 'Share a YouTube or Drive link, or upload a file.',
          ),
          builder: (_) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final key in shown) ...[
                SectionCard(
                  key: Key('materials-group-$key'),
                  title: _label(key),
                  subtitle: '${groups[key]!.length} '
                      '${groups[key]!.length == 1 ? 'item' : 'items'}',
                  child: MaterialList(
                    materials: groups[key]!,
                    onChanged: _load,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Rows of materials with open / edit / delete. Used by the Videos page and
/// a section's page.
class MaterialList extends StatelessWidget {
  const MaterialList(
      {super.key, required this.materials, required this.onChanged});

  final List<TeachingMaterial> materials;
  final Future<void> Function() onChanged;

  Future<void> _edit(BuildContext context, TeachingMaterial m) async {
    final saved = await showFormSheet<bool>(
      context,
      title: 'Edit material',
      builder: (_) => _EditMaterialForm(material: m),
    );
    if (saved == true) await onChanged();
  }

  Future<void> _delete(BuildContext context, TeachingMaterial m) async {
    final ok = await confirmDialog(
      context,
      title: 'Delete "${m.title}"?',
      message: m.isUpload
          ? 'The uploaded file will be deleted too.'
          : 'Students will no longer see this link.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    try {
      await ApiService.instance.deleteMaterial(m.id);
      if (context.mounted) {
        showToast(context, 'Material deleted', kind: ToastKind.success);
      }
    } catch (e) {
      if (context.mounted) {
        showToast(context, friendlyError(e), kind: ToastKind.error);
      }
    }
    await onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    return Column(
      children: [
        for (var i = 0; i < materials.length; i++) ...[
          if (i > 0) const Divider(),
          FadeSlideIn(
            delay: AppMotion.delayFor(i),
            offset: 8,
            child: _MaterialRow(
              material: materials[i],
              canManage: user != null &&
                  (user.isAdmin || materials[i].uploadedBy == user.id),
              onEdit: () => _edit(context, materials[i]),
              onDelete: () => _delete(context, materials[i]),
            ),
          ),
        ],
      ],
    );
  }
}

class _MaterialRow extends StatelessWidget {
  const _MaterialRow({
    required this.material,
    required this.canManage,
    required this.onEdit,
    required this.onDelete,
  });

  final TeachingMaterial material;
  final bool canManage;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final m = material;
    final meta = [
      if (m.uploadedByName.isNotEmpty) m.uploadedByName,
      if (m.createdAt != null) dayMonth(m.createdAt!),
      if (m.sizeBytes != null) formatBytes(m.sizeBytes!),
    ].join(' · ');
    return Padding(
      key: Key('material-${m.id}'),
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconBadge(
            icon: m.isVideo
                ? Icons.play_circle_outline_rounded
                : Icons.description_outlined,
            tone: m.isVideo ? Tone.info : Tone.neutral,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(m.title,
                    style: context.text.titleSmall,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis),
                if (m.description.isNotEmpty)
                  Text(m.description,
                      style: context.text.bodySmall,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis),
                const SizedBox(height: AppSpacing.xxs),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xxs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    StatusBadge(
                      label: m.isUpload ? 'Upload' : 'Link',
                      tone: m.isUpload ? Tone.success : Tone.neutral,
                      icon: m.isUpload
                          ? Icons.cloud_done_outlined
                          : Icons.link_rounded,
                    ),
                    if (meta.isNotEmpty)
                      Text(meta, style: context.text.bodySmall),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            key: Key('material-open-${m.id}'),
            tooltip: m.isVideo ? 'Play' : 'Open',
            icon: Icon(m.isVideo
                ? Icons.play_arrow_rounded
                : Icons.open_in_new_rounded),
            onPressed: () => openMaterial(context, m),
          ),
          if (canManage)
            PopupMenuButton<String>(
              key: Key('material-menu-${m.id}'),
              tooltip: 'Actions',
              onSelected: (v) => v == 'edit' ? onEdit() : onDelete(),
              itemBuilder: (_) => const [
                PopupMenuItem(
                    key: Key('material-action-edit'),
                    value: 'edit',
                    child: Text('Edit')),
                PopupMenuItem(
                    key: Key('material-action-delete'),
                    value: 'delete',
                    child: Text('Delete')),
              ],
            ),
        ],
      ),
    );
  }
}

class _EditMaterialForm extends StatefulWidget {
  const _EditMaterialForm({required this.material});

  final TeachingMaterial material;

  @override
  State<_EditMaterialForm> createState() => _EditMaterialFormState();
}

class _EditMaterialFormState extends State<_EditMaterialForm> {
  final _formKey = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.material.title);
  late final _description =
      TextEditingController(text: widget.material.description);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ApiService.instance.updateMaterial(widget.material.id,
          title: _title.text.trim(), description: _description.text.trim());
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
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error != null) ...[
            FormErrorBanner(message: _error!),
            const SizedBox(height: AppSpacing.md),
          ],
          TextFormField(
            key: const Key('material-edit-title'),
            controller: _title,
            decoration: const InputDecoration(labelText: 'Title'),
            validator: _validTitle,
          ),
          const SizedBox(height: AppSpacing.md),
          TextFormField(
            key: const Key('material-edit-description'),
            controller: _description,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(labelText: 'Description'),
          ),
          const SizedBox(height: AppSpacing.lg),
          Align(
            alignment: Alignment.centerRight,
            child: BusyButton(
              key: const Key('material-edit-save'),
              label: 'Save',
              busy: _busy,
              onPressed: _save,
            ),
          ),
        ],
      ),
    );
  }
}

String? _validTitle(String? v) {
  final t = v?.trim() ?? '';
  if (t.isEmpty) return 'Enter a title';
  if (t.length > 200) return 'Keep it under 200 characters';
  return null;
}

/// Opens the "Add material" form (Link / Upload). Returns true when saved.
Future<bool?> showAddMaterialSheet(
  BuildContext context, {
  required List<MaterialTarget> targets,
  required UploadConfig uploads,
  MaterialTarget? initial,
}) =>
    showFormSheet<bool>(
      context,
      title: 'Add material',
      builder: (_) =>
          AddMaterialForm(targets: targets, uploads: uploads, initial: initial),
    );

enum _Mode { link, upload }

class AddMaterialForm extends StatefulWidget {
  const AddMaterialForm({
    super.key,
    required this.targets,
    required this.uploads,
    this.initial,
  });

  final List<MaterialTarget> targets;
  final UploadConfig uploads;
  final MaterialTarget? initial;

  @override
  State<AddMaterialForm> createState() => _AddMaterialFormState();
}

class _AddMaterialFormState extends State<AddMaterialForm> {
  final _formKey = GlobalKey<FormState>();
  final _url = TextEditingController();
  final _title = TextEditingController();
  final _description = TextEditingController();
  _Mode _mode = _Mode.link;
  late MaterialTarget? _target = widget.targets.contains(widget.initial)
      ? widget.initial
      : widget.targets.firstOrNull;
  String _kind = 'video';
  bool _kindTouched = false;
  PlatformFile? _file;
  int? _fileSize;
  double? _progress;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _url.addListener(() {
      if (_kindTouched) return;
      final kind = looksLikeVideo(_url.text) ? 'video' : 'file';
      if (kind != _kind && _url.text.trim().isNotEmpty) {
        setState(() => _kind = kind);
      }
    });
  }

  @override
  void dispose() {
    _url.dispose();
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  String get _uploadsOffReason => ApiService.instance.isOffline
      ? 'Uploading files needs the online server. Share a link instead.'
      : 'File uploads are not set up on this server. Share a link instead.';

  Future<void> _pick() async {
    try {
      final file = await FilePicker.pickFile();
      if (file == null) return;
      final size = file.lengthSync() ?? await file.length() ?? 0;
      setState(() {
        _file = file;
        _fileSize = size;
        _error = null;
        if (_title.text.trim().isEmpty) {
          final dot = file.name.lastIndexOf('.');
          _title.text = dot > 0 ? file.name.substring(0, dot) : file.name;
        }
      });
    } catch (e) {
      setState(() => _error = friendlyError(e));
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate() || _target == null) return;
    final target = _target!;
    final api = ApiService.instance;
    if (_mode == _Mode.upload) {
      if (_file == null) {
        setState(() => _error = 'Choose a file to upload.');
        return;
      }
      final max = widget.uploads.maxBytes;
      if (max > 0 && (_fileSize ?? 0) > max) {
        setState(() => _error =
            'That file is ${formatBytes(_fileSize!)}; the limit is ${formatBytes(max)}.');
        return;
      }
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_mode == _Mode.link) {
        await api.createMaterial(
          title: _title.text.trim(),
          description: _description.text.trim(),
          kind: _kind,
          source: 'link',
          url: _url.text.trim(),
          courseId: target.courseId,
          sectionId: target.sectionId,
        );
      } else {
        final file = _file!;
        final size = _fileSize ?? 0;
        final type = contentTypeFor(file.name);
        final ticket = await api.requestUpload(
          fileName: file.name,
          contentType: type,
          sizeBytes: size,
          courseId: target.courseId,
          sectionId: target.sectionId,
        );
        final url = await api.putUpload(
          ticket,
          file.readAsByteStream(),
          length: size,
          onProgress: (p) {
            if (mounted) setState(() => _progress = p);
          },
        );
        await api.createMaterial(
          title: _title.text.trim(),
          description: _description.text.trim(),
          kind: type.startsWith('video/') ? 'video' : 'file',
          source: 'upload',
          url: url,
          fileName: file.name,
          contentType: type,
          sizeBytes: size,
          courseId: target.courseId,
          sectionId: target.sectionId,
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = null;
          _error = friendlyError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final uploadsOn = widget.uploads.enabled;
    final link = _mode == _Mode.link;
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<_Mode>(
            key: const Key('material-mode'),
            segments: [
              const ButtonSegment(
                value: _Mode.link,
                icon: Icon(Icons.link_rounded, size: 18),
                label: Text('Link', key: Key('material-mode-link')),
              ),
              ButtonSegment(
                value: _Mode.upload,
                enabled: uploadsOn,
                icon: const Icon(Icons.upload_file_rounded, size: 18),
                label: const Text('Upload', key: Key('material-mode-upload')),
              ),
            ],
            selected: {_mode},
            onSelectionChanged: _busy
                ? null
                : (v) => setState(() {
                      _mode = v.first;
                      _error = null;
                    }),
          ),
          if (!uploadsOn) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(_uploadsOffReason,
                key: const Key('material-upload-disabled'),
                style: context.text.bodySmall),
          ],
          const SizedBox(height: AppSpacing.md),
          if (_error != null) ...[
            FormErrorBanner(key: const Key('material-error'), message: _error!),
            const SizedBox(height: AppSpacing.md),
          ],
          DropdownButtonFormField<MaterialTarget>(
            key: const Key('material-target'),
            initialValue: _target,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Share with'),
            items: [
              for (final t in widget.targets)
                DropdownMenuItem(
                    value: t,
                    child: Text(t.label, overflow: TextOverflow.ellipsis)),
            ],
            validator: (v) => v == null ? 'Choose a course or section' : null,
            onChanged: _busy ? null : (v) => setState(() => _target = v),
          ),
          const SizedBox(height: AppSpacing.md),
          if (link) ...[
            TextFormField(
              key: const Key('material-url'),
              controller: _url,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'Link',
                hintText: 'https://youtube.com/… or a Drive link',
              ),
              validator: (v) {
                final uri = Uri.tryParse(v?.trim() ?? '');
                final ok = uri != null &&
                    (uri.scheme == 'http' || uri.scheme == 'https') &&
                    uri.host.isNotEmpty;
                return ok ? null : 'Enter a link starting with https://';
              },
            ),
            const SizedBox(height: AppSpacing.md),
          ] else ...[
            OutlinedButton.icon(
              key: const Key('material-pick'),
              onPressed: _busy ? null : _pick,
              icon: const Icon(Icons.attach_file_rounded, size: 18),
              label: Text(_file == null ? 'Choose a file' : 'Choose another'),
            ),
            if (_file != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                '${_file!.name} · ${formatBytes(_fileSize ?? 0)}',
                key: const Key('material-file'),
                style: context.text.bodyMedium,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            if (widget.uploads.maxBytes > 0) ...[
              const SizedBox(height: AppSpacing.xxs),
              Text('Up to ${formatBytes(widget.uploads.maxBytes)}',
                  style: context.text.bodySmall),
            ],
            const SizedBox(height: AppSpacing.md),
          ],
          TextFormField(
            key: const Key('material-title'),
            controller: _title,
            decoration: const InputDecoration(labelText: 'Title'),
            validator: _validTitle,
          ),
          const SizedBox(height: AppSpacing.md),
          TextFormField(
            key: const Key('material-description'),
            controller: _description,
            minLines: 2,
            maxLines: 4,
            decoration:
                const InputDecoration(labelText: 'Description (optional)'),
          ),
          if (link) ...[
            const SizedBox(height: AppSpacing.md),
            // Re-keyed so a kind guessed from the link shows up.
            KeyedSubtree(
              key: ValueKey('kind-$_kind'),
              child: DropdownButtonFormField<String>(
                key: const Key('material-kind'),
                initialValue: _kind,
                decoration: const InputDecoration(labelText: 'Type'),
                items: const [
                  DropdownMenuItem(value: 'video', child: Text('Video')),
                  DropdownMenuItem(value: 'file', child: Text('File')),
                ],
                onChanged: (v) => setState(() {
                  _kind = v ?? _kind;
                  _kindTouched = true;
                }),
              ),
            ),
          ],
          if (_progress != null) ...[
            const SizedBox(height: AppSpacing.md),
            ProgressBar(key: const Key('material-progress'), value: _progress!),
            const SizedBox(height: AppSpacing.xxs),
            Text('Uploading… ${(_progress! * 100).round()}%',
                style: context.text.bodySmall),
          ],
          const SizedBox(height: AppSpacing.lg),
          Align(
            alignment: Alignment.centerRight,
            child: BusyButton(
              key: const Key('material-save'),
              label: link ? 'Add link' : 'Upload',
              busy: _busy,
              onPressed: widget.targets.isEmpty ? null : _save,
            ),
          ),
        ],
      ),
    );
  }
}
