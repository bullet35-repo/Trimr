import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import '../../editor/presentation/editor_page.dart';
import '../../editor/data/media_visual_service.dart';
import '../../projects/data/project_repository.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, this.loadProjects, this.repository});
  final Future<List<SavedProject>> Function()? loadProjects;
  final ProjectRepository? repository;
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late Future<List<SavedProject>> _projects = _load();
  final _draftsKey = GlobalKey();
  String? _cachePath;
  bool _deleting = false;
  Future<ProjectRepository> get _repository async {
    if (widget.repository != null) return widget.repository!;
    final root = await getApplicationDocumentsDirectory();
    return ProjectRepository(Directory('${root.path}/projects'));
  }

  Future<List<SavedProject>> _load() async {
    if (widget.loadProjects != null) return widget.loadProjects!();
    if (widget.repository == null) {
      _cachePath = '${(await getTemporaryDirectory()).path}/timeline_visuals';
    }
    final repository = await _repository;
    final result = <SavedProject>[];
    for (final project in await repository.list()) {
      try {
        result.add(await repository.load(project.id));
      } catch (_) {
        /* Other drafts remain available if one cannot be recovered. */
      }
    }
    return result;
  }

  Future<void> _open([SavedProject? project]) async {
    if (_deleting) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => EditorPage(initialProject: project)));
    if (mounted) {
      setState(() {
        _projects = _load();
      });
    }
  }

  Future<void> _projectActions(SavedProject project) async {
    if (_deleting) return;
    final action = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (context) => SafeArea(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(
                  title: Text(project.name,
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: const Text('Project actions')),
              ListTile(
                  leading: const Icon(Icons.movie_outlined),
                  title: const Text('Open project'),
                  onTap: () => Navigator.pop(context, 'open')),
              ListTile(
                  leading:
                      const Icon(Icons.delete_outline, color: Colors.redAccent),
                  title: const Text('Delete project',
                      style: TextStyle(color: Colors.redAccent)),
                  onTap: () => Navigator.pop(context, 'delete')),
              const SizedBox(height: 12),
            ])));
    if (!mounted || action == null) return;
    if (action == 'open') {
      await _open(project);
      return;
    }
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
                title: const Text('Delete project?'),
                content: Text(
                    '“${project.name}” will be removed from your saved projects. Imported media and exported videos will stay on your device.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Cancel')),
                  FilledButton(
                      style: FilledButton.styleFrom(
                          backgroundColor: Colors.redAccent,
                          foregroundColor: Colors.white),
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Delete'))
                ]));
    if (!mounted || confirmed != true) return;
    setState(() => _deleting = true);
    try {
      await (await _repository).delete(project.id);
      if (!mounted) return;
      setState(() {
        _projects = _load();
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Project deleted')));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not delete project: $error')));
      }
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  String? _cover(SavedProject project) {
    for (final clip in project.state.clips.where((c) => !c.isAudio)) {
      if (clip.isImage && File(clip.filePath).existsSync()) {
        return clip.filePath;
      }
      final candidate =
          '$_cachePath/${MediaVisualService.key(clip).replaceAll(RegExp('[^a-zA-Z0-9_-]'), '_')}_0.jpg';
      if (_cachePath != null && File(candidate).existsSync()) return candidate;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
            child: RefreshIndicator(
          onRefresh: () async {
            setState(() {
              _projects = _load();
            });
            await _projects;
          },
          child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(
                    child: Container(
                        padding: const EdgeInsets.fromLTRB(24, 24, 24, 28),
                        decoration: const BoxDecoration(
                            gradient: RadialGradient(
                                center: Alignment.topRight,
                                radius: 1.5,
                                colors: [
                              Color(0xff154b55),
                              Color(0xff12232e),
                              Color(0xff101114)
                            ])),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(children: [
                                ClipRRect(
                                    borderRadius: BorderRadius.circular(12),
                                    child: Image.asset(
                                        'assets/branding/logo.png',
                                        width: 42,
                                        height: 42,
                                        fit: BoxFit.cover)),
                                const SizedBox(width: 12),
                                const Expanded(
                                    child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerLeft,
                                        child: Text('Trimr',
                                            style: TextStyle(
                                                fontSize: 25,
                                                fontWeight: FontWeight.w700,
                                                letterSpacing: -1)))),
                                const SizedBox(width: 12),
                                Flexible(
                                    flex: 2,
                                    child: Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 12, vertical: 6),
                                        decoration: BoxDecoration(
                                            color: Colors.white
                                                .withValues(alpha: .06),
                                            borderRadius:
                                                BorderRadius.circular(30)),
                                        child: const FittedBox(
                                            fit: BoxFit.scaleDown,
                                            child: Text('YOUR CREATIVE SPACE',
                                                style: TextStyle(
                                                    fontSize: 9,
                                                    letterSpacing: 1.2,
                                                    color:
                                                        Color(0xffb9d4d6)))))),
                              ]),
                              const SizedBox(height: 32),
                              const Text('Your next story\nstarts here.',
                                  style: TextStyle(
                                      fontSize: 36,
                                      height: 1.08,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -1.4)),
                              const SizedBox(height: 12),
                              const Text(
                                  'A little footage. A fresh perspective. All yours.',
                                  style: TextStyle(
                                      color: Color(0xffa8b9c0), height: 1.5)),
                              const SizedBox(height: 24),
                              Material(
                                  color: const Color(0xff66e2d5),
                                  borderRadius: BorderRadius.circular(24),
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                      onTap: () => _open(),
                                      child: Padding(
                                          padding: const EdgeInsets.all(22),
                                          child: Row(children: [
                                            Container(
                                                width: 54,
                                                height: 54,
                                                decoration: BoxDecoration(
                                                    color:
                                                        const Color(0xff102b2b),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            18)),
                                                child: const Icon(Icons.add,
                                                    size: 30,
                                                    color: Color(0xff66e2d5))),
                                            const SizedBox(width: 16),
                                            const Expanded(
                                                child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                  Text('New video',
                                                      style: TextStyle(
                                                          color:
                                                              Color(0xff102b2b),
                                                          fontSize: 22,
                                                          fontWeight:
                                                              FontWeight.w700)),
                                                  SizedBox(height: 4),
                                                  Text(
                                                      'Make room for your next idea',
                                                      style: TextStyle(
                                                          color:
                                                              Color(0xff285858),
                                                          fontSize: 12)),
                                                ])),
                                            const Icon(Icons.north_east,
                                                color: Color(0xff102b2b)),
                                          ])))),
                              const SizedBox(height: 12),
                              TextButton.icon(
                                  onPressed: () => Scrollable.ensureVisible(
                                      _draftsKey.currentContext!,
                                      duration:
                                          const Duration(milliseconds: 300)),
                                  icon: const Icon(Icons.folder_open_outlined,
                                      size: 18),
                                  label:
                                      const Text('Continue a saved project')),
                            ]))),
                SliverPadding(
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
                    sliver: SliverToBoxAdapter(
                        child: Column(
                            key: _draftsKey,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                          const Row(children: [
                            Expanded(
                                child: Text('Recent projects',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: 21,
                                        fontWeight: FontWeight.w600))),
                            Icon(Icons.grid_view_rounded,
                                size: 18, color: Colors.white38)
                          ]),
                          const SizedBox(height: 6),
                          const Text('Pick up where you left off.',
                              style: TextStyle(
                                  color: Colors.white54, fontSize: 13)),
                          const SizedBox(height: 20),
                          FutureBuilder<List<SavedProject>>(
                              future: _projects,
                              builder: (context, snapshot) {
                                if (snapshot.connectionState !=
                                    ConnectionState.done) {
                                  return const Padding(
                                      padding: EdgeInsets.all(32),
                                      child: Center(
                                          child: CircularProgressIndicator()));
                                }
                                if (snapshot.hasError) {
                                  return _EmptyDrafts(
                                      title: 'Couldn’t load your projects',
                                      subtitle:
                                          'Your files are still on this device. Try loading them again.',
                                      button: 'Try again',
                                      onPressed: () => setState(() {
                                            _projects = _load();
                                          }));
                                }
                                final projects = snapshot.data ?? [];
                                if (projects.isEmpty) {
                                  return _EmptyDrafts(
                                      title: 'A fresh timeline awaits',
                                      subtitle:
                                          'Create your first video. Your saved projects will appear here.',
                                      button: 'Create a video',
                                      onPressed: () => _open());
                                }
                                return LayoutBuilder(
                                    builder: (context, bounds) => GridView.builder(
                                        shrinkWrap: true,
                                        physics:
                                            const NeverScrollableScrollPhysics(),
                                        itemCount: projects.length,
                                        gridDelegate:
                                            SliverGridDelegateWithFixedCrossAxisCount(
                                                crossAxisCount:
                                                    bounds.maxWidth >= 700
                                                        ? 3
                                                        : 2,
                                                crossAxisSpacing: 14,
                                                mainAxisSpacing: 18,
                                                mainAxisExtent: 190),
                                        itemBuilder: (context, index) =>
                                            _ProjectCard(
                                                project: projects[index],
                                                cover: _cover(projects[index]),
                                                onLongPress: () =>
                                                    _projectActions(
                                                        projects[index]),
                                                onTap: () =>
                                                    _open(projects[index]))));
                              }),
                        ]))),
              ]),
        )),
      );
}

class _EmptyDrafts extends StatelessWidget {
  const _EmptyDrafts(
      {required this.title,
      required this.subtitle,
      required this.button,
      required this.onPressed});
  final String title, subtitle, button;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
          color: const Color(0xff191d22),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: Colors.white10)),
      child: Column(children: [
        const Icon(Icons.movie_creation_outlined,
            size: 36, color: Color(0xff66e2d5)),
        const SizedBox(height: 14),
        Text(title,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 17)),
        const SizedBox(height: 8),
        Text(subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white54, height: 1.5)),
        const SizedBox(height: 12),
        TextButton(onPressed: onPressed, child: Text(button))
      ]));
}

class _ProjectCard extends StatelessWidget {
  const _ProjectCard(
      {required this.project,
      required this.cover,
      required this.onTap,
      required this.onLongPress});
  final SavedProject project;
  final String? cover;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  @override
  Widget build(BuildContext context) {
    final seconds = project.state.duration.inSeconds;
    final time =
        '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
    return Material(
        color: Colors.transparent,
        child: InkWell(
            onTap: onTap,
            onLongPress: onLongPress,
            borderRadius: BorderRadius.circular(18),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                  child: Container(
                      width: double.infinity,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(18),
                          gradient: const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [Color(0xff254b52), Color(0xff202c3e)])),
                      child: Stack(fit: StackFit.expand, children: [
                        if (cover != null)
                          Image.file(File(cover!),
                              fit: BoxFit.cover,
                              errorBuilder: (_, error, stack) => const Center(
                                  child: Icon(Icons.movie_outlined,
                                      size: 32, color: Colors.white38)))
                        else
                          const Center(
                              child: Icon(Icons.movie_outlined,
                                  size: 32, color: Colors.white38)),
                        const DecoratedBox(
                            decoration: BoxDecoration(
                                gradient: LinearGradient(
                                    begin: Alignment.center,
                                    end: Alignment.bottomCenter,
                                    colors: [
                              Colors.transparent,
                              Colors.black54
                            ]))),
                        Positioned(
                            bottom: 10,
                            left: 10,
                            child: Text(time,
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600))),
                        if (project.missingFiles.isNotEmpty)
                          const Positioned(
                              top: 10,
                              right: 10,
                              child: Icon(Icons.link_off,
                                  color: Colors.amber, size: 18)),
                      ]))),
              const SizedBox(height: 10),
              Text(project.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(
                  '${project.state.clips.length} clips · ${project.state.canvasWidth}:${project.state.canvasHeight}',
                  style: const TextStyle(color: Colors.white38, fontSize: 11)),
            ])));
  }
}
