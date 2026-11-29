/// Teaching materials (videos and files) for a course or a section, and the
/// upload ticket / config used for real uploads. Matches `@edtech/shared`.
library;

import 'package:edtech_app/formats.dart';

int? _intOrNull(Object? value) => (value as num?)?.toInt();

class TeachingMaterial {
  const TeachingMaterial({
    required this.id,
    required this.title,
    required this.description,
    required this.kind,
    required this.source,
    required this.url,
    required this.uploadedBy,
    required this.uploadedByName,
    this.fileName,
    this.contentType,
    this.sizeBytes,
    this.courseId,
    this.sectionId,
    this.createdAt,
  });

  final String id;
  final String title;
  final String description;

  /// `video` or `file`.
  final String kind;

  /// `link` or `upload`.
  final String source;
  final String url;
  final String? fileName;
  final String? contentType;
  final int? sizeBytes;
  final String? courseId;
  final String? sectionId;
  final String uploadedBy;
  final String uploadedByName;
  final DateTime? createdAt;

  bool get isVideo => kind == 'video';
  bool get isUpload => source == 'upload';

  factory TeachingMaterial.fromJson(Map<String, dynamic> json) =>
      TeachingMaterial(
        id: json['id'] as String,
        title: json['title'] as String? ?? '',
        description: json['description'] as String? ?? '',
        kind: json['kind'] as String? ?? 'file',
        source: json['source'] as String? ?? 'link',
        url: json['url'] as String? ?? '',
        fileName: json['fileName'] as String?,
        contentType: json['contentType'] as String?,
        sizeBytes: _intOrNull(json['sizeBytes']),
        courseId: json['courseId'] as String?,
        sectionId: json['sectionId'] as String?,
        uploadedBy: json['uploadedBy'] as String? ?? '',
        uploadedByName: json['uploadedByName'] as String? ?? '',
        createdAt: parseServerTime(json['createdAt']),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'title': title,
        'description': description,
        'kind': kind,
        'source': source,
        'url': url,
        'fileName': fileName,
        'contentType': contentType,
        'sizeBytes': sizeBytes,
        'courseId': courseId,
        'sectionId': sectionId,
        'uploadedBy': uploadedBy,
        'uploadedByName': uploadedByName,
        'createdAt': createdAt?.toUtc().toIso8601String(),
      };
}

/// Response of `POST /materials/uploads`: where and how to PUT the bytes.
class UploadTicket {
  const UploadTicket({
    required this.uploadUrl,
    required this.method,
    required this.headers,
    required this.pathname,
    required this.maxBytes,
  });

  final String uploadUrl;
  final String method;
  final Map<String, String> headers;
  final String pathname;
  final int maxBytes;

  factory UploadTicket.fromJson(Map<String, dynamic> json) => UploadTicket(
        uploadUrl: json['uploadUrl'] as String,
        method: json['method'] as String? ?? 'PUT',
        headers: {
          for (final e
              in (json['headers'] as Map<String, dynamic>? ?? const {}).entries)
            e.key: e.value.toString(),
        },
        pathname: json['pathname'] as String? ?? '',
        maxBytes: _intOrNull(json['maxBytes']) ?? 0,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'uploadUrl': uploadUrl,
        'method': method,
        'headers': headers,
        'pathname': pathname,
        'maxBytes': maxBytes,
      };
}

/// `GET /materials/uploads/config`.
class UploadConfig {
  const UploadConfig({required this.enabled, required this.maxBytes});

  static const disabled = UploadConfig(enabled: false, maxBytes: 0);

  final bool enabled;
  final int maxBytes;

  factory UploadConfig.fromJson(Map<String, dynamic> json) => UploadConfig(
        enabled: json['enabled'] as bool? ?? false,
        maxBytes: _intOrNull(json['maxBytes']) ?? 0,
      );
}

/// "1.2 MB", "640 KB", "12 B".
String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
}

/// Best-effort MIME type from a file name (the picker does not always know).
String contentTypeFor(String fileName) {
  final dot = fileName.lastIndexOf('.');
  final ext = dot < 0 ? '' : fileName.substring(dot + 1).toLowerCase();
  return const {
        'mp4': 'video/mp4',
        'm4v': 'video/mp4',
        'mov': 'video/quicktime',
        'webm': 'video/webm',
        'mkv': 'video/x-matroska',
        'avi': 'video/x-msvideo',
        'mp3': 'audio/mpeg',
        'pdf': 'application/pdf',
        'png': 'image/png',
        'jpg': 'image/jpeg',
        'jpeg': 'image/jpeg',
        'gif': 'image/gif',
        'txt': 'text/plain',
        'csv': 'text/csv',
        'zip': 'application/zip',
        'doc': 'application/msword',
        'docx': 'application/vnd.openxmlformats-officedocument'
            '.wordprocessingml.document',
        'ppt': 'application/vnd.ms-powerpoint',
        'pptx': 'application/vnd.openxmlformats-officedocument'
            '.presentationml.presentation',
        'xls': 'application/vnd.ms-excel',
        'xlsx': 'application/vnd.openxmlformats-officedocument'
            '.spreadsheetml.sheet',
      }[ext] ??
      'application/octet-stream';
}

/// Whether a link most likely points at a video (YouTube, Vimeo, Drive video
/// or a video file).
bool looksLikeVideo(String url) {
  final u = url.toLowerCase();
  return u.contains('youtube.com/') ||
      u.contains('youtu.be/') ||
      u.contains('vimeo.com/') ||
      RegExp(r'\.(mp4|m4v|mov|webm|mkv)(\?|$)').hasMatch(u);
}
