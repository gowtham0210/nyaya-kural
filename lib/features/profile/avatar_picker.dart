import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/widgets/buttons.dart';

/// The most the server accepts for a profile picture (it checks too).
const avatarMaxBytes = 2 * 1024 * 1024;

/// A picture chosen from the gallery, before it is uploaded.
class PickedAvatar {
  const PickedAvatar(this.bytes, this.name);
  final Uint8List bytes;
  final String name;
}

/// Opens the gallery. The picture is scaled down to at most 768 px so uploads stay small. Null when the learner cancels.
/// Tests replace this so no real gallery opens.
final avatarPickerProvider = Provider<Future<PickedAvatar?> Function()>((ref) {
  return () async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 768, maxHeight: 768, imageQuality: 88);
    if (x == null) return null;
    return PickedAvatar(await x.readAsBytes(), x.name);
  };
});

/// The real type of a picture from its first bytes (`jpeg`, `png`, `webp`), or null for anything else (GIF, SVG, HEIC, text ...).
String? sniffAvatarType(Uint8List b) {
  if (b.length < 12) return null;
  if (b[0] == 0xff && b[1] == 0xd8 && b[2] == 0xff) return 'jpeg';
  if (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4e && b[3] == 0x47 && b[4] == 0x0d && b[5] == 0x0a && b[6] == 0x1a && b[7] == 0x0a) return 'png';
  if (String.fromCharCodes(b.sublist(0, 4)) == 'RIFF' && String.fromCharCodes(b.sublist(8, 12)) == 'WEBP') return 'webp';
  return null;
}

/// Why a picked picture cannot be used, in words for the learner, or null when it is fine.
String? avatarProblem(Uint8List b) {
  if (b.isEmpty) return "That picture couldn't be read. Choose another.";
  if (sniffAvatarType(b) == null) return 'Use a JPEG, PNG or WebP picture.';
  if (b.length > avatarMaxBytes) return 'That picture is too large. Choose one under 2 MB.';
  return null;
}

/// Shows the chosen picture in a circle and asks whether to use it. True to upload, false (or dismissed) to cancel.
Future<bool> confirmAvatar(BuildContext context, Uint8List bytes) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      final p = ctx.p;
      return Dialog(
        backgroundColor: p.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Use this picture?', style: AppText.h2(color: p.ink)),
            const SizedBox(height: 16),
            Container(
              width: 168,
              height: 168,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: AppColors.yellow, width: 3)),
              child: Image.memory(bytes, key: const Key('avatar-preview'), fit: BoxFit.cover, errorBuilder: (_, _, _) => Center(child: Text('Preview unavailable', style: AppText.small(color: p.muted)))),
            ),
            const SizedBox(height: 8),
            Text('This is how it will look on your profile, in the Arena and in battles.', textAlign: TextAlign.center, style: AppText.small(color: p.muted, w: FontWeight.w400)),
            const SizedBox(height: 18),
            AppButton('Use this picture', onPressed: () => Navigator.pop(ctx, true)),
            const SizedBox(height: 6),
            TextLink('Cancel', onTap: () => Navigator.pop(ctx, false)),
          ]),
        ),
      );
    },
  );
  return ok ?? false;
}
