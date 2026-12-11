import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;

import '../theme/borla_theme.dart';

class Uploads {
  Uploads._();

  static Future<String> upload(File file, String folder) async {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? 'anon';
    final ref = FirebaseStorage.instance
        .ref()
        .child('$folder/${uid}_${DateTime.now().millisecondsSinceEpoch}${p.extension(file.path)}');
    await ref.putFile(file);
    return ref.getDownloadURL();
  }

  /// Camera / gallery chooser. Returns null if cancelled.
  static Future<File?> pick(BuildContext context, {bool cameraFirst = false}) async {
    final src = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        decoration: const BoxDecoration(
          color: BorlaColors.paper,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_rounded, color: BorlaColors.forest),
              title: const Text('Take a photo', style: TextStyle(fontWeight: FontWeight.w800)),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_rounded, color: BorlaColors.forest),
              title: const Text('Choose from gallery', style: TextStyle(fontWeight: FontWeight.w800)),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (src == null) return null;
    final x = await ImagePicker().pickImage(source: src, imageQuality: 72, maxWidth: 1600);
    return x == null ? null : File(x.path);
  }
}
