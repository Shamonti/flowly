/// Parses a step duration typed as `m:ss` (or bare seconds) into seconds.
/// Returns null for anything invalid, zero, or with a seconds part >= 60.
int? parseDurationInput(String raw) {
  final text = raw.trim();
  final match = RegExp(r'^(\d{1,3})(?::(\d{1,2}))?$').firstMatch(text);
  if (match == null) return null;
  final first = int.parse(match.group(1)!);
  final secondsPart = match.group(2);
  final total = secondsPart == null
      ? first
      : (int.parse(secondsPart) >= 60
            ? -1
            : first * 60 + int.parse(secondsPart));
  return total > 0 ? total : null;
}

/// Formats seconds as `m:ss`.
String formatDurationInput(int secs) =>
    '${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}';
