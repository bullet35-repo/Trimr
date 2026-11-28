import 'dart:async';
import 'package:flutter/material.dart';
import 'package:record/record.dart';

Future<String?> showVoiceover(BuildContext context, String path) =>
    showModalBottomSheet<String>(
        context: context,
        isDismissible: false,
        enableDrag: false,
        showDragHandle: true,
        builder: (_) => _VoiceoverSheet(path: path));

class _VoiceoverSheet extends StatefulWidget {
  const _VoiceoverSheet({required this.path});
  final String path;
  @override
  State<_VoiceoverSheet> createState() => _VoiceoverSheetState();
}

class _VoiceoverSheetState extends State<_VoiceoverSheet>
    with WidgetsBindingObserver {
  final _recorder = AudioRecorder();
  final _clock = Stopwatch();
  Timer? _timer;
  bool _recording = false, _working = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _recording && !_working) {
      unawaited(_stop(false));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    unawaited(_recorder.dispose());
    super.dispose();
  }

  Future<void> _start() async {
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      if (!await _recorder.hasPermission()) {
        throw StateError('Microphone permission was denied.');
      }
      if (!mounted) return;
      await _recorder.start(
          const RecordConfig(
              encoder: AudioEncoder.aacLc, sampleRate: 48000, numChannels: 1),
          path: widget.path);
      _clock
        ..reset()
        ..start();
      if (mounted) setState(() => _recording = true);
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _stop(bool save) async {
    setState(() => _working = true);
    _timer?.cancel();
    _clock.stop();
    try {
      String? path;
      if (save) {
        path = await _recorder.stop();
      } else {
        await _recorder.cancel();
      }
      if (mounted) Navigator.pop(context, path);
    } catch (error) {
      if (mounted) {
        setState(() {
          _working = false;
          _error = '$error';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !_recording && !_working,
      child: SafeArea(
          child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('Voiceover', style: TextStyle(fontSize: 22)),
                Text(_recording
                    ? 'Recording · ${_clock.elapsed.inSeconds} s'
                    : 'Record from the current playhead'),
                if (_error != null)
                  Text(_error!,
                      style: const TextStyle(color: Colors.redAccent)),
                const SizedBox(height: 16),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  TextButton(
                      onPressed: _working ? null : () => _stop(false),
                      child: const Text('Cancel')),
                  FilledButton.icon(
                      onPressed: _working
                          ? null
                          : _recording
                              ? () => _stop(true)
                              : _start,
                      icon: Icon(_recording ? Icons.stop : Icons.mic),
                      label:
                          Text(_recording ? 'Stop & add' : 'Start recording')),
                ])
              ]))));
}
