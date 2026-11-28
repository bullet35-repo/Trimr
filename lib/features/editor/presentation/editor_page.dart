import '../data/realtime_preview_engine.dart';
import '../../automation/data/editor_control_bridge.dart';
import '../../automation/domain/timeline_edit_batch.dart';
import '../../assistant/data/ai_planner_service.dart';
import '../../assistant/domain/ai_edit_plan.dart';
import '../../assistant/presentation/ai_assistant_controller.dart';
import '../../assistant/presentation/ai_assistant_panel.dart';
import '../data/animated_sticker_service.dart';
import '../data/subject_processing_service.dart';
import 'dart:ui' as ui;
import '../../../core/media/media_command.dart';
import '../../audio/presentation/voiceover_sheet.dart';
import '../data/media_cleanup_service.dart';
import '../domain/subtitle_cue.dart';
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';
import '../../../core/media/ffmpeg_executor.dart';
import '../../export/data/timeline_export_service.dart';
import '../../imports/data/video_import_service.dart';
import '../../projects/data/project_repository.dart';
import '../../timeline/domain/timeline.dart';
import '../domain/editor_history.dart';
import 'timeline_tracks.dart';
import '../data/media_visual_service.dart';
import '../data/overlay_asset_service.dart';
import 'composition_preview.dart';
import 'visual_tools_sheet.dart';
import 'clip_fades_sheet.dart';
import 'project_settings_sheet.dart';
import 'keyframe_actions_sheet.dart';
import 'keyframe_editor_sheet.dart';
import '../../transitions/presentation/gl_transition_picker.dart';

part 'editor_actions.dart';
part 'editor_automation.dart';
part 'editor_assistant.dart';

class EditorPage extends StatefulWidget {
  const EditorPage(
      {super.key,
      this.initialProject,
      this.automationPort = 48765,
      this.aiPlanner});
  final SavedProject? initialProject;
  final int automationPort;
  final AiPlanner? aiPlanner;
  @override
  State<EditorPage> createState() => _EditorPageState();
}

class _EditorPageState extends State<EditorPage> with WidgetsBindingObserver {
  late final RealtimePreviewEngine _live;
  late final EditorControlBridge _controlBridge;
  late final AiAssistantController _assistant;
  Map<String, dynamic>? _automationJob;
  bool get _usesLivePreview =>
      !RealtimePreviewEngine.needsRenderedPreview(_timeline);
  final _executor = FFmpegExecutor();
  final _visualExecutor = FFmpegExecutor();
  final Map<String, MediaVisuals> _visuals = {};
  final Map<String, String> _visualKeys = {};
  Timer? _visualTimer;
  bool _generatingVisuals = false;
  bool _suspendVisuals = false;
  bool _snapping = true;
  final _history = EditorHistory();
  TimelineState _timeline = TimelineState();
  String _projectId = 'project_${DateTime.now().microsecondsSinceEpoch}';
  String _projectName = 'Untitled project';
  String? _selectedId;
  Future<ProjectRepository>? _repositoryFuture;
  Timer? _autosave;
  TimelineState? _gestureBefore;
  bool _gestureChanged = false;
  int _revision = 0;
  bool _dirty = false;
  String _status = '';
  VideoPlayerController? _player;
  (VideoPlayerController, Duration)? _pendingPlayerSeek;
  Future<void>? _playerSeekTask;
  String? _previewKey;
  int _previewVersion = 0;
  String? _renderedPath;
  int _renderedRevision = -1;
  bool _playing = false;
  bool _busy = false;
  bool _leaving = false;
  String _job = '';
  double _zoom = 40;
  double _progress = 0;
  Timer? _timer;
  final _clock = Stopwatch();
  Duration _playbackOrigin = Duration.zero;
  StreamSubscription<Duration>? _statistics;
  int get _exportHeight => _timeline.output.shortEdge;
  int get _exportFps => _timeline.output.fps;
  int? get _exportBitrate => _timeline.output.bitrateMbps;

  Future<ProjectRepository> get _repository => _repositoryFuture ??= () async {
        final root = await getApplicationDocumentsDirectory();
        return ProjectRepository(Directory('${root.path}/projects'));
      }();

  VideoClip? get _selected {
    for (final clip in _timeline.clips) {
      if (clip.id == _selectedId) return clip;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _controlBridge = EditorControlBridge(_handleAutomationCommand);
    _assistant = AiAssistantController(
        planner: widget.aiPlanner ?? HttpAiPlanner(),
        readContext: _readAiContext,
        apply: _applyAiPlan,
        undo: () {
          if (_busy || !_history.canUndo) {
            throw StateError('Cannot undo right now.');
          }
          _undo();
        },
        readExport: () => _automationJob == null
            ? null
            : {..._automationJob!, 'progress': _progress},
        cancelExport: () => _executor.cancel());
    _live = RealtimePreviewEngine(
        onError: (error) => _message('Live preview: $error'));
    _live.addListener(_onLiveTick);
    WidgetsBinding.instance.addObserver(this);
    final project = widget.initialProject;
    if (project != null) {
      _timeline = project.state;
      _projectId = project.id;
      _projectName = project.name;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(_syncPreview());
          if (project.missingFiles.isNotEmpty) {
            _message(
                '${project.missingFiles.length} missing file(s). Use Manage media to relink them.');
          }
        }
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _pause();
      if (mounted) setState(() {});
      if (_dirty) unawaited(_saveDraft());
    }
  }

  @override
  void dispose() {
    _assistant.dispose();
    unawaited(_controlBridge.stop());
    WidgetsBinding.instance.removeObserver(this);
    _autosave?.cancel();
    _visualTimer?.cancel();
    _live.removeListener(_onLiveTick);
    _live.dispose();
    _visualExecutor.dispose();
    if (_dirty) unawaited(_saveDraft());
    _timer?.cancel();
    _statistics?.cancel();
    _previewVersion++;
    _player?.dispose();
    _executor.dispose();
    super.dispose();
  }

  void _message(Object message) {
    if (!mounted) return;
    if (message is MediaExecutionException && !message.cancelled) {
      unawaited(showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
                title: const Text('Media processing failed'),
                content: SingleChildScrollView(
                    child: SelectableText(message.message)),
                actions: [
                  TextButton(
                      onPressed: () => Clipboard.setData(ClipboardData(
                          text: message.details.isEmpty
                              ? message.message
                              : message.details)),
                      child: const Text('Copy error details')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Close')),
                ],
              )));
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content:
            Text('$message', maxLines: 5, overflow: TextOverflow.ellipsis)));
  }

  Future<void> _leaveEditor() async {
    if (_busy || _leaving) return;
    _leaving = true;
    _pause();
    if (_dirty && !await _saveDraft()) {
      _leaving = false;
      return;
    }
    if (!mounted) return;
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      _leaving = false;
    }
  }

  void _onLiveTick() {
    if (!mounted || !_usesLivePreview) return;
    final finished = _playing && !_live.playing;
    setState(() {
      _playing = _live.playing;
      _timeline = _timeline.seek(_live.position);
    });
    if (finished) {
      _suspendVisuals = false;
      _queueVisuals();
    }
  }

  void _pause() {
    _live.pause();
    _timer?.cancel();
    _clock.stop();
    _playing = false;
    _player?.pause().catchError(_message);
    _suspendVisuals = false;
    _queueVisuals();
  }

  void _scheduleSave() {
    _dirty = true;
    _autosave?.cancel();
    _autosave =
        Timer(const Duration(milliseconds: 700), () => unawaited(_saveDraft()));
  }

  Future<bool> _saveDraft() async {
    _autosave?.cancel();
    final id = _projectId;
    final name = _projectName;
    final snapshot = _timeline;
    final revision = _revision;
    try {
      await (await _repository).save(id: id, name: name, state: snapshot);
      if (mounted && id == _projectId && revision == _revision) {
        setState(() {
          _dirty = false;
          _status = 'Saved on device';
        });
      }
      return true;
    } catch (error) {
      _message('Could not save project: $error');
      return false;
    }
  }

  void _beginGesture() {
    _pause();
    _autosave?.cancel();
    _visualTimer?.cancel();
    _gestureBefore = _timeline;
    _gestureChanged = false;
  }

  void _endGesture() {
    if (_gestureChanged && _gestureBefore != null) {
      _timeline = _timeline.reconcileTransitions();
      _history.record(_gestureBefore!);
      _scheduleSave();
      setState(() {});
      unawaited(_syncPreview());
    } else if (_dirty) {
      _scheduleSave();
    }
    _gestureBefore = null;
    _gestureChanged = false;
    _queueVisuals();
  }

  void _edit(TimelineState Function() operation, {bool quiet = false}) {
    if (_gestureBefore == null) _pause();
    try {
      final before = _timeline;
      final result = operation();
      final next =
          _gestureBefore == null ? result.reconcileTransitions() : result;
      if (identical(before, next)) return;
      if (_gestureBefore == null) {
        _history.record(before);
      } else {
        _gestureChanged = true;
      }
      setState(() {
        _timeline = next;
        _revision++;
        _status = '';
      });
      if (_gestureBefore == null) {
        _scheduleSave();
        unawaited(_syncPreview());
      }
      _assistant.refresh();
    } on ArgumentError catch (error) {
      if (!quiet) _message(error.message ?? 'Invalid edit');
    }
  }

  void _undo({bool redo = false}) {
    _pause();
    setState(() {
      _timeline = redo ? _history.redo(_timeline) : _history.undo(_timeline);
      _revision++;
    });
    _scheduleSave();
    unawaited(_syncPreview());
    _assistant.refresh();
  }

  Future<void> _import({bool audio = false, bool overlay = false}) async {
    _pause();
    setState(() {
      _busy = true;
      _job = audio ? 'Importing audio' : 'Importing video';
      _progress = 0;
    });
    File? imported;
    var committed = false;
    try {
      final result = await FilePicker.pickFile(
          type: audio ? FileType.audio : FileType.video);
      if (result == null || !mounted) return;
      if (result.path == null) {
        throw StateError('The selected file has no local path.');
      }
      final root = await getApplicationDocumentsDirectory();
      final directory =
          await Directory('${root.path}/media').create(recursive: true);
      final extension = (result.extension ?? (audio ? 'm4a' : 'mp4'))
          .replaceAll(RegExp('[^a-zA-Z0-9]'), '');
      imported = await File(result.path!).copy(
          '${directory.path}/source_${DateTime.now().microsecondsSinceEpoch}.$extension');
      final service = VideoImportService(_executor);
      final media = audio
          ? await service.importLocalAudio(imported.path)
          : await service.importLocalVideo(imported.path);
      if (!mounted) return;
      final clip = VideoClip(
          id: 'clip_${DateTime.now().microsecondsSinceEpoch}',
          filePath: media.localPath,
          timelineStart: audio || overlay
              ? _timeline.playheadPosition
              : _timeline.duration,
          duration: media.duration,
          sourceLimit: media.duration,
          layerIndex: overlay ? _nextVisualLayer : 0,
          style: overlay
              ? VisualStyle(x: .58, y: .08, width: .35, height: .35)
              : null,
          isAudio: audio,
          hasAudio: media.hasAudio);
      _edit(() => _timeline.addClip(clip).seek(clip.timelineStart));
      setState(() => _selectedId = clip.id);
      committed = true;
      await _saveDraft();
    } catch (error) {
      _message(error);
    } finally {
      if (!committed && imported != null) {
        try {
          await imported.delete();
        } catch (_) {/* Retain on cleanup failure. */}
      }
      if (mounted) {
        setState(() {
          _busy = false;
          _job = '';
        });
      }
    }
  }

  VideoClip? _visibleClip() {
    VideoClip? visible;
    for (final clip in _timeline.clips) {
      if (!clip.isAudio &&
          clip.timelineStart <= _timeline.playheadPosition &&
          clip.timelineEnd > _timeline.playheadPosition &&
          (visible == null || clip.layerIndex >= visible.layerIndex)) {
        visible = clip;
      }
    }
    return visible;
  }

  Future<void> _syncPreview({bool seek = true}) async {
    if (!mounted) return;
    _queueVisuals();
    if (_usesLivePreview) {
      await _live.setTimeline(_timeline);
      return;
    }
    final rendered = _renderedRevision == _revision && _renderedPath != null;
    final clip = _visibleClip();
    if (!rendered &&
        (clip?.isImage == true ||
            clip?.personCutout == true ||
            clip?.label == 'Animated sticker')) {
      _previewVersion++;
      final old = _player;
      setState(() {
        _player = null;
        _previewKey = clip!.id;
      });
      await old?.dispose();
      return;
    }
    final key = rendered ? 'rendered_$_revision' : clip?.id;
    final path = rendered ? _renderedPath : clip?.filePath;
    Duration target() => rendered
        ? _timeline.playheadPosition
        : clip!.sourceStart +
            (_timeline.playheadPosition - clip.timelineStart) * clip.speed;
    if (path == null) {
      _previewVersion++;
      final old = _player;
      setState(() {
        _player = null;
        _previewKey = null;
      });
      await old?.dispose();
      return;
    }
    if (key != _previewKey) {
      final version = ++_previewVersion;
      final old = _player;
      setState(() {
        _player = null;
        _previewKey = key;
      });
      final controller = VideoPlayerController.file(File(path));
      try {
        await old?.dispose();
        await controller.initialize();
        if (!mounted || version != _previewVersion) {
          await controller.dispose();
          return;
        }
        _player = controller;
        await controller.setPlaybackSpeed(rendered ? 1 : clip!.speed);
        await controller.setVolume(rendered ? 1 : clip!.volume.clamp(0, 1));
        await controller.seekTo(target());
        if (_playing) await controller.play();
        if (mounted && version == _previewVersion) setState(() {});
      } catch (error) {
        await controller.dispose();
        if (version == _previewVersion && mounted) {
          setState(() {
            _previewKey = null;
            _player = null;
          });
          _pause();
          _message('Preview failed: $error');
        }
      }
    } else if (_player != null) {
      try {
        final controller = _player!;
        final speed = rendered ? 1.0 : clip!.speed;
        final volume = rendered ? 1.0 : clip!.volume.clamp(0.0, 1.0);
        if (controller.value.playbackSpeed != speed) {
          await controller.setPlaybackSpeed(speed);
        }
        if (controller.value.volume != volume) {
          await controller.setVolume(volume);
        }
        if (seek) await _seekPlayer(controller, target());
      } catch (error) {
        _message(error);
      }
    }
  }

  Future<void> _seekPlayer(
      VideoPlayerController controller, Duration position) {
    _pendingPlayerSeek = (controller, position);
    return _playerSeekTask ??=
        _drainPlayerSeeks().whenComplete(() => _playerSeekTask = null);
  }

  Future<void> _drainPlayerSeeks() async {
    while (mounted && _pendingPlayerSeek != null) {
      final request = _pendingPlayerSeek!;
      _pendingPlayerSeek = null;
      if (!identical(_player, request.$1)) continue;
      await request.$1.seekTo(request.$2);
    }
  }

  void _seek(Duration position) {
    _pause();
    setState(() => _timeline = _timeline.seek(position));
    unawaited(_syncPreview());
    _assistant.refresh();
  }

  Future<void> _togglePlayback() async {
    if (_playing) {
      _pause();
      setState(() {});
      return;
    }
    if (_timeline.clips.isEmpty) return;
    _suspendVisuals = true;
    _visualTimer?.cancel();
    await _visualExecutor.cancel();
    if (!mounted) return;
    if (_usesLivePreview) {
      try {
        await _live.setTimeline(_timeline);
        await _live.play();
      } catch (error) {
        _message('Live preview: $error');
      }
      if (!_live.playing) {
        _suspendVisuals = false;
        _queueVisuals();
      }
      return;
    }
    if (_renderedRevision != _revision || _renderedPath == null) {
      if (!await _render(preview: true)) {
        _suspendVisuals = false;
        _queueVisuals();
        return;
      }
    }
    if (!mounted) return;
    if (_timeline.playheadPosition >= _timeline.duration) {
      _timeline = _timeline.seek(Duration.zero);
    }
    await _syncPreview();
    if (!mounted || _player == null) return;
    _playing = true;
    _playbackOrigin = _timeline.playheadPosition;
    _clock
      ..reset()
      ..start();
    try {
      await _player!.play();
    } catch (error) {
      _pause();
      _message(error);
      return;
    }
    if (!mounted) return;
    _timer = Timer.periodic(const Duration(milliseconds: 33), (_) {
      final position = _player?.value.position;
      final next = position ?? (_playbackOrigin + _clock.elapsed);
      final finished = _player?.value.isCompleted ?? false;
      setState(() =>
          _timeline = _timeline.seek(finished ? _timeline.duration : next));
      if (finished || next >= _timeline.duration) _pause();
    });
    setState(() {});
  }

  Future<bool> _render({bool preview = false, String? automationJob}) async {
    if (_timeline.clips.isEmpty) return false;
    _pause();
    final snapshot = _timeline;
    final revision = _revision;
    setState(() {
      _busy = true;
      _job = preview ? 'Preparing mixed preview' : 'Exporting project';
      _progress = 0;
    });
    _assistant.refresh();
    File? output;
    var success = false;
    _statistics = _executor.progress.listen((time) {
      if (mounted) {
        setState(() => _progress =
            (time.inMicroseconds / snapshot.duration.inMicroseconds)
                .clamp(0, 1));
        _assistant.refresh();
      }
    });
    try {
      final root = preview
          ? await getTemporaryDirectory()
          : await getApplicationDocumentsDirectory();
      final directory =
          await Directory('${root.path}/${preview ? 'previews' : 'exports'}')
              .create(recursive: true);
      output = File(
          '${directory.path}/${preview ? 'preview' : 'trimr'}_${DateTime.now().microsecondsSinceEpoch}.mp4');
      final edge = preview ? 360 : _exportHeight;
      final ratio = snapshot.aspectRatio;
      int even(double value) => (value / 2).round() * 2;
      final settings = ExportSettings(
          width: ratio >= 1 ? even(edge * ratio) : edge,
          height: ratio >= 1 ? edge : even(edge / ratio),
          fps: preview ? 30 : _exportFps,
          bitrateMbps: preview ? null : _exportBitrate);
      await TimelineExportService(_executor)
          .render(state: snapshot, output: output.path, settings: settings);
      success = true;
      if (automationJob != null) {
        _automationJob = {
          'jobId': automationJob,
          'status': 'completed',
          'outputPath': output.path
        };
      }
      if (preview && mounted) {
        final oldPath = _renderedPath;
        _renderedPath = output.path;
        _renderedRevision = revision;
        await _syncPreview();
        if (oldPath != null && oldPath != output.path) {
          try {
            await File(oldPath).delete();
          } catch (_) {/* OS may retain an active handle. */}
        }
      } else if (!preview && mounted && automationJob == null) {
        await _showExport(output.path);
      }
    } catch (error) {
      if (automationJob != null) {
        _automationJob = {
          'jobId': automationJob,
          'status': error is MediaExecutionException && error.cancelled
              ? 'cancelled'
              : 'failed',
          'error': '$error'
        };
      } else {
        _message(error);
      }
    } finally {
      await _statistics?.cancel();
      _statistics = null;
      if (!success && output != null) {
        try {
          if (await output.exists()) await output.delete();
        } catch (_) {/* Best effort. */}
      }
      if (mounted) {
        setState(() {
          _busy = false;
          _job = '';
        });
        _assistant.refresh();
      }
    }
    return success;
  }

  Future<void> _showExport(String path) async {
    await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
              title: const Text('Video exported'),
              content: SelectableText('Saved on this device:\n$path'),
              actions: [
                TextButton(
                    onPressed: () async {
                      try {
                        final bytes = await File(path).readAsBytes();
                        final destination = await FilePicker.saveFile(
                            fileName: path.split('/').last,
                            type: FileType.custom,
                            allowedExtensions: ['mp4'],
                            bytes: bytes);
                        if (destination != null) {
                          _message('Video copied to $destination');
                        }
                      } catch (error) {
                        _message('Could not copy video: $error');
                      }
                    },
                    child: const Text('Save a copy')),
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Done'))
              ],
            ));
  }

  Future<void> _saveNamed() async {
    _pause();
    final text = TextEditingController(text: _projectName);
    final name = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
              title: const Text('Save project'),
              content: TextField(
                  controller: text,
                  maxLength: 100,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Project name')),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel')),
                FilledButton(
                    onPressed: () {
                      if (text.text.trim().isNotEmpty) {
                        Navigator.pop(context, text.text.trim());
                      }
                    },
                    child: const Text('Save'))
              ],
            ));
    // Dialog route finishes its closing animation before releasing its controller.
    await Future<void>.delayed(const Duration(milliseconds: 250));
    text.dispose();
    if (!mounted || name == null) return;
    setState(() {
      _projectName = name;
      _revision++;
      _dirty = true;
    });
    await _saveDraft();
  }

  Future<void> _clipSettings() async {
    final clip = _selected;
    if (clip == null) return;
    _pause();
    var gain = clip.volume;
    var denoise = clip.denoise;
    var fadeIn = clip.audioFadeIn.inMilliseconds / 1000;
    var fadeOut = clip.audioFadeOut.inMilliseconds / 1000;
    var speed = clip.speed;
    var layer = clip.layerIndex;
    final start = TextEditingController(
        text: (clip.timelineStart.inMicroseconds / 1000000).toStringAsFixed(3));
    final stillDuration = TextEditingController(
        text: (clip.duration.inMicroseconds / 1000000).toStringAsFixed(2));
    final apply = await showDialog<bool>(
        context: context,
        builder: (context) => StatefulBuilder(
              builder: (context, update) => AlertDialog(
                title: Text(clip.isAudio ? 'Audio clip' : 'Video clip'),
                content: SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextField(
                      controller: start,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                          labelText: 'Timeline start (seconds)')),
                  DropdownButtonFormField<double>(
                      initialValue: speed,
                      decoration: const InputDecoration(labelText: 'Speed'),
                      items: {
                        0.25,
                        0.5,
                        1.0,
                        1.5,
                        2.0,
                        4.0,
                        clip.speed,
                      }
                          .map((value) => DropdownMenuItem(
                              value: value, child: Text('${value}x')))
                          .toList(),
                      onChanged: (value) => update(() => speed = value!)),
                  if (clip.isImage)
                    TextField(
                        controller: stillDuration,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                            labelText: 'Overlay duration (seconds)')),
                  DropdownButtonFormField<int>(
                      initialValue: layer,
                      decoration: const InputDecoration(labelText: 'Layer'),
                      items: List.generate(
                          math.max(4, layer + 1),
                          (i) => DropdownMenuItem(
                              value: i, child: Text('${i + 1}'))),
                      onChanged: (value) => update(() => layer = value!)),
                  if (clip.hasAudio) ...[
                    SwitchListTile(
                        title: const Text('Basic noise reduction'),
                        subtitle: const Text(
                            'For stronger speech cleanup, use Voice cleanup in the toolbar.'),
                        value: denoise,
                        onChanged: (v) => update(() => denoise = v)),
                    Text('Audio fade in ${fadeIn.toStringAsFixed(1)} s'),
                    Slider(
                        value: fadeIn.clamp(0, 5),
                        max: 5,
                        onChanged: (v) => update(() => fadeIn = v)),
                    Text('Audio fade out ${fadeOut.toStringAsFixed(1)} s'),
                    Slider(
                        value: fadeOut.clamp(0, 5),
                        max: 5,
                        onChanged: (v) => update(() => fadeOut = v)),
                  ],
                  Text('Volume ${(gain * 100).round()}%'),
                  Slider(
                      value: gain,
                      min: 0,
                      max: 2,
                      divisions: 20,
                      onChanged: (value) => update(() => gain = value)),
                  TextButton(
                      onPressed: () => update(() => gain = gain == 0 ? 1 : 0),
                      child: Text(gain == 0 ? 'Unmute' : 'Mute')),
                ])),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Cancel')),
                  FilledButton(
                      onPressed: () {
                        final seconds = double.tryParse(start.text);
                        final duration = double.tryParse(stillDuration.text);
                        if ((!clip.isImage ||
                                (duration != null &&
                                    duration.isFinite &&
                                    duration > 0 &&
                                    duration <= 3600)) &&
                            seconds != null &&
                            seconds.isFinite &&
                            seconds >= 0) {
                          Navigator.pop(context, true);
                        }
                      },
                      child: const Text('Apply'))
                ],
              ),
            ));
    final position = double.tryParse(start.text);
    final imageDuration = double.tryParse(stillDuration.text);
    await Future<void>.delayed(const Duration(milliseconds: 250));
    start.dispose();
    stillDuration.dispose();
    if (!mounted || apply != true || position == null) return;
    _edit(() {
      final retimed = _timeline.changeSpeed(clip.id, speed);
      final updated = retimed.clips.firstWhere((item) => item.id == clip.id);
      return retimed.replaceClip(updated.copyWith(
        duration: clip.isImage
            ? Duration(microseconds: (imageDuration! * 1000000).round())
            : null,
        volume: gain,
        denoise: denoise,
        audioFadeIn: Duration(milliseconds: (fadeIn * 1000).round()),
        audioFadeOut: Duration(milliseconds: (fadeOut * 1000).round()),
        layerIndex: layer,
        timelineStart: Duration(microseconds: (position * 1000000).round()),
      ));
    });
  }

  int get _nextVisualLayer => _timeline.clips.fold(
      0,
      (int highest, clip) =>
          clip.isAudio ? highest : math.max(highest, clip.layerIndex + 1));

  void _queueVisuals() {
    _visualTimer?.cancel();
    if (_playing || _suspendVisuals) return;
    _visualTimer = Timer(
        const Duration(milliseconds: 450), () => unawaited(_generateVisuals()));
  }

  Future<void> _generateVisuals() async {
    if (_generatingVisuals ||
        !mounted ||
        _timeline.clips.isEmpty ||
        _playing ||
        _suspendVisuals) {
      return;
    }
    _generatingVisuals = true;
    try {
      final root = await getTemporaryDirectory();
      final service = MediaVisualService(
          _visualExecutor, Directory('${root.path}/timeline_visuals'));
      while (mounted) {
        if (_gestureBefore != null || _playing || _suspendVisuals) break;
        final pending = _timeline.clips.where((clip) =>
            _visualKeys[clip.id] !=
            MediaVisualService.key(clip, pixelsPerSecond: _zoom));
        if (pending.isEmpty) break;
        final clip = pending.first;
        final zoom = _zoom;
        final key = MediaVisualService.key(clip, pixelsPerSecond: zoom);
        try {
          final media = await service.generate(clip, pixelsPerSecond: zoom);
          if (mounted &&
              _timeline.clips.any((c) =>
                  c.id == clip.id &&
                  MediaVisualService.key(c, pixelsPerSecond: _zoom) == key)) {
            setState(() => _visuals[clip.id] = media);
          }
          _visualKeys[clip.id] = key;
        } catch (error) {
          debugPrint('Timeline preview generation failed: $error');
          if (_playing || _suspendVisuals) break;
          _visualKeys[clip.id] = key;
        }
      }
    } catch (error) {
      debugPrint('Timeline cache unavailable: $error');
    } finally {
      _generatingVisuals = false;
    }
  }

  Future<void> _addText() async {
    _pause();
    final editing =
        _selected?.isImage == true && _selected!.label.startsWith('Text: ')
            ? _selected
            : null;
    final controller = TextEditingController(
        text: editing == null ? '' : editing.label.substring(6));
    var color = editing == null ? Colors.white : Color(editing.textColorArgb);
    var appearance = editing?.textAppearance ?? const TextAppearance();
    final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => StatefulBuilder(
            builder: (context, update) => AlertDialog(
                  title: Text(editing == null ? 'Add text' : 'Edit text'),
                  content: Column(mainAxisSize: MainAxisSize.min, children: [
                    TextField(
                        controller: controller,
                        autofocus: true,
                        maxLength: 250,
                        maxLines: 3,
                        decoration: const InputDecoration(
                            hintText: 'Your story starts here')),
                    DropdownButtonFormField<String>(
                        initialValue: appearance.font,
                        decoration: const InputDecoration(labelText: 'Font'),
                        items: [
                          for (final font in [
                            'sans-serif',
                            'serif',
                            'monospace'
                          ])
                            DropdownMenuItem(value: font, child: Text(font))
                        ],
                        onChanged: (v) => update(() => appearance =
                            TextAppearance(
                                font: v!,
                                bold: appearance.bold,
                                italic: appearance.italic,
                                background: appearance.background))),
                    Wrap(spacing: 8, children: [
                      FilterChip(
                          label: const Text('Bold'),
                          selected: appearance.bold,
                          onSelected: (v) => update(() => appearance =
                              TextAppearance(
                                  font: appearance.font,
                                  bold: v,
                                  italic: appearance.italic,
                                  background: appearance.background))),
                      FilterChip(
                          label: const Text('Italic'),
                          selected: appearance.italic,
                          onSelected: (v) => update(() => appearance =
                              TextAppearance(
                                  font: appearance.font,
                                  bold: appearance.bold,
                                  italic: v,
                                  background: appearance.background))),
                      FilterChip(
                          label: const Text('Background'),
                          selected: appearance.background,
                          onSelected: (v) => update(() => appearance =
                              TextAppearance(
                                  font: appearance.font,
                                  bold: appearance.bold,
                                  italic: appearance.italic,
                                  background: v))),
                    ]),
                    Wrap(spacing: 12, children: [
                      for (final choice in [
                        Colors.white,
                        Colors.amber,
                        Colors.cyanAccent,
                        Colors.pinkAccent
                      ])
                        InkWell(
                            onTap: () => update(() => color = choice),
                            child: Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                    color: choice,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                        color: color == choice
                                            ? Colors.teal
                                            : Colors.transparent,
                                        width: 3))))
                    ]),
                  ]),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Cancel')),
                    FilledButton(
                        onPressed: () {
                          if (controller.text.trim().isNotEmpty) {
                            Navigator.pop(context, true);
                          }
                        },
                        child: const Text('Add'))
                  ],
                )));
    final value = controller.text.trim();
    await Future<void>.delayed(const Duration(milliseconds: 250));
    controller.dispose();
    if (accepted != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final root = await getApplicationDocumentsDirectory();
      final path = await OverlayAssetService(Directory('${root.path}/media'))
          .text(value, color, appearance: appearance);
      if (!mounted) return;
      if (editing != null) {
        _edit(() => _timeline.replaceClip(editing.copyWith(
            filePath: path,
            label: 'Text: $value',
            textAppearance: appearance,
            textColorArgb: color.toARGB32())));
      } else {
        _addOverlay(path, 'Text: $value',
            VisualStyle(x: .15, y: .68, width: .7, height: .22),
            textAppearance: appearance, textColorArgb: color.toARGB32());
      }
    } catch (error) {
      _message(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _addOverlay(String path, String label, VisualStyle style,
      {TextAppearance textAppearance = const TextAppearance(),
      int textColorArgb = 0xffffffff}) {
    final clip = VideoClip(
        id: 'overlay_${DateTime.now().microsecondsSinceEpoch}',
        filePath: path,
        label: label,
        textAppearance: textAppearance,
        textColorArgb: textColorArgb,
        isImage: true,
        hasAudio: false,
        timelineStart: _timeline.playheadPosition,
        duration: const Duration(seconds: 3),
        layerIndex: _nextVisualLayer.clamp(0, 63),
        style: style);
    _edit(() => _timeline.addClip(clip));
    setState(() => _selectedId = clip.id);
  }

  Future<void> _addSticker() async {
    _pause();
    final shape = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (context) => SafeArea(
            child: Padding(
                padding: const EdgeInsets.all(20),
                child: Wrap(spacing: 12, runSpacing: 12, children: [
                  for (final entry in [
                    ('Star', Icons.star),
                    ('Heart', Icons.favorite),
                    ('Arrow', Icons.arrow_forward),
                    ('Image', Icons.image),
                    ('Animated', Icons.animation)
                  ])
                    OutlinedButton.icon(
                        onPressed: () => Navigator.pop(context, entry.$1),
                        icon: Icon(entry.$2),
                        label: Text(entry.$1)),
                ]))));
    if (shape == null || !mounted) return;
    setState(() {
      _busy = true;
      _job = 'Adding sticker';
    });
    try {
      final root = await getApplicationDocumentsDirectory();
      final directory =
          await Directory('${root.path}/media').create(recursive: true);
      String path;
      if (shape == 'Animated') {
        final selected = await FilePicker.pickFile(
            type: FileType.custom, allowedExtensions: ['gif', 'webp']);
        if (selected?.path == null || !mounted) return;
        final sticker = await AnimatedStickerService(_executor)
            .import(selected!.path!, directory, await getTemporaryDirectory());
        if (!mounted) return;
        final clip = VideoClip(
            id: 'sticker_${DateTime.now().microsecondsSinceEpoch}',
            filePath: sticker.path,
            duration: sticker.duration,
            sourceLimit: sticker.duration,
            timelineStart: _timeline.playheadPosition,
            layerIndex: _nextVisualLayer.clamp(0, 63),
            hasAudio: false,
            label: 'Animated sticker',
            style: VisualStyle(x: .6, y: .1, width: .3, height: .45));
        _edit(() => _timeline.addClip(clip));
        setState(() => _selectedId = clip.id);
        return;
      }
      if (shape == 'Image') {
        final selected = await FilePicker.pickFile(
            type: FileType.custom,
            allowedExtensions: ['png', 'jpg', 'jpeg', 'webp']);
        if (selected?.path == null) return;
        path = (await File(selected!.path!).copy(
                '${directory.path}/sticker_${DateTime.now().microsecondsSinceEpoch}.${selected.extension}'))
            .path;
      } else {
        path = await OverlayAssetService(directory)
            .sticker(shape, const Color(0xff66e2d5));
      }
      if (mounted) {
        _addOverlay(
            path, shape, VisualStyle(x: .6, y: .1, width: .3, height: .45));
      }
    } catch (error) {
      _message(error);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _job = '';
        });
      }
    }
  }

  Future<void> _visualTools() async {
    final clip = _selected;
    if (clip == null || clip.isAudio) return;
    _pause();
    final style = await showVisualTools(
        context,
        clip.copyWith(
            style:
                clip.styleAt(_timeline.playheadPosition - clip.timelineStart)));
    if (style != null && mounted) {
      _edit(() => _timeline.replaceClip(_transformed(clip, style)));
    }
  }

  Future<void> _transitions() async {
    final clip = _selected;
    if (clip == null || clip.isAudio) return;
    _pause();
    final previous = _timeline.clips.where((item) =>
        item.id != clip.id &&
        !item.isAudio &&
        item.layerIndex == clip.layerIndex &&
        (item.timelineEnd == clip.timelineStart ||
            item.id == clip.glTransition?.fromClipId));
    final from = previous.isEmpty
        ? null
        : _visuals[previous.last.id]?.thumbnails.lastOrNull;
    final to = _visuals[clip.id]?.thumbnails.firstOrNull;
    final choice = await showModalBottomSheet<TransitionChoice>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (context) => GlTransitionPicker(
            current: clip.glTransition, fromPath: from, toPath: to));
    if (choice == null || !mounted) return;
    _edit(() {
      final clean = _timeline.removeGlTransition(clip.id);
      final current = clean.clips.firstWhere((item) => item.id == clip.id);
      if (choice.kind == 'gl') {
        return clean.applyGlTransition(clip.id, choice.type!, choice.duration,
            strength: choice.strength);
      }
      if (choice.kind == 'dissolve') {
        return clean.dissolveInto(clip.id, choice.duration);
      }
      final fade = choice.kind == 'none' ? Duration.zero : choice.duration;
      return clean.replaceClip(current.copyWith(
          style: current.style.copyWith(fadeIn: fade, fadeOut: fade)));
    });
  }

  @override
  Widget build(BuildContext context) {
    final player = _player;
    return PopScope(
        canPop: !_busy && !_dirty && !_leaving,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop) unawaited(_leaveEditor());
        },
        child: Scaffold(
          appBar: AppBar(
              leading: IconButton(
                  tooltip: 'Home',
                  icon: const Icon(Icons.arrow_back_ios_new, size: 20),
                  onPressed: _busy ? null : _leaveEditor),
              leadingWidth: 44,
              titleSpacing: 0,
              title: const Text('Trimr',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
              actions: [
                TextButton(
                    onPressed: _busy
                        ? null
                        : () async {
                            final value = await showProjectSettings(
                                context,
                                ProjectSettings(
                                    _timeline.canvasWidth,
                                    _timeline.canvasHeight,
                                    _exportHeight,
                                    _exportFps,
                                    _exportBitrate));
                            if (mounted && value != null) {
                              _edit(() => _timeline
                                  .setCanvas(value.width, value.height)
                                  .setOutput(ProjectOutput(
                                      shortEdge: value.shortEdge,
                                      fps: value.fps,
                                      bitrateMbps: value.bitrate)));
                            }
                          },
                    child: Text('${_exportHeight}p ⌄')),
                Center(
                    widthFactor: 1,
                    child: FilledButton(
                        onPressed: _busy || _timeline.clips.isEmpty
                            ? null
                            : () => _render(),
                        style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xff66e2d5),
                            foregroundColor: Colors.black),
                        child: const Text('Export'))),
                PopupMenuButton<String>(
                  tooltip: 'Editor options',
                  enabled: !_busy,
                  icon: const Icon(Icons.more_vert, size: 21),
                  onSelected: (action) {
                    if (action == 'save') unawaited(_saveNamed());
                    if (action == 'media') unawaited(_mediaManager());
                    if (action == 'ai') unawaited(_showAutomationConnection());
                    if (action == 'assistant') unawaited(_openAiAssistant());
                    if (action == 'licenses') {
                      showLicensePage(
                          context: context, applicationName: 'Trimr');
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                        value: 'save', child: Text('Name & save project')),
                    PopupMenuItem(value: 'media', child: Text('Manage media')),
                    PopupMenuItem(value: 'ai', child: Text('Connect AI (MCP)')),
                    PopupMenuItem(value: 'assistant', child: Text('AI editor')),
                    PopupMenuItem(
                        value: 'licenses', child: Text('Open-source licenses')),
                  ],
                ),
              ]),
          body: SafeArea(
              child: LayoutBuilder(
                  builder: (context, constraints) => Column(children: [
                        Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: Text(
                                '$_projectName${_dirty ? ' •' : ''}${_controlBridge.enabled ? ' · AI control on' : ''}${_status.isEmpty ? '' : ' · $_status'}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.labelSmall)),
                        Expanded(
                            child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 8),
                                child: Center(
                                    child: AspectRatio(
                                  aspectRatio: _timeline.aspectRatio,
                                  child: _timeline.clips.isEmpty
                                      ? ColoredBox(
                                          color: Colors.black,
                                          child: Center(
                                              child: FittedBox(
                                                  fit: BoxFit.scaleDown,
                                                  child: Column(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        IconButton(
                                                            onPressed: _busy
                                                                ? null
                                                                : () =>
                                                                    _import(),
                                                            iconSize: 36,
                                                            icon: const Icon(
                                                                Icons
                                                                    .add_circle_outline,
                                                                color: Color(
                                                                    0xff66e2d5))),
                                                        const Text(
                                                            'Import a video to begin',
                                                            style: TextStyle(
                                                                color: Colors
                                                                    .white54)),
                                                      ]))))
                                      : CompositionPreview(
                                          state: _timeline,
                                          visuals: _visuals,
                                          selectedId: _selectedId,
                                          enabled: !_busy && !_playing,
                                          onSelect: (id) =>
                                              setState(() => _selectedId = id),
                                          onEditStart: _beginGesture,
                                          onEditEnd: _endGesture,
                                          onTransform: (id, style) => _edit(
                                              () => _timeline.replaceClip(
                                                  _transformed(
                                                      _timeline.clips
                                                          .firstWhere((clip) =>
                                                              clip.id == id),
                                                      style)),
                                              quiet: true),
                                          renderedVideo: !_usesLivePreview &&
                                                  _renderedRevision ==
                                                      _revision &&
                                                  player != null &&
                                                  player.value.isInitialized
                                              ? VideoPlayer(player)
                                              : null,
                                          livePlayback: _usesLivePreview,
                                          liveLayers: _usesLivePreview
                                              ? {
                                                  for (final entry in _live
                                                      .controllers.entries)
                                                    entry.key: Center(
                                                        child: AspectRatio(
                                                            aspectRatio: entry
                                                                .value
                                                                .value
                                                                .aspectRatio,
                                                            child: VideoPlayer(
                                                                entry.value)))
                                                }
                                              : const {},
                                          liveAspectRatios: _usesLivePreview
                                              ? {
                                                  for (final entry in _live
                                                      .controllers.entries)
                                                    entry.key: entry
                                                        .value.value.aspectRatio
                                                }
                                              : const {},
                                          liveClipId: _usesLivePreview
                                              ? null
                                              : _previewKey,
                                          liveAspectRatio:
                                              player?.value.aspectRatio,
                                          liveVideo: player != null &&
                                                  player.value.isInitialized
                                              ? Center(
                                                  child: AspectRatio(
                                                      aspectRatio: player
                                                          .value.aspectRatio,
                                                      child:
                                                          VideoPlayer(player)))
                                              : null,
                                        ),
                                )))),
                        Row(children: [
                          Expanded(
                              child: Padding(
                                  padding: const EdgeInsets.only(left: 12),
                                  child: Text(
                                      '${(_timeline.playheadPosition.inMilliseconds / 1000).toStringAsFixed(1)} / '
                                      '${(_timeline.duration.inMilliseconds / 1000).toStringAsFixed(1)} s',
                                      style: const TextStyle(
                                          fontSize: 11,
                                          color: Colors.white70)))),
                          IconButton(
                              onPressed: _busy ? null : _togglePlayback,
                              tooltip: _playing ? 'Pause' : 'Play',
                              icon: Icon(
                                  _playing ? Icons.pause : Icons.play_arrow)),
                          Expanded(
                              child: Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                IconButton(
                                    tooltip: 'Undo',
                                    onPressed: _busy || !_history.canUndo
                                        ? null
                                        : _undo,
                                    icon: const Icon(Icons.undo, size: 20)),
                                IconButton(
                                    tooltip: 'Redo',
                                    onPressed: _busy || !_history.canRedo
                                        ? null
                                        : () => _undo(redo: true),
                                    icon: const Icon(Icons.redo, size: 20)),
                              ])),
                        ]),
                        SizedBox(
                            height: 36,
                            child: ColoredBox(
                                color: const Color(0xff17191e),
                                child: Row(children: [
                                  const SizedBox(width: 12),
                                  const Text('TIMELINE',
                                      style: TextStyle(
                                          fontSize: 10,
                                          letterSpacing: 1.4,
                                          color: Colors.white54)),
                                  const Spacer(),
                                  IconButton(
                                      tooltip: 'Toggle snapping',
                                      padding: EdgeInsets.zero,
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () => setState(
                                          () => _snapping = !_snapping),
                                      icon: Icon(Icons.align_horizontal_left,
                                          size: 18,
                                          color: _snapping
                                              ? const Color(0xff66e2d5)
                                              : Colors.white38)),
                                  IconButton(
                                      tooltip: 'Zoom out',
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () {
                                        setState(() =>
                                            _zoom = math.max(10, _zoom / 1.5));
                                        _queueVisuals();
                                      },
                                      icon: const Icon(Icons.remove, size: 18)),
                                  IconButton(
                                      tooltip: 'Zoom in',
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () {
                                        setState(() =>
                                            _zoom = math.min(160, _zoom * 1.5));
                                        _queueVisuals();
                                      },
                                      icon: const Icon(Icons.add, size: 18)),
                                  IconButton(
                                      tooltip: 'Add video',
                                      visualDensity: VisualDensity.compact,
                                      onPressed: _busy ? null : () => _import(),
                                      icon: const Icon(Icons.add_box_outlined,
                                          size: 18)),
                                ]))),
                        SizedBox(
                            height: math.min(240, constraints.maxHeight * 0.30),
                            child: IgnorePointer(
                                ignoring: _busy,
                                child: TimelineTracks(
                                  state: _timeline,
                                  selectedId: _selectedId,
                                  visuals: _visuals,
                                  snapping: _snapping,
                                  pixelsPerSecond: _zoom,
                                  onZoomChanged: (zoom) {
                                    setState(() => _zoom = zoom);
                                    _queueVisuals();
                                  },
                                  onSelect: (id) =>
                                      setState(() => _selectedId = id),
                                  onSeek: _seek,
                                  onKeyframeTap: (id, time) =>
                                      unawaited(_showKeyframe(id, time)),
                                  onEditStart: _beginGesture,
                                  onEditEnd: _endGesture,
                                  onMove: (id, start, layer) => _edit(
                                      () =>
                                          _timeline.moveClipResolvingCollisions(
                                              id, start, layer),
                                      quiet: true),
                                  onTrim: (id, start, end) => _edit(
                                      () => _timeline.trimClip(id,
                                          trimStart: start, trimEnd: end),
                                      quiet: true),
                                ))),
                        if (_busy) ...[
                          LinearProgressIndicator(
                              value: _progress > 0 ? _progress : null),
                          Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(_job),
                                TextButton(
                                    onPressed: () =>
                                        _executor.cancel().catchError(_message),
                                    child: const Text('Cancel job')),
                              ]),
                        ],
                        SizedBox(
                            height: 80,
                            child: ColoredBox(
                                color: const Color(0xff1d1f24),
                                child: SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12),
                                    child: Row(children: _toolbarItems())))),
                      ]))),
        ));
  }

  void _updateUI(VoidCallback operation) => setState(operation);

  List<Widget> _toolbarItems() => [
        _tool(Icons.auto_awesome, 'AI editor', _openAiAssistant),
        if (_selected != null) ...[
          _tool(Icons.arrow_back_ios_new, 'Back',
              () => setState(() => _selectedId = null)),
          _tool(
              Icons.content_cut,
              'Split',
              () => _edit(() => _timeline.splitClip(
                  _selectedId!,
                  _timeline.playheadPosition,
                  'clip_${DateTime.now().microsecondsSinceEpoch}'))),
          _tool(Icons.tune, 'Settings', _clipSettings),
          _tool(Icons.gradient, 'Fade in/out', _clipFades),
          _tool(
              Icons.copy,
              'Duplicate',
              () => _edit(() => _timeline.duplicateClip(_selectedId!,
                  'clip_${DateTime.now().microsecondsSinceEpoch}'))),
          _tool(Icons.compress, 'Ripple delete',
              () => _edit(() => _timeline.rippleDelete(_selectedId!))),
          if (!_selected!.isAudio) ...[
            _tool(Icons.auto_awesome_outlined, 'Effects', _visualTools),
            _tool(Icons.flip_to_front, 'Transition', _transitions),
            _tool(Icons.key, 'Keyframes', _keyframes),
            _tool(Icons.picture_in_picture_outlined, 'PiP', _visualTools),
          ],
          if (_selected!.hasAudio && !_selected!.isAudio)
            _tool(Icons.music_note, 'Extract audio', _extractAudio),
          if (_selected!.hasAudio && !_selected!.isImage)
            _tool(Icons.record_voice_over, 'Voice cleanup',
                () => _processSubject(false)),
          if (!_selected!.isAudio &&
              !_selected!.isImage &&
              !_selected!.personCutout)
            _tool(
                Icons.person_outline, 'Remove BG', () => _processSubject(true)),
          _tool(Icons.delete_outline, 'Delete',
              () => _edit(() => _timeline.removeClip(_selectedId!))),
        ],
        _tool(Icons.video_library_outlined, 'Import video', () => _import()),
        _tool(
            Icons.audiotrack_outlined, 'Add audio', () => _import(audio: true)),
        _tool(Icons.mic, 'Voiceover', _recordVoiceover),
        _tool(Icons.checklist, 'Select clips', _multiSelect),
        _tool(Icons.subtitles_outlined, 'Captions', _importCaptions),
        _tool(Icons.title, 'Text', _addText),
        _tool(Icons.sticky_note_2_outlined, 'Stickers', _addSticker),
        _tool(Icons.layers_outlined, 'Overlay', () => _import(overlay: true)),
      ];

  Widget _tool(IconData icon, String label, VoidCallback action,
          {bool enabled = true}) =>
      Opacity(
          opacity: enabled && !_busy ? 1 : .3,
          child: InkWell(
            onTap: enabled && !_busy ? action : null,
            child: SizedBox(
                width: 76,
                height: 76,
                child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(icon, size: 24, color: const Color(0xffe5e7eb)),
                      const SizedBox(height: 8),
                      Text(label,
                          style: const TextStyle(
                              fontSize: 10, color: Color(0xffc5c8ce)))
                    ])),
          ));
}
