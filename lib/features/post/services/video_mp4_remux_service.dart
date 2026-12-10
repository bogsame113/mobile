import 'dart:io';

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class VideoMp4RemuxException implements Exception {
  final String message;

  const VideoMp4RemuxException(this.message);

  @override
  String toString() => 'VideoMp4RemuxException: $message';
}

class VideoMp4RemuxService {
  static Future<String> _runRemux({
    required File sourceFile,
    required String outputPath,
    required List<String> mapArgs,
    required List<String> codecArgs,
  }) async {
    final session = await FFmpegKit.executeWithArguments([
      '-y',
      '-hide_banner',
      '-loglevel',
      'error',
      '-i',
      sourceFile.path,
      ...mapArgs,
      ...codecArgs,
      '-movflags',
      '+faststart',
      outputPath,
    ]);

    final returnCode = await session.getReturnCode();
    if (!ReturnCode.isSuccess(returnCode)) {
      return (await session.getOutput())?.trim() ?? '';
    }
    return '';
  }

  static Future<File> remuxToMp4(File sourceFile) async {
    final tempDir = await getTemporaryDirectory();
    final outputPath = p.join(
      tempDir.path,
      'veryfyd_upload_${DateTime.now().millisecondsSinceEpoch}.mp4',
    );

    var remuxError = await _runRemux(
      sourceFile: sourceFile,
      outputPath: outputPath,
      mapArgs: ['-map', '0:v:0', '-map', '0:a?'],
      codecArgs: ['-c', 'copy', '-dn', '-sn'],
    );

    if (remuxError.isNotEmpty) {
      remuxError = await _runRemux(
        sourceFile: sourceFile,
        outputPath: outputPath,
        mapArgs: ['-map', '0:v:0'],
        codecArgs: ['-c', 'copy', '-an', '-dn', '-sn'],
      );
    }

    if (remuxError.isNotEmpty) {
      throw VideoMp4RemuxException(remuxError);
    }

    final outputFile = File(outputPath);
    if (!outputFile.existsSync() || outputFile.lengthSync() == 0) {
      throw const VideoMp4RemuxException('ffmpeg output file was not created.');
    }

    return outputFile;
  }
}
