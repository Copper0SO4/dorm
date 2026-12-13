import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

class ClipboardImageException implements Exception {
  const ClipboardImageException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Reads PNG image bytes from the desktop system clipboard (Linux Wayland/X11
/// and Windows) so users can paste screenshots directly into AI Flash Note.
class ClipboardImageService {
  const ClipboardImageService();

  bool get supportsClipboardImage => Platform.isLinux || Platform.isWindows;

  Future<Uint8List> readClipboardImageBytes() async {
    if (!supportsClipboardImage) {
      throw const ClipboardImageException('当前平台请使用「添加截图」选择图片文件');
    }
    final tempDir = await Directory.systemTemp.createTemp('dorm-clip-img-');
    final imgPath = '${tempDir.path}${Platform.pathSeparator}clipboard.png';
    try {
      if (Platform.isWindows) {
        const script = r'''
Add-Type -AssemblyName System.Windows.Forms
$img = [System.Windows.Forms.Clipboard]::GetImage()
if ($null -eq $img) { exit 2 }
$img.Save($env:DORM_CLIP_OUT, [System.Drawing.Imaging.ImageFormat]::Png)
''';
        final res = await Process.run(
          'powershell',
          ['-NoProfile', '-NonInteractive', '-Command', script],
          environment: {'DORM_CLIP_OUT': imgPath},
        ).timeout(const Duration(seconds: 10));
        if (res.exitCode != 0 || !await File(imgPath).exists()) {
          throw const ClipboardImageException('剪贴板里没有图片，请先截图后再试');
        }
      } else if (Platform.isLinux) {
        final saved = await _saveLinuxClipboardPng(imgPath);
        if (!saved) {
          throw const ClipboardImageException(
            '剪贴板里没有图片（或未安装 wl-paste / xclip）',
          );
        }
      }
      return await File(imgPath).readAsBytes();
    } finally {
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    }
  }

  Future<Uint8List?> tryReadClipboardImageBytes() async {
    if (!supportsClipboardImage) return null;
    try {
      return await readClipboardImageBytes();
    } on ClipboardImageException {
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<bool> _saveLinuxClipboardPng(String outPath) async {
    Future<bool> tryCmd(String exe, List<String> args) async {
      try {
        final proc = await Process.start(exe, args);
        final outFile = File(outPath).openWrite();
        await proc.stdout.pipe(outFile);
        final code = await proc.exitCode.timeout(const Duration(seconds: 6));
        if (code == 0 &&
            await File(outPath).exists() &&
            await File(outPath).length() > 64) {
          return true;
        }
      } catch (_) {}
      return false;
    }

    if (Platform.environment['WAYLAND_DISPLAY']?.isNotEmpty == true) {
      if (await tryCmd('wl-paste', ['--no-newline', '--type', 'image/png'])) {
        return true;
      }
    }
    if (await tryCmd('xclip', [
      '-selection',
      'clipboard',
      '-t',
      'image/png',
      '-o',
    ])) {
      return true;
    }
    if (await tryCmd('wl-paste', ['--no-newline', '--type', 'image/png'])) {
      return true;
    }
    return false;
  }
}
