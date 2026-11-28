part of 'editor_page.dart';

extension _EditorAutomation on _EditorPageState {
  Map<String, dynamic> _automationSnapshot() => {
        'projectId': _projectId,
        'name': _projectName,
        'revision': _revision,
        'busy': _busy,
        'playing': _playing,
        'canUndo': _history.canUndo,
        'canRedo': _history.canRedo,
        'durationMs': _timeline.duration.inMicroseconds / 1000,
        'playheadMs': _timeline.playheadPosition.inMicroseconds / 1000,
        'canvasWidth': _timeline.canvasWidth,
        'canvasHeight': _timeline.canvasHeight,
        'output': _timeline.output.toJson(),
        'clips': _timeline.clips
            .map((c) => {
                  'id': c.id,
                  'label': c.label,
                  'isAudio': c.isAudio,
                  'isImage': c.isImage,
                  'hasAudio': c.hasAudio,
                  'startMs': c.timelineStart.inMicroseconds / 1000,
                  'durationMs': c.duration.inMicroseconds / 1000,
                  'sourceStartMs': c.sourceStart.inMicroseconds / 1000,
                  'speed': c.speed,
                  'volume': c.volume,
                  'layerIndex': c.layerIndex,
                  'style': c.style.toJson(),
                  'audioFadeInMs': c.audioFadeIn.inMicroseconds / 1000,
                  'audioFadeOutMs': c.audioFadeOut.inMicroseconds / 1000,
                  'keyframes': c.keyframes.map((k) => k.toJson()).toList(),
                })
            .toList(),
      };

  Future<Map<String, dynamic>> _handleAutomationCommand(
      String tool, Map<String, dynamic> args) async {
    if (!mounted || _leaving) throw StateError('Editor is closed.');
    if (tool == 'trimr_get_project') return _automationSnapshot();
    if (tool == 'trimr_get_job') {
      if (_automationJob == null || args['jobId'] != _automationJob!['jobId']) {
        throw ArgumentError('Unknown jobId.');
      }
      return {
        ..._automationJob!,
        if (_automationJob!['status'] == 'running') 'progress': _progress
      };
    }
    if (tool == 'trimr_cancel_job') {
      if (_automationJob == null || args['jobId'] != _automationJob!['jobId']) {
        throw ArgumentError('Unknown jobId.');
      }
      if (_automationJob!['status'] == 'running') await _executor.cancel();
      return {..._automationJob!};
    }
    if (_busy || _gestureBefore != null) {
      throw StateError('Editor is busy. Wait and read the project again.');
    }
    if (args['projectId'] != _projectId ||
        args['expectedRevision'] != _revision) {
      throw StateError(
          'Project or revision changed. Read trimr_get_project before retrying.');
    }
    switch (tool) {
      case 'trimr_apply_edits':
        final edits = args['edits'];
        if (edits is! List) throw ArgumentError('edits must be an array.');
        final next = TimelineEditBatch.apply(_timeline, edits);
        _edit(() => next);
        _updateUI(() =>
            _status = 'AI applied ${edits.length} edit(s) · Undo available');
      case 'trimr_undo':
        if (!_history.canUndo) throw StateError('Nothing to undo.');
        _undo();
      case 'trimr_redo':
        if (!_history.canRedo) throw StateError('Nothing to redo.');
        _undo(redo: true);
      case 'trimr_seek':
        final position = TimelineEditBatch.time(args['positionMs']);
        if (position > _timeline.duration) {
          throw ArgumentError('Seek must be within the timeline.');
        }
        _seek(position);
      case 'trimr_export':
        if (_timeline.clips.isEmpty) {
          throw StateError('Import media before exporting.');
        }
        final id = 'ai_export_${DateTime.now().microsecondsSinceEpoch}';
        _automationJob = {'jobId': id, 'status': 'running'};
        unawaited(_render(automationJob: id));
        return {..._automationJob!};
      default:
        throw ArgumentError('Unknown Trimr tool.');
    }
    return _automationSnapshot();
  }

  Future<void> _showAutomationConnection() async {
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
          builder: (context, update) => SafeArea(
                  child: SingleChildScrollView(
                      child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Connect Codex or Claude',
                          style: Theme.of(context).textTheme.titleLarge),
                      const SizedBox(height: 12),
                      const Text(
                          'Use MCP from your computer to inspect this project, edit clips, undo changes and export. Edits appear here and can be undone. No media is uploaded by this connection.'),
                      const SizedBox(height: 12),
                      Text(_controlBridge.enabled
                          ? 'Connection enabled for this editor session'
                          : 'Connection is off'),
                      if (_controlBridge.enabled) ...[
                        const SizedBox(height: 12),
                        const Text('Pairing token · keep private'),
                        SelectableText(_controlBridge.token!,
                            style: const TextStyle(
                                fontFamily: 'monospace', fontSize: 12)),
                        TextButton.icon(
                            onPressed: () => Clipboard.setData(
                                ClipboardData(text: _controlBridge.token!)),
                            icon: const Icon(Icons.copy),
                            label: const Text('Copy pairing token')),
                        const Text('On your computer, run:'),
                        SelectableText(
                            'adb forward --no-rebind tcp:${_controlBridge.port} tcp:${_controlBridge.port}'),
                        const SizedBox(height: 8),
                        const Text(
                            'Then configure the Trimr MCP adapter using docs/mcp-editing.md. Keep this editor open. Closing it disconnects AI control.'),
                      ],
                      const SizedBox(height: 16),
                      FilledButton(
                          onPressed: () async {
                            try {
                              if (_controlBridge.enabled) {
                                await _controlBridge.stop();
                              } else {
                                await _controlBridge.start(
                                    port: widget.automationPort);
                              }
                              if (context.mounted) update(() {});
                              if (mounted) _updateUI(() {});
                            } catch (error) {
                              _message(error);
                            }
                          },
                          child: Text(_controlBridge.enabled
                              ? 'Disconnect AI'
                              : 'Enable local connection')),
                    ]),
              )))),
    );
  }
}
