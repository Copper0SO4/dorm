import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class ClipboardImageException implements Exception {
  const ClipboardImageException(this.message);

  final String message;

  @override
  String toString() => message;
}

class ClipboardImageData {
  const ClipboardImageData({
    required this.bytes,
    required this.name,
    required this.mime,
  });

  final Uint8List bytes;
  final String name;
  final String mime;
}

/// Reads image bytes from the desktop system clipboard (Linux Wayland/X11
/// and Windows), supporting both direct image buffers (e.g. screenshots) and
/// copied image files (`text/uri-list` / Windows FileDropList).
class ClipboardImageService {
  const ClipboardImageService();

  bool get supportsClipboardImage => Platform.isLinux || Platform.isWindows;

  Future<ClipboardImageData> readClipboardImage() async {
    if (!supportsClipboardImage) {
      throw const ClipboardImageException('当前平台请使用「添加截图」选择图片文件');
    }
    if (Platform.isWindows) {
      final result = await _readWindowsClipboardImage();
      if (result == null) {
        throw const ClipboardImageException('剪贴板里没有图片，请先截图或复制图片文件后再试');
      }
      return result;
    }
    if (Platform.isLinux) {
      final result = await _readLinuxClipboardImage();
      if (result == null) {
        throw const ClipboardImageException(
          '剪贴板里没有图片（或未安装 wl-paste / xclip）',
        );
      }
      return result;
    }
    throw const ClipboardImageException('当前平台暂不支持剪贴板图片');
  }

  Future<ClipboardImageData?> tryReadClipboardImage() async {
    if (!supportsClipboardImage) return null;
    try {
      return await readClipboardImage();
    } on ClipboardImageException {
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<ClipboardImageData?> _readWindowsClipboardImage() async {
    final tempDir = await Directory.systemTemp.createTemp('dorm-clip-img-');
    final imgPath = '${tempDir.path}${Platform.pathSeparator}clipboard.png';
    try {
      const script = r'''
Add-Type -AssemblyName System.Windows.Forms
$img = [System.Windows.Forms.Clipboard]::GetImage()
if ($null -ne $img) {
  $img.Save($env:DORM_CLIP_OUT, [System.Drawing.Imaging.ImageFormat]::Png)
  Write-Output "RAW"
  exit 0
}
$files = [System.Windows.Forms.Clipboard]::GetFileDropList()
if ($null -ne $files -and $files.Count -gt 0) {
  foreach ($f in $files) {
    if ($f -match '\.(png|jpe?g|webp|bmp)$' -and (Test-Path -LiteralPath $f)) {
      Write-Output "FILE:$f"
      exit 0
    }
  }
}
exit 2
''';
      final res = await Process.run(
        'powershell',
        ['-NoProfile', '-NonInteractive', '-Command', script],
        environment: {'DORM_CLIP_OUT': imgPath},
      ).timeout(const Duration(seconds: 10));
      if (res.exitCode != 0) return null;
      final out = (res.stdout as String).trim();
      if (out.startsWith('FILE:')) {
        final path = out.substring(5).trim();
        return await _readImageFile(path);
      }
      final file = File(imgPath);
      if (await file.exists() && await file.length() > 64) {
        return ClipboardImageData(
          bytes: await file.readAsBytes(),
          name: '剪贴板截图.png',
          mime: 'image/png',
        );
      }
      return null;
    } finally {
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    }
  }

  Future<ClipboardImageData?> _readLinuxClipboardImage() async {
    final preferWayland =
        Platform.environment['WAYLAND_DISPLAY']?.isNotEmpty == true;
    if (preferWayland) {
      final wayland = await _readWaylandClipboardImage();
      if (wayland != null) return wayland;
      return _readX11ClipboardImage();
    } else {
      final x11 = await _readX11ClipboardImage();
      if (x11 != null) return x11;
      return _readWaylandClipboardImage();
    }
  }

  static const _imageMimeEntries = <(String, String)>[
    ('image/png', 'png'),
    ('image/jpeg', 'jpg'),
    ('image/webp', 'webp'),
    ('image/bmp', 'bmp'),
  ];

  Future<ClipboardImageData?> _readWaylandClipboardImage() async {
    final types = await _runLines('wl-paste', ['--list-types']);
    if (types.isEmpty) return null;

    for (final (mime, ext) in _imageMimeEntries) {
      if (types.contains(mime)) {
        final bytes = await _runBytes('wl-paste', [
          '--no-newline',
          '--type',
          mime,
        ]);
        if (bytes != null) {
          return ClipboardImageData(
            bytes: bytes,
            name: '剪贴板截图.$ext',
            mime: mime,
          );
        }
      }
    }

    if (types.contains('text/uri-list')) {
      final lines = await _runLines('wl-paste', [
        '--no-newline',
        '--type',
        'text/uri-list',
      ]);
      final fromUri = await _readFirstImageFromUriLines(lines);
      if (fromUri != null) return fromUri;
    }
    return null;
  }

  Future<ClipboardImageData?> _readX11ClipboardImage() async {
    final types = await _runLines('xclip', [
      '-selection',
      'clipboard',
      '-t',
      'TARGETS',
      '-o',
    ]);
    if (types.isEmpty) return null;

    for (final (mime, ext) in _imageMimeEntries) {
      if (types.contains(mime)) {
        final bytes = await _runBytes('xclip', [
          '-selection',
          'clipboard',
          '-t',
          mime,
          '-o',
        ]);
        if (bytes != null) {
          return ClipboardImageData(
            bytes: bytes,
            name: '剪贴板截图.$ext',
            mime: mime,
          );
        }
      }
    }

    if (types.contains('text/uri-list')) {
      final lines = await _runLines('xclip', [
        '-selection',
        'clipboard',
        '-t',
        'text/uri-list',
        '-o',
      ]);
      final fromUri = await _readFirstImageFromUriLines(lines);
      if (fromUri != null) return fromUri;
    }
    return null;
  }

  Future<List<String>> _runLines(String exe, List<String> args) async {
    try {
      final res = await Process.run(
        exe,
        args,
        stdoutEncoding: utf8,
      ).timeout(const Duration(seconds: 3));
      if (res.exitCode != 0) return const [];
      return (res.stdout as String)
          .split(RegExp(r'\r?\n'))
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<Uint8List?> _runBytes(String exe, List<String> args) async {
    final tempDir = await Directory.systemTemp.createTemp('dorm-clip-img-');
    final outPath = '${tempDir.path}${Platform.pathSeparator}clipboard.bin';
    try {
      final proc = await Process.start(exe, args);
      final outFile = File(outPath).openWrite();
      await proc.stdout.pipe(outFile);
      final code = await proc.exitCode.timeout(const Duration(seconds: 6));
      final file = File(outPath);
      if (code == 0 && await file.exists() && await file.length() > 64) {
        return await file.readAsBytes();
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    }
  }

  Future<ClipboardImageData?> _readFirstImageFromUriLines(
    List<String> lines,
  ) async {
    for (final raw in lines) {
      if (raw.startsWith('#')) continue;
      String? filePath;
      if (raw.startsWith('file://')) {
        try {
          filePath = Uri.parse(raw).toFilePath();
        } catch (_) {
          continue;
        }
      } else if (raw.startsWith('/')) {
        filePath = raw;
      }
      if (filePath == null) continue;
      final img = await _readImageFile(filePath);
      if (img != null) return img;
    }
    return null;
  }

  Future<ClipboardImageData?> _readImageFile(String path) async {
    final lower = path.toLowerCase();
    String? mime;
    if (lower.endsWith('.png')) {
      mime = 'image/png';
    } else if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) {
      mime = 'image/jpeg';
    } else if (lower.endsWith('.webp')) {
      mime = 'image/webp';
    } else if (lower.endsWith('.bmp')) {
      mime = 'image/bmp';
    }
    if (mime == null) return null;
    final file = File(path);
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    if (bytes.length <= 64) return null;
    final name = path.split(RegExp(r'[/\\]')).last;
    return ClipboardImageData(
      bytes: bytes,
      name: name.isEmpty ? '剪贴板截图.png' : name,
      mime: mime,
    );
  }
}
