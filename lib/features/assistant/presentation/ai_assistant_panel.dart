import 'package:flutter/material.dart';
import '../data/ai_planner_service.dart';
import 'ai_assistant_controller.dart';
import '../../editor/data/media_visual_service.dart';
import '../../editor/presentation/composition_preview.dart';

Future<void> showAiAssistantPanel(BuildContext context,
    AiAssistantController controller, Map<String, MediaVisuals> visuals) async {
  await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => Padding(
          padding:
              EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
          child: SizedBox(
              height: MediaQuery.sizeOf(context).height * .86,
              child:
                  AiAssistantPanel(controller: controller, visuals: visuals))));
  controller
      .cancel(); // Closing a panel cancels planning, never a user's export.
}

class AiAssistantPanel extends StatefulWidget {
  const AiAssistantPanel(
      {super.key, required this.controller, this.visuals = const {}});
  final AiAssistantController controller;
  final Map<String, MediaVisuals> visuals;
  @override
  State<AiAssistantPanel> createState() => _AiAssistantPanelState();
}

class _AiAssistantPanelState extends State<AiAssistantPanel> {
  final _prompt = TextEditingController();
  final _scroll = ScrollController();
  double? _previewMs;
  bool _before = false;
  int _messageCount = 0;
  Object? _lastPlan;
  AiAssistantController get c => widget.controller;
  @override
  void initState() {
    super.initState();
    c.addListener(_changed);
  }

  void _changed() {
    final changed =
        c.messages.length != _messageCount || c.pending != _lastPlan;
    _messageCount = c.messages.length;
    _lastPlan = c.pending;
    if (!changed) return;
    if (c.pending != null) {
      _previewMs = null;
      _before = false;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      }
    });
  }

  @override
  void dispose() {
    c.removeListener(_changed);
    _prompt.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _configure() async {
    final url = TextEditingController(
        text: c.connection?.url.toString() ?? 'http://127.0.0.1:8787');
    final token = TextEditingController(text: c.connection?.token ?? '');
    var provider = c.connection?.provider ?? 'openai';
    String? error;
    final result = await showDialog<AiBackendConnection>(
        context: context,
        builder: (context) => StatefulBuilder(
            builder: (context, update) => AlertDialog(
                  title: const Text('Connect AI backend'),
                  content: SingleChildScrollView(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Text(
                        'Enter your Trimr backend address and access token. Provider API keys stay on the server. These connection details remain in memory for this editor session.'),
                    const SizedBox(height: 16),
                    TextField(
                        controller: url,
                        autocorrect: false,
                        keyboardType: TextInputType.url,
                        decoration:
                            const InputDecoration(labelText: 'Backend URL')),
                    TextField(
                        controller: token,
                        obscureText: true,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: const InputDecoration(
                            labelText: 'Backend access token')),
                    DropdownButtonFormField<String>(
                        initialValue: provider,
                        decoration:
                            const InputDecoration(labelText: 'AI provider'),
                        items: const [
                          DropdownMenuItem(
                              value: 'openai', child: Text('OpenAI')),
                          DropdownMenuItem(
                              value: 'claude', child: Text('Claude'))
                        ],
                        onChanged: (v) => update(() => provider = v!)),
                    if (error != null)
                      Text(error!,
                          style: const TextStyle(color: Colors.redAccent)),
                  ])),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Cancel')),
                    FilledButton(
                        onPressed: () {
                          try {
                            Navigator.pop(
                                context,
                                AiBackendConnection(
                                    url: url.text,
                                    token: token.text.trim(),
                                    provider: provider));
                          } catch (e) {
                            update(() => error = '$e');
                          }
                        },
                        child: const Text('Save connection'))
                  ],
                )));
    // Dialog route animations can still reference its fields.
    await Future<void>.delayed(const Duration(milliseconds: 250));
    url.dispose();
    token.dispose();
    if (mounted && result != null) c.configure(result);
  }

  void _send() {
    if (_prompt.text.trim().isEmpty ||
        c.thinking ||
        c.connection == null ||
        c.readContext().busy) {
      return;
    }
    final text = _prompt.text;
    _prompt.clear();
    setState(() {
      _previewMs = null;
      _before = false;
    });
    c.send(text);
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: c,
      builder: (context, _) {
        final current = c.readContext();
        final plan = c.pending;
        final original = c.pendingContext;
        final job = c.readExport();
        final stale = original != null && !original.matches(current);
        return Column(children: [
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(children: [
                const Icon(Icons.auto_awesome, color: Color(0xff66e2d5)),
                const SizedBox(width: 8),
                const Expanded(
                    child: Text('AI editor',
                        style: TextStyle(
                            fontSize: 20, fontWeight: FontWeight.bold))),
                IconButton(
                    tooltip: 'AI connection settings',
                    onPressed: c.thinking ? null : _configure,
                    icon: const Icon(Icons.settings_outlined)),
                if (c.connection != null)
                  IconButton(
                      tooltip: 'Disconnect AI backend',
                      onPressed: c.disconnect,
                      icon: const Icon(Icons.link_off)),
              ])),
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                  '${c.connection == null ? 'Connect your backend to start' : c.connection!.provider == 'claude' ? 'Claude' : 'OpenAI'} · ${current.selectedClipId == null ? 'Whole timeline' : 'Selected clip'} · ${(current.state.playheadPosition.inMicroseconds / 1000000).toStringAsFixed(2)} s',
                  style: Theme.of(context).textTheme.bodySmall)),
          Expanded(
              child: ListView(
                  controller: _scroll,
                  padding: const EdgeInsets.all(16),
                  children: [
                if (c.messages.isEmpty) ...[
                  const Text('Tell Trimr what to change',
                      style:
                          TextStyle(fontSize: 19, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  const Text(
                      'Try “Split the selected clip at the playhead” or “Fade the first video in over 500 ms.” Review every proposal before applying it.'),
                  const SizedBox(height: 8),
                  const Text(
                      'Prompts and timeline metadata go to your configured AI provider. Video and audio files stay on this device.',
                      style: TextStyle(fontSize: 12, color: Colors.grey)),
                  if (c.connection == null)
                    TextButton.icon(
                        onPressed: _configure,
                        icon: const Icon(Icons.link),
                        label: const Text('Connect AI backend')),
                ],
                for (final message in c.messages)
                  Align(
                      alignment: message['role'] == 'user'
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      child: Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                              color: message['role'] == 'user'
                                  ? const Color(0xff184d4b)
                                  : const Color(0xff26292f),
                              borderRadius: BorderRadius.circular(14)),
                          child: SelectableText(message['text']!))),
                if (c.thinking)
                  Row(children: [
                    const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2)),
                    const SizedBox(width: 12),
                    const Expanded(child: Text('Planning edits…')),
                    TextButton(
                        onPressed: c.cancel,
                        child: const Text('Cancel request'))
                  ]),
                if (c.error != null)
                  Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(c.error!,
                          style: const TextStyle(color: Colors.redAccent))),
                if (plan != null && original != null) ...[
                  const Text('Proposed changes',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  for (final edit in plan.edits)
                    Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text('• ${plan.describeEdit(edit, original)}')),
                  if (plan.seek != null)
                    Text(
                        '• Seek to ${(plan.seek!.inMicroseconds / 1000000).toStringAsFixed(2)} s'),
                  if (plan.export)
                    const Text(
                        '• Start an export using current project settings'),
                  const SizedBox(height: 12),
                  if (plan.edits.isNotEmpty)
                    Builder(builder: (context) {
                      final after = plan.preview(original);
                      final state = _before ? original.state : after;
                      final max = state.duration.inMicroseconds / 1000;
                      final ms = (_previewMs ??
                              after.playheadPosition.inMicroseconds / 1000)
                          .clamp(0.0, max);
                      return Column(children: [
                        SegmentedButton<bool>(
                            segments: const [
                              ButtonSegment(value: true, label: Text('Before')),
                              ButtonSegment(
                                  value: false, label: Text('Proposed'))
                            ],
                            selected: {
                              _before
                            },
                            onSelectionChanged: (v) =>
                                setState(() => _before = v.single)),
                        const SizedBox(height: 8),
                        AspectRatio(
                            aspectRatio: state.aspectRatio,
                            child: CompositionPreview(
                                state: state.seek(Duration(
                                    microseconds: (ms * 1000).round())),
                                visuals: {
                                  for (final clip in state.clips)
                                    if (widget.visuals[clip.id] != null)
                                      clip.id: widget.visuals[clip.id]!
                                    else if (original.state.clips
                                            .where((c) =>
                                                c.filePath == clip.filePath &&
                                                widget.visuals[c.id] != null)
                                            .firstOrNull
                                        case final source?)
                                      clip.id: widget.visuals[source.id]!,
                                },
                                selectedId: null,
                                enabled: false,
                                onSelect: (_) {},
                                onTransform: (_, __) {},
                                onEditStart: () {},
                                onEditEnd: () {})),
                        if (max > 0)
                          Slider(
                              value: ms,
                              max: max,
                              label: '${(ms / 1000).toStringAsFixed(2)} s',
                              onChanged: (v) => setState(() => _previewMs = v)),
                        const Text(
                            'Frame preview. Apply, then play in the editor to review motion.',
                            style: TextStyle(fontSize: 12, color: Colors.grey)),
                      ]);
                    }),
                  if (stale)
                    const Text('Project changed. Generate a fresh proposal.',
                        style: TextStyle(color: Colors.orange)),
                  const SizedBox(height: 12),
                  Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        TextButton(
                            onPressed: c.discard,
                            child: const Text('Cancel changes')),
                        FilledButton(
                            onPressed:
                                stale || current.busy ? null : c.applyPending,
                            child: Text(plan.export
                                ? plan.edits.isEmpty
                                    ? 'Export'
                                    : 'Apply & export'
                                : 'Apply changes'))
                      ]),
                ],
                if (job != null)
                  Card(
                      child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Export · ${job['status']}'),
                                if (job['status'] == 'running') ...[
                                  LinearProgressIndicator(
                                      value: ((job['progress'] as num?)
                                                      ?.toDouble() ??
                                                  0) >
                                              0
                                          ? (job['progress'] as num)
                                              .toDouble()
                                              .clamp(0, 1)
                                          : null),
                                  TextButton(
                                      onPressed: () => c.cancelExport(),
                                      child: const Text('Cancel export')),
                                ],
                                if (job['error'] != null)
                                  Text('${job['error']}',
                                      style: const TextStyle(
                                          color: Colors.redAccent)),
                                if (job['outputPath'] != null)
                                  SelectableText(
                                      'Saved on this device: ${job['outputPath']}'),
                              ]))),
              ])),
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    TextButton.icon(
                        onPressed:
                            current.canUndo && !current.busy && !c.thinking
                                ? c.undoLast
                                : null,
                        icon: const Icon(Icons.undo, size: 18),
                        label: const Text('Undo last edit')),
                    if (current.busy)
                      const Text('Editor busy', style: TextStyle(fontSize: 12)),
                  ])),
          Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(
                    child: TextField(
                        controller: _prompt,
                        maxLength: 2000,
                        minLines: 1,
                        maxLines: 3,
                        enabled: !c.thinking,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _send(),
                        decoration: const InputDecoration(
                            hintText: 'Describe your edit…',
                            counterText: '',
                            border: OutlineInputBorder()))),
                IconButton.filled(
                    tooltip: 'Send edit prompt',
                    onPressed:
                        c.connection != null && !c.thinking && !current.busy
                            ? _send
                            : null,
                    icon: const Icon(Icons.arrow_upward)),
              ])),
        ]);
      });
}
