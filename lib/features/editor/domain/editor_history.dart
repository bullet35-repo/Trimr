import '../../timeline/domain/timeline_state.dart';

/// Bounded immutable snapshots. A drag gesture is committed as one undo step.
class EditorHistory {
  final List<TimelineState> _undo = [];
  final List<TimelineState> _redo = [];
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;
  Iterable<TimelineState> get retainedStates => [..._undo, ..._redo];
  void record(TimelineState previous) {
    _undo.add(previous);
    if (_undo.length > 100) _undo.removeAt(0);
    _redo.clear();
  }

  TimelineState undo(TimelineState current) {
    if (!canUndo) return current;
    _redo.add(current);
    return _undo.removeLast();
  }

  TimelineState redo(TimelineState current) {
    if (!canRedo) return current;
    _undo.add(current);
    return _redo.removeLast();
  }

  void clear() {
    _undo.clear();
    _redo.clear();
  }
}
