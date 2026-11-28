part of 'editor_page.dart';

extension _AdditionalEditorTools on _EditorPageState {
  Future<void> _clipFades() async {
    final clip = _selected;
    if (clip == null) return;
    _pause();
    final updated = await showClipFades(context, clip);
    if (!mounted || updated == null) return;
    _edit(() => _timeline.replaceClip(updated));
  }

  Future<void> _processSubject(bool background) async {
    final clip = _selected;
    if (clip == null) return;
    _pause();
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title:
            Text(background ? 'Remove person background' : 'Clean up speech'),
        content: Text(background
            ? 'Keep the person and make the background transparent. Put another video underneath to replace it. Processing stays on your device. Fine hair and fast movement can leave imperfect edges. This creates a larger transparent video and uses rendered preview for playback.'
            : 'Reduce steady hum, hiss and quiet background sounds with speech filtering. Music and other people speaking may remain. The original file is kept; use Undo to compare.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Process clip')),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    _updateUI(() {
      _busy = true;
      _progress = 0;
      _job = background ? 'Removing person background' : 'Cleaning speech';
    });
    File? output;
    var committed = false;
    try {
      final root = await getApplicationDocumentsDirectory();
      final media =
          await Directory('${root.path}/media').create(recursive: true);
      final service = SubjectProcessingService(_executor);
      final path = background
          ? await service.removeBackground(
              clip, media, await getTemporaryDirectory(), (value) {
              if (mounted) _updateUI(() => _progress = value);
            })
          : await service.cleanVoice(clip, media);
      output = File(path);
      if (!mounted) return;
      _edit(() => _timeline.replaceClip(background
          ? SubjectProcessingService.applyCutout(clip, path)
          : clip.copyWith(
              filePath: path,
              sourceLimit: clip.sourceEnd,
              personCutout: background || clip.personCutout,
              denoise: false,
            )));
      committed = true;
      _message(background
          ? 'Background removed. Play to prepare the transparent composition.'
          : 'Voice cleanup applied. Use Undo to compare.');
    } catch (error) {
      _message(error);
    } finally {
      if (!committed && output != null && await output.exists()) {
        await output.delete();
      }
      if (mounted) {
        _updateUI(() {
          _busy = false;
          _job = '';
          _progress = 0;
        });
      }
    }
  }

  Future<void> _showKeyframe(String id, Duration sourceTime) async {
    final clip = _timeline.clips.firstWhere((c) => c.id == id);
    final local = (sourceTime - clip.sourceStart) * (1 / clip.speed);
    _updateUI(() => _selectedId = id);
    _seek(clip.timelineStart + local);
    final remove = await showKeyframeActions(context, local);
    if (!mounted || remove != true) return;
    _edit(() {
      final current = _timeline.clips.firstWhere((c) => c.id == id);
      final remaining =
          current.keyframes.where((k) => k.sourceTime != sourceTime).toList();
      return _timeline.replaceClip(current.copyWith(
          keyframes: remaining,
          style: remaining.isEmpty ? current.styleAt(local) : current.style));
    });
  }

  Future<void> _recordVoiceover() async {
    _pause();
    final start = _timeline.playheadPosition;
    final root = await getApplicationDocumentsDirectory();
    final media = await Directory('${root.path}/media').create(recursive: true);
    if (!mounted) return;
    final path = await showVoiceover(context,
        '${media.path}/voice_${DateTime.now().microsecondsSinceEpoch}.m4a');
    if (path == null || !mounted) return;
    _updateUI(() {
      _busy = true;
      _job = 'Adding voiceover';
    });
    try {
      final source = await VideoImportService(_executor).importLocalAudio(path);
      if (!mounted) return;
      _edit(() => _timeline.addClip(VideoClip(
          id: 'voice_${DateTime.now().microsecondsSinceEpoch}',
          filePath: path,
          timelineStart: start,
          duration: source.duration,
          sourceLimit: source.duration,
          layerIndex: 0,
          isAudio: true,
          label: 'Voiceover')));
    } catch (error) {
      _message(error);
    } finally {
      if (mounted) {
        _updateUI(() {
          _busy = false;
          _job = '';
        });
      }
    }
  }

  Future<void> _extractAudio() async {
    final clip = _selected;
    if (clip == null || clip.isAudio || !clip.hasAudio) return;
    _pause();
    _updateUI(() {
      _busy = true;
      _job = 'Extracting audio';
    });
    File? output;
    var committed = false;
    try {
      final root = await getApplicationDocumentsDirectory();
      final media =
          await Directory('${root.path}/media').create(recursive: true);
      output = File(
          '${media.path}/audio_${DateTime.now().microsecondsSinceEpoch}.m4a');
      await _executor.execute(MediaCommand('ffmpeg', [
        '-n',
        '-i',
        clip.filePath,
        '-map',
        '0:a:0',
        '-vn',
        '-c:a',
        'aac',
        '-b:a',
        '192k',
        output.path
      ]));
      final source =
          await VideoImportService(_executor).importLocalAudio(output.path);
      if (!mounted) return;
      final audio = VideoClip(
          id: 'audio_${DateTime.now().microsecondsSinceEpoch}',
          filePath: output.path,
          timelineStart: clip.timelineStart,
          duration: clip.duration,
          sourceStart: clip.sourceStart,
          sourceLimit: source.duration,
          speed: clip.speed,
          volume: clip.volume,
          audioFadeIn: clip.audioFadeIn,
          audioFadeOut: clip.audioFadeOut,
          denoise: clip.denoise,
          layerIndex: 0,
          isAudio: true,
          label: 'Extracted audio');
      _edit(
          () => _timeline.replaceClip(clip.copyWith(volume: 0)).addClip(audio));
      committed = true;
    } catch (error) {
      _message(error);
    } finally {
      if (!committed && output != null && await output.exists()) {
        await output.delete();
      }
      if (mounted) {
        _updateUI(() {
          _busy = false;
          _job = '';
        });
      }
    }
  }

  Future<void> _importCaptions() async {
    _pause();
    final picked = await FilePicker.pickFiles(
        type: FileType.custom, allowedExtensions: ['srt']);
    if (picked.isEmpty || picked.single.path == null || !mounted) return;
    _updateUI(() {
      _busy = true;
      _job = 'Importing captions';
    });
    final created = <File>[];
    var committed = false;
    try {
      final file = File(picked.single.path!);
      if (await file.length() > 1000000) {
        throw const FormatException('Subtitle file is too large.');
      }
      final cues = SubtitleCue.parseSrt(await file.readAsString());
      final root = await getApplicationDocumentsDirectory();
      final service = OverlayAssetService(Directory('${root.path}/media'));
      final layer = _nextVisualLayer.clamp(0, 63);
      final origin = _timeline.playheadPosition;
      final clips = <VideoClip>[];
      for (final cue in cues) {
        final path = await service.text(cue.text, Colors.white);
        created.add(File(path));
        clips.add(VideoClip(
            id: 'caption_${DateTime.now().microsecondsSinceEpoch}_${clips.length}',
            filePath: path,
            timelineStart: origin + cue.start,
            duration: cue.end - cue.start,
            layerIndex: layer,
            isImage: true,
            hasAudio: false,
            label: 'Text: ${cue.text}',
            style: VisualStyle(x: .1, y: .73, width: .8, height: .2)));
      }
      if (!mounted) return;
      _edit(() => TimelineState(
          clips: [..._timeline.clips, ...clips],
          playheadPosition: _timeline.playheadPosition,
          output: _timeline.output,
          canvasWidth: _timeline.canvasWidth,
          canvasHeight: _timeline.canvasHeight));
      committed = true;
    } catch (error) {
      _message(error);
    } finally {
      if (!committed) {
        for (final file in created) {
          if (await file.exists()) await file.delete();
        }
      }
      if (mounted) {
        _updateUI(() {
          _busy = false;
          _job = '';
        });
      }
    }
  }

  Future<void> _multiSelect() async {
    _pause();
    final selected = <String>{if (_selectedId != null) _selectedId!};
    final action = await showDialog<String>(
        context: context,
        builder: (context) => StatefulBuilder(
            builder: (context, update) => AlertDialog(
                    title: Text('Select clips (${selected.length})'),
                    content: SizedBox(
                        width: 360,
                        height: 300,
                        child: ListView(children: [
                          for (final clip in _timeline.clips)
                            CheckboxListTile(
                                title: Text(clip.label.isEmpty
                                    ? clip.filePath.split(RegExp(r'[/\\]')).last
                                    : clip.label),
                                subtitle: Text(
                                    '${clip.isAudio ? 'Audio' : 'Video'} ${clip.layerIndex + 1} · ${clip.timelineStart.inMilliseconds / 1000}s'),
                                value: selected.contains(clip.id),
                                onChanged: (v) => update(() {
                                      if (v == true) {
                                        selected.add(clip.id);
                                      } else {
                                        selected.remove(clip.id);
                                      }
                                    })),
                        ])),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Cancel')),
                      TextButton(
                          onPressed: selected.isEmpty
                              ? null
                              : () => Navigator.pop(context, 'move'),
                          child: const Text('Move to playhead')),
                      TextButton(
                          onPressed: selected.isEmpty
                              ? null
                              : () => Navigator.pop(context, 'delete'),
                          child: const Text('Delete')),
                    ])));
    if (!mounted || action == null) return;
    _edit(() {
      if (action == 'delete') return _timeline.removeClips(selected);
      final first = _timeline.clips
          .where((c) => selected.contains(c.id))
          .map((c) => c.timelineStart)
          .reduce((a, b) => a < b ? a : b);
      final delta = _timeline.playheadPosition - first;
      return TimelineState(
          output: _timeline.output,
          canvasWidth: _timeline.canvasWidth,
          canvasHeight: _timeline.canvasHeight,
          playheadPosition: _timeline.playheadPosition,
          clips: [
            for (final clip in _timeline.clips)
              selected.contains(clip.id)
                  ? clip.copyWith(timelineStart: clip.timelineStart + delta)
                  : clip
          ]);
    });
  }

  Future<void> _mediaManager() async {
    _pause();
    final clips = List<VideoClip>.of(_timeline.clips);
    final choice = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
                title: const Text('Project media'),
                content: SizedBox(
                    width: 360,
                    height: 300,
                    child: ListView(children: [
                      for (final clip in clips)
                        ListTile(
                            title: Text(clip.label.isEmpty
                                ? clip.filePath.split(RegExp(r'[/\\]')).last
                                : clip.label),
                            subtitle: Text(File(clip.filePath).existsSync()
                                ? 'Available · tap to replace'
                                : 'Missing · tap to relink'),
                            trailing: const Icon(Icons.link),
                            onTap: () => Navigator.pop(context, clip.id)),
                    ])),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, 'cleanup'),
                      child: const Text('Clean unused imports')),
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Done')),
                ]));
    if (!mounted || choice == null) return;
    if (choice == 'cleanup') {
      await _cleanupMedia();
      return;
    }
    final clip = clips.firstWhere((c) => c.id == choice);
    final picked = await FilePicker.pickFiles(
        type: clip.isImage
            ? FileType.image
            : clip.isAudio
                ? FileType.audio
                : FileType.video);
    if (picked.isEmpty || picked.single.path == null || !mounted) return;
    _updateUI(() {
      _busy = true;
      _job = 'Relinking media';
    });
    File? imported;
    var committed = false;
    try {
      final root = await getApplicationDocumentsDirectory();
      final media =
          await Directory('${root.path}/media').create(recursive: true);
      final extension = (picked.single.extension ?? 'dat')
          .replaceAll(RegExp('[^a-zA-Z0-9]'), '');
      imported = await File(picked.single.path!).copy(
          '${media.path}/source_${DateTime.now().microsecondsSinceEpoch}.$extension');
      Duration? limit;
      if (clip.isImage) {
        final bytes = await imported.readAsBytes();
        final codec = await ui.instantiateImageCodec(bytes);
        try {
          final frame = await codec.getNextFrame();
          frame.image.dispose();
        } finally {
          codec.dispose();
        }
      } else {
        final service = VideoImportService(_executor);
        final source = clip.isAudio
            ? await service.importLocalAudio(imported.path)
            : await service.importLocalVideo(imported.path);
        limit = source.duration;
        if (limit < clip.sourceEnd || (clip.hasAudio && !source.hasAudio)) {
          throw ArgumentError(
              'Replacement must cover the existing source interval and include its audio stream.');
        }
      }
      if (!mounted) return;
      _previewKey = null;
      _edit(() => _timeline.replaceClip(
          clip.copyWith(filePath: imported!.path, sourceLimit: limit)));
      committed = true;
    } catch (error) {
      _message(error);
    } finally {
      if (!committed && imported != null && await imported.exists()) {
        await imported.delete();
      }
      if (mounted) {
        _updateUI(() {
          _busy = false;
          _job = '';
        });
      }
    }
  }

  Future<void> _cleanupMedia() async {
    _updateUI(() {
      _busy = true;
      _job = 'Checking unused media';
    });
    try {
      if (_dirty && !await _saveDraft()) return;
      final root = await getApplicationDocumentsDirectory();
      final repository = await _repository;
      final service =
          MediaCleanupService(Directory('${root.path}/media'), repository.root);
      final snapshots = [_timeline, ..._history.retainedStates];
      final candidates = await service.candidates(snapshots);
      if (!mounted) return;
      if (candidates.isEmpty) {
        _message('No unused imports to remove.');
        return;
      }
      var bytes = 0;
      for (final file in candidates) {
        bytes += await file.length();
      }
      if (!mounted) return;
      final approved = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
                  title: const Text('Delete unused imports?'),
                  content: Text(
                      '${candidates.length} unreferenced files · ${(bytes / 1048576).toStringAsFixed(1)} MB. Saved drafts, recovery copies and undo history are retained.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('Cancel')),
                    FilledButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('Delete unused'))
                  ]));
      if (approved != true || !mounted) return;
      final removed = await service.clean(
          [_timeline, ..._history.retainedStates],
          candidates.map((f) => f.path).toSet());
      _message('Removed $removed unused imports.');
    } catch (error) {
      _message('Cleanup stopped: $error');
    } finally {
      if (mounted) {
        _updateUI(() {
          _busy = false;
          _job = '';
        });
      }
    }
  }

  VideoClip _transformed(VideoClip clip, VisualStyle style) => clip
          .keyframes.isEmpty
      ? clip.copyWith(style: style)
      : clip.keyframeAt(_timeline.playheadPosition - clip.timelineStart, style);

  Future<void> _keyframes() async {
    final clip = _selected;
    if (clip == null || clip.isAudio) return;
    _pause();
    final local = _timeline.playheadPosition - clip.timelineStart;
    final action =
        await showKeyframeEditor(context, clip, local, _timeline.output.fps);
    if (!mounted || action == null) return;
    if (action.startsWith('seek:')) {
      final source = Duration(microseconds: int.parse(action.substring(5)));
      final target =
          clip.timelineStart + (source - clip.sourceStart) * (1 / clip.speed);
      _seek(target < Duration.zero ? Duration.zero : target);
      return;
    }
    _edit(() {
      var current = clip;
      if (action == 'clear') {
        return _timeline.replaceClip(
            clip.copyWith(style: clip.styleAt(local), keyframes: []));
      }
      if (action.startsWith('remove:')) {
        final time = Duration(microseconds: int.parse(action.substring(7)));
        final remaining =
            clip.keyframes.where((k) => k.sourceTime != time).toList();
        return _timeline.replaceClip(clip.copyWith(
            keyframes: remaining,
            style: remaining.isEmpty
                ? clip.styleAt((time - clip.sourceStart) * (1 / clip.speed))
                : clip.style));
      }
      if (local < Duration.zero || local >= clip.duration) {
        throw ArgumentError('Place the playhead inside the clip.');
      }
      if (clip.keyframes.isEmpty && local > Duration.zero) {
        current = clip.keyframeAt(Duration.zero, clip.style);
      }
      return _timeline
          .replaceClip(current.keyframeAt(local, clip.styleAt(local)));
    });
  }
}
