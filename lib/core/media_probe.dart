import 'dart:convert';

import 'tool_runner.dart';

/// One stream as reported by ffprobe.
class ProbeStream {
  final int index;
  final String codecType; // video, audio, subtitle, attachment, data
  final String? codecName;
  final String? mimeType;
  final String? fileName;
  final bool attachedPic;

  const ProbeStream({
    required this.index,
    required this.codecType,
    this.codecName,
    this.mimeType,
    this.fileName,
    this.attachedPic = false,
  });

  /// Cover art in any form: an MKV image attachment (ffprobe reports these as
  /// `video` streams carrying a `mimetype` tag) or an MP4 `attached_pic`.
  bool get isImage =>
      attachedPic ||
      (mimeType != null && mimeType!.toLowerCase().startsWith('image/'));

  bool get isVideo => codecType == 'video' && !isImage;
  bool get isAudio => codecType == 'audio';
  bool get isSubtitle => codecType == 'subtitle';
  bool get isData => codecType == 'data';

  /// Fonts and any other non-image attachment (MKV).
  bool get isOtherAttachment => codecType == 'attachment' && !isImage;
}

/// Summary of a media file used to prove an operation lost nothing.
class MediaInfo {
  final List<ProbeStream> streams;
  final double? durationSeconds;
  final Map<String, String> formatTags;

  const MediaInfo(this.streams, this.durationSeconds, this.formatTags);

  int get video => streams.where((s) => s.isVideo).length;
  int get audio => streams.where((s) => s.isAudio).length;
  int get subtitle => streams.where((s) => s.isSubtitle).length;
  int get data => streams.where((s) => s.isData).length;
  int get otherAttachments => streams.where((s) => s.isOtherAttachment).length;
  int get images => streams.where((s) => s.isImage).length;
  List<ProbeStream> get imageStreams => streams.where((s) => s.isImage).toList();

  /// Attachment MIME types of non-image attachments, e.g. fonts. Used to catch
  /// FFmpeg relabelling fonts as `image/jpeg`.
  List<String> get otherAttachmentMimes => streams
      .where((s) => s.isOtherAttachment)
      .map((s) => (s.mimeType ?? '').toLowerCase())
      .toList();

  String describe() => 'video=$video audio=$audio sub=$subtitle '
      'fonts/attachments=$otherAttachments images=$images data=$data '
      'duration=${durationSeconds?.toStringAsFixed(1) ?? "?"}s';

  /// Returns `null` when [after] still contains everything this file had
  /// (apart from cover images, which an embed is allowed to replace),
  /// otherwise a human-readable description of what was lost.
  String? lossIn(MediaInfo after, {bool allowDataLoss = false}) {
    final problems = <String>[];
    void check(String name, int before, int now) {
      if (now < before) problems.add('$name $before→$now');
    }

    check('video', video, after.video);
    check('audio', audio, after.audio);
    check('subtitle', subtitle, after.subtitle);
    check('font/attachment', otherAttachments, after.otherAttachments);
    if (!allowDataLoss) check('data', data, after.data);

    final beforeMimes = [...otherAttachmentMimes]..sort();
    final afterMimes = [...after.otherAttachmentMimes]..sort();
    if (problems.isEmpty && beforeMimes.join(',') != afterMimes.join(',')) {
      problems.add('attachment types changed');
    }

    final d0 = durationSeconds, d1 = after.durationSeconds;
    if (d0 != null && d0 > 0) {
      if (d1 == null || d1 < d0 - 1.0) {
        problems.add('duration ${d0.toStringAsFixed(1)}s→'
            '${d1?.toStringAsFixed(1) ?? "?"}s');
      }
    }
    return problems.isEmpty ? null : problems.join(', ');
  }
}

/// Reads stream layout with ffprobe.
class MediaProbe {
  MediaProbe._();

  /// Returns `null` if ffprobe is unavailable or the file can't be read.
  static Future<MediaInfo?> probe(String ffprobePath, String filePath) async {
    final r = await ToolRunner.run(
      ffprobePath,
      [
        '-v', 'error',
        '-print_format', 'json',
        '-show_streams',
        '-show_format',
        filePath,
      ],
      timeout: ToolRunner.probeTimeout,
      logCommand: false,
    );
    if (!r.ok) return null;
    return parse(r.stdout);
  }

  /// Parses ffprobe `-print_format json -show_streams -show_format` output.
  static MediaInfo? parse(String json) {
    try {
      final data = jsonDecode(json) as Map<String, dynamic>;
      final streams = <ProbeStream>[];
      for (final s in (data['streams'] as List? ?? const [])) {
        final m = s as Map<String, dynamic>;
        final tags = _lowerKeys(m['tags']);
        final disposition = (m['disposition'] as Map?) ?? const {};
        streams.add(ProbeStream(
          index: (m['index'] as num?)?.toInt() ?? streams.length,
          codecType: (m['codec_type'] as String?) ?? 'unknown',
          codecName: m['codec_name'] as String?,
          mimeType: tags['mimetype'],
          fileName: tags['filename'],
          attachedPic: (disposition['attached_pic'] as num?) == 1,
        ));
      }
      final format = (data['format'] as Map?) ?? const {};
      final duration = double.tryParse('${format['duration'] ?? ''}');
      return MediaInfo(streams, duration, _lowerKeys(format['tags']));
    } catch (_) {
      return null;
    }
  }

  static Map<String, String> _lowerKeys(Object? tags) {
    if (tags is! Map) return const {};
    return {
      for (final e in tags.entries) '${e.key}'.toLowerCase(): '${e.value}',
    };
  }
}
