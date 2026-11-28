import 'package:flutter/foundation.dart';
import '../data/ai_planner_service.dart';
import '../domain/ai_edit_plan.dart';

class AiAssistantController extends ChangeNotifier {
  AiAssistantController(
      {required this.planner,
      required this.readContext,
      required this.apply,
      required this.undo,
      required this.readExport,
      required this.cancelExport});
  final AiPlanner planner;
  final AiEditorContext Function() readContext;
  final void Function(AiEditPlan, AiEditorContext) apply;
  final VoidCallback undo;
  final Map<String, dynamic>? Function() readExport;
  final Future<void> Function() cancelExport;
  void refresh() {
    if (!_disposed) notifyListeners();
  }

  AiBackendConnection? connection;
  final List<Map<String, String>> messages = [];
  AiEditPlan? pending;
  AiEditorContext? pendingContext;
  String? error;
  bool thinking = false;
  bool _disposed = false;
  int _generation = 0;
  void configure(AiBackendConnection value) {
    cancel();
    connection = value;
    pending = null;
    pendingContext = null;
    error = null;
    notifyListeners();
  }

  void disconnect() {
    cancel();
    connection = null;
    pending = null;
    pendingContext = null;
    notifyListeners();
  }

  Future<void> send(String prompt) async {
    if (thinking || _disposed) return;
    final config = connection;
    if (config == null) {
      error = 'Connect your AI backend first.';
      notifyListeners();
      return;
    }
    final context = readContext();
    if (context.busy) {
      error = 'Wait for the current editor operation to finish.';
      notifyListeners();
      return;
    }
    if (prompt.trim().isEmpty || prompt.length > 2000) {
      error = 'Write a prompt of 1–2000 characters.';
      notifyListeners();
      return;
    }
    final history = messages
        .skip(messages.length > 8 ? messages.length - 8 : 0)
        .map((m) => Map<String, String>.from(m))
        .toList();
    messages.add({'role': 'user', 'text': prompt.trim()});
    while (messages.length > 40) {
      messages.removeAt(0);
    }
    pending = null;
    pendingContext = null;
    error = null;
    thinking = true;
    final generation = ++_generation;
    notifyListeners();
    try {
      final plan = await planner.propose(
          connection: config,
          prompt: prompt.trim(),
          context: context,
          history: history);
      if (_disposed || generation != _generation) return;
      if (!context.matches(readContext())) {
        throw StateError(
            'The project changed while AI was thinking. Send the request again.');
      }
      plan.preview(context);
      messages.add({'role': 'assistant', 'text': plan.message});
      if (plan.hasActions) {
        pending = plan;
        pendingContext = context;
      }
    } catch (e) {
      if (!_disposed && generation == _generation) error = '$e';
    } finally {
      if (!_disposed && generation == _generation) {
        thinking = false;
        notifyListeners();
      }
    }
  }

  void applyPending() {
    final plan = pending;
    final context = pendingContext;
    if (plan == null || context == null) return;
    try {
      if (!context.matches(readContext()) || readContext().busy) {
        throw StateError(
            'The project changed. Generate a fresh plan before applying.');
      }
      plan.preview(context);
      apply(plan, context);
      pending = null;
      pendingContext = null;
      error = null;
      messages.add({
        'role': 'assistant',
        'text': plan.export
            ? 'Changes approved. Export started; progress appears in the editor.'
            : 'Applied. You can undo these edits.'
      });
    } catch (e) {
      error = '$e';
    }
    notifyListeners();
  }

  void discard() {
    pending = null;
    pendingContext = null;
    error = null;
    notifyListeners();
  }

  void undoLast() {
    try {
      undo();
      pending = null;
      pendingContext = null;
      error = null;
      messages.add(
          {'role': 'assistant', 'text': 'Undid the latest editor operation.'});
    } catch (e) {
      error = '$e';
    }
    notifyListeners();
  }

  void cancel() {
    _generation++;
    planner.cancel();
    thinking = false;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    planner.cancel();
    super.dispose();
  }
}
