/// Stores and relocates UTF-16 document ranges using surrounding text context.
class WriterTextAnchor {
  const WriterTextAnchor._();

  static int _safeBoundary(String text, int offset, {required bool forward}) {
    var value = offset.clamp(0, text.length).toInt();
    if (value > 0 &&
        value < text.length &&
        text.codeUnitAt(value - 1) >= 0xD800 &&
        text.codeUnitAt(value - 1) <= 0xDBFF &&
        text.codeUnitAt(value) >= 0xDC00 &&
        text.codeUnitAt(value) <= 0xDFFF) {
      value += forward ? 1 : -1;
    }
    return value;
  }

  static Map<String, dynamic> capture(
    String text, {
    required int start,
    required int end,
    int contextLength = 32,
    int maxSelectedLength = 2048,
  }) {
    if (contextLength < 0 || contextLength > 256) {
      throw ArgumentError.value(contextLength, 'contextLength');
    }
    if (maxSelectedLength < 0 || maxSelectedLength > 10000) {
      throw ArgumentError.value(maxSelectedLength, 'maxSelectedLength');
    }
    var safeStart = _safeBoundary(text, start, forward: false);
    var safeEnd = _safeBoundary(text, end, forward: true);
    if (safeEnd < safeStart) {
      final swap = safeStart;
      safeStart = safeEnd;
      safeEnd = swap;
    }
    final prefixStart = _safeBoundary(
      text,
      (safeStart - contextLength).clamp(0, text.length).toInt(),
      forward: false,
    );
    final suffixEnd = _safeBoundary(
      text,
      (safeEnd + contextLength).clamp(0, text.length).toInt(),
      forward: true,
    );
    final selectedExcerptEnd = _safeBoundary(
      text,
      safeStart + (safeEnd - safeStart).clamp(0, maxSelectedLength).toInt(),
      forward: false,
    );
    return <String, dynamic>{
      'startOffset': safeStart,
      'endOffset': safeEnd,
      'selectedText': text.substring(
        safeStart,
        selectedExcerptEnd,
      ),
      'selectedLength': safeEnd - safeStart,
      'anchorPrefix': text.substring(prefixStart, safeStart),
      'anchorSuffix': text.substring(safeEnd, suffixEnd),
    };
  }

  static int resolve(
    String text, {
    required int storedOffset,
    String selectedText = '',
    String prefix = '',
    String suffix = '',
    int? selectedLength,
  }) {
    final maximum = text.length;
    final preferred = storedOffset.clamp(0, maximum).toInt();
    var bestOffset = preferred;
    var bestScore = -1;
    var bestDistance = 1 << 62;

    void consider(int candidate, int prefixScore, int suffixScore) {
      final bounded = candidate.clamp(0, maximum).toInt();
      final score = prefixScore + suffixScore;
      final distance = (bounded - preferred).abs();
      if (score > bestScore ||
          (score == bestScore && distance < bestDistance)) {
        bestOffset = bounded;
        bestScore = score;
        bestDistance = distance;
      }
    }

    int matchingPrefixSuffix(String expected, String actual) {
      final limit = expected.length < actual.length
          ? expected.length
          : actual.length;
      for (var length = limit; length > 0; length--) {
        if (expected.substring(expected.length - length) ==
            actual.substring(actual.length - length)) {
          return length;
        }
      }
      return 0;
    }

    int matchingSuffixPrefix(String expected, String actual) {
      final limit = expected.length < actual.length
          ? expected.length
          : actual.length;
      for (var length = limit; length > 0; length--) {
        if (expected.substring(0, length) == actual.substring(0, length)) {
          return length;
        }
      }
      return 0;
    }

    if (selectedText.isNotEmpty) {
      final rangeLength = selectedLength ?? selectedText.length;
      final visited = <int>{};
      var foundAny = false;

      void considerOccurrence(int found) {
        if (rangeLength < selectedText.length ||
            found < 0 ||
            found + rangeLength > text.length ||
            !visited.add(found)) {
          return;
        }
        foundAny = true;
        final beforeStart = (found - prefix.length).clamp(0, found).toInt();
        final afterStart = found + rangeLength;
        final afterEnd = (afterStart + suffix.length)
            .clamp(afterStart, text.length)
            .toInt();
        final before = text.substring(beforeStart, found);
        final after = text.substring(afterStart, afterEnd);
        consider(
          found,
          matchingPrefixSuffix(prefix, before),
          matchingSuffixPrefix(suffix, after),
        );
      }

      // Search around the old location first so common short selections do
      // not force a scan of the whole document on every comment navigation.
      var searchFrom = preferred;
      var forwardCandidates = 0;
      while (searchFrom <= text.length - selectedText.length &&
          forwardCandidates < 2048) {
        final found = text.indexOf(selectedText, searchFrom);
        if (found < 0) break;
        considerOccurrence(found);
        forwardCandidates++;
        searchFrom = found + 1;
      }

      var backwardFrom = preferred;
      var backwardCandidates = 0;
      while (backwardFrom >= 0 && backwardCandidates < 2048) {
        final found = text.lastIndexOf(selectedText, backwardFrom);
        if (found < 0) break;
        considerOccurrence(found);
        backwardCandidates++;
        backwardFrom = found - 1;
      }

      // If a large insertion moved the range far from its old offset, the
      // saved left context can still locate it directly.
      if (prefix.isNotEmpty) {
        searchFrom = 0;
        var contextCandidates = 0;
        while (searchFrom <= text.length - prefix.length &&
            contextCandidates < 4096) {
          final found = text.indexOf(prefix, searchFrom);
          if (found < 0) break;
          final candidate = found + prefix.length;
          if (candidate <= text.length - selectedText.length &&
              text.startsWith(selectedText, candidate)) {
            considerOccurrence(candidate);
          }
          contextCandidates++;
          searchFrom = found + 1;
        }
      }
      if (suffix.isNotEmpty) {
        searchFrom = 0;
        var contextCandidates = 0;
        while (searchFrom <= text.length - suffix.length &&
            contextCandidates < 4096) {
          final found = text.indexOf(suffix, searchFrom);
          if (found < 0) break;
          final candidate = found - rangeLength;
          if (candidate >= 0 &&
              candidate <= text.length - selectedText.length &&
              text.startsWith(selectedText, candidate)) {
            considerOccurrence(candidate);
          }
          contextCandidates++;
          searchFrom = found + 1;
        }
      }
      if (foundAny) return bestOffset;
    } else {
      if (prefix.isNotEmpty) {
        var searchFrom = 0;
        var candidates = 0;
        while (searchFrom <= text.length - prefix.length &&
            candidates < 4096) {
          final found = text.indexOf(prefix, searchFrom);
          if (found < 0) break;
          final candidate = found + prefix.length;
          final afterEnd = (candidate + suffix.length)
              .clamp(candidate, text.length)
              .toInt();
          final after = text.substring(candidate, afterEnd);
          consider(
            candidate,
            prefix.length,
            matchingSuffixPrefix(suffix, after),
          );
          candidates++;
          searchFrom = found + 1;
        }
      }
      if (suffix.isNotEmpty) {
        var searchFrom = 0;
        var candidates = 0;
        while (searchFrom <= text.length - suffix.length &&
            candidates < 4096) {
          final found = text.indexOf(suffix, searchFrom);
          if (found < 0) break;
          final beforeStart = (found - prefix.length).clamp(0, found).toInt();
          final before = text.substring(beforeStart, found);
          consider(
            found,
            matchingPrefixSuffix(prefix, before),
            suffix.length,
          );
          candidates++;
          searchFrom = found + 1;
        }
      }
    }
    return bestOffset;
  }
}
