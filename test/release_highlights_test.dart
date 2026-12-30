import 'package:flutter_test/flutter_test.dart';
import 'package:mymeta/utils/release_highlights.dart';

void main() {
  test('short notes appear as written', () {
    expect(
        ReleaseHighlights.parse('- Old covers no longer stick.\r\n'
            '- Switch between *Movie* and *Series*\n'
            '- Reads `1x02` and 3.5 GB files. Details follow.'),
        [
          'Old covers no longer stick',
          'Switch between Movie and Series',
          'Reads 1x02 and 3.5 GB files',
        ]);
  });

  test('long notes are cut to headlines from every section', () {
    final notes = [
      'Intro text that is not shown.',
      '**Download:** some file',
      for (final s in ['Covers', 'Search', 'Tools']) ...[
        '### $s',
        for (var i = 1; i <= 5; i++) '- **$s headline $i.** Long details (#12).',
        '- $s plain bullet',
      ],
      '### Known issues',
      '- **Never shown.**',
    ].join('\n');
    expect(ReleaseHighlights.parse(notes), [
      for (final s in ['Covers', 'Search', 'Tools'])
        for (final i in [1, 2]) '$s headline $i',
    ]);
  });

  test('links and issue numbers are removed', () {
    expect(
        ReleaseHighlights.parse('- All genres in [MP4 files](https://x.y) (#18, #20)'),
        ['All genres in MP4 files']);
  });

  test('notes without bullets give nothing', () {
    expect(ReleaseHighlights.parse('Just text.'), isEmpty);
    expect(ReleaseHighlights.parse(''), isEmpty);
  });
}
