import 'package:flutter/material.dart';

Future<bool?> showKeyframeActions(BuildContext context, Duration local) =>
    showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.diamond, color: Color(0xffffc857)),
            title: const Text('Keyframe selected'),
            subtitle: Text(
                '${(local.inMicroseconds / 1000000).toStringAsFixed(2)} s into clip'),
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline),
            title: const Text('Remove keyframe'),
            onTap: () => Navigator.pop(context, true),
          ),
          ListTile(
            leading: const Icon(Icons.check),
            title: const Text('Keep keyframe'),
            onTap: () => Navigator.pop(context, false),
          ),
        ]),
      ),
    );
