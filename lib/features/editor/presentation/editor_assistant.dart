part of 'editor_page.dart';

extension _EditorAssistant on _EditorPageState {
  AiEditorContext _readAiContext() => AiEditorContext(
      projectId: _projectId,
      revision: _revision,
      state: _timeline,
      selectedClipId: _selectedId,
      canUndo: _history.canUndo,
      busy: _busy || _gestureBefore != null || _leaving);

  void _applyAiPlan(AiEditPlan plan, AiEditorContext captured) {
    final current = _readAiContext();
    if (!mounted || current.busy || !captured.matches(current)) {
      throw StateError('Project changed. Generate a fresh proposal.');
    }
    final next = plan.preview(captured);
    if (plan.edits.isNotEmpty) {
      _edit(() => next);
    } else if (plan.seek != null) {
      _seek(plan.seek!);
    }
    if (plan.export) {
      final id = 'panel_export_${DateTime.now().microsecondsSinceEpoch}';
      _automationJob = {'jobId': id, 'status': 'running'};
      unawaited(_render(automationJob: id));
    }
  }

  Future<void> _openAiAssistant() async {
    if (_busy || _leaving) return;
    _pause();
    _assistant.refresh();
    await showAiAssistantPanel(context, _assistant, _visuals);
  }
}
