import 'package:flutter/widgets.dart';

/// Disposes controllers after outgoing Material routes and editor transitions
/// have detached their TextFields. A short frame drain is deterministic in
/// widget tests and avoids disposing listenables still held by transitions.
void disposeWriterResourcesAfterTransition(
  VoidCallback dispose, {
  int frames = 48,
}) {
  var remaining = frames.clamp(1, 120);
  void scheduleNext() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      remaining--;
      if (remaining > 0) {
        scheduleNext();
      } else {
        dispose();
      }
    });
    WidgetsBinding.instance.scheduleFrame();
  }
  scheduleNext();
}
