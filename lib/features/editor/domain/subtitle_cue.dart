class SubtitleCue {
  const SubtitleCue(this.start, this.end, this.text);
  final Duration start, end;
  final String text;

  static List<SubtitleCue> parseSrt(String source) {
    if (source.length > 1000000) {
      throw const FormatException('Subtitle file is too large.');
    }
    final blocks = source
        .replaceAll('\r', '')
        .replaceFirst('\uFEFF', '')
        .trim()
        .split(RegExp(r'\n\s*\n'));
    Duration timestamp(String value) {
      final match = RegExp(r'^(\d{2,}):(\d{2}):(\d{2})[,.](\d{3})$')
          .firstMatch(value.trim());
      if (match == null) {
        throw const FormatException('Invalid subtitle timestamp.');
      }
      final minutes = int.parse(match[2]!), seconds = int.parse(match[3]!);
      if (minutes >= 60 || seconds >= 60) {
        throw const FormatException('Invalid subtitle timestamp.');
      }
      return Duration(
          hours: int.parse(match[1]!),
          minutes: minutes,
          seconds: seconds,
          milliseconds: int.parse(match[4]!));
    }

    final cues = <SubtitleCue>[];
    for (final block in blocks) {
      final lines = block.split('\n');
      if (lines.length < 3 || int.tryParse(lines[0].trim()) == null) {
        throw const FormatException('Invalid SRT cue.');
      }
      final times = lines[1].split('-->');
      if (times.length != 2) throw const FormatException('Invalid SRT timing.');
      final start = timestamp(times[0]), end = timestamp(times[1]);
      final text = lines.skip(2).join('\n').trim();
      if (end <= start || text.isEmpty || text.length > 250) {
        throw const FormatException(
            'Each subtitle needs 1–250 characters and a positive duration.');
      }
      cues.add(SubtitleCue(start, end, text));
      if (cues.length > 500) {
        throw const FormatException(
            'Import at most 500 subtitle cues at a time.');
      }
    }
    cues.sort((a, b) => a.start.compareTo(b.start));
    return cues;
  }
}
