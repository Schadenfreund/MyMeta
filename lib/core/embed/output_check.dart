import 'dart:io';

import '../app_log.dart';
import '../media_probe.dart';
import 'embed_models.dart';

/// Verifies a freshly written output file before it replaces the original.
class OutputCheck {
  OutputCheck._();

  /// Returns `null` when [output] is safe to swap in, otherwise the reason.
  ///
  /// With ffprobe: every video/audio/subtitle/font stream of [before] must
  /// still be there, attachment types must be unchanged and the duration must
  /// match. [expectedImages] (when given) checks the cover count.
  ///
  /// Without ffprobe (only allowed for AtomicParsley, which never drops
  /// streams by design) a size sanity check is used.
  static Future<String?> problem({
    required ToolSet tools,
    required String original,
    required String output,
    required MediaInfo? before,
    int? expectedImages,
    bool allowDataLoss = false,
  }) async {
    final out = File(output);
    if (!out.existsSync()) return 'output file was not created';
    final outSize = out.lengthSync();
    if (outSize == 0) return 'output file is empty';

    if (before == null || tools.ffprobe == null) {
      final origSize = File(original).lengthSync();
      // Metadata/cover changes are tiny compared with the media itself.
      if (outSize < origSize * 0.9) {
        return 'output is much smaller than the original '
            '(${_mb(origSize)} → ${_mb(outSize)})';
      }
      return null;
    }

    final after = await MediaProbe.probe(tools.ffprobe!, output);
    if (after == null) return 'output file cannot be read by ffprobe';
    AppLog.info('streams before: ${before.describe()}');
    AppLog.info('streams after:  ${after.describe()}');

    final loss = before.lossIn(after, allowDataLoss: allowDataLoss);
    if (loss != null) return 'streams would be lost ($loss)';
    if (expectedImages != null && after.images != expectedImages) {
      return 'expected $expectedImages cover image(s), found ${after.images}';
    }
    return null;
  }

  static String _mb(int bytes) => '${(bytes / 1048576).toStringAsFixed(1)} MB';
}
