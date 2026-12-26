import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../models/models.dart';

enum SpeedTestPhase { idle, ping, download, upload, done, error }

class SpeedTestProgress {
  final SpeedTestPhase phase;
  final double progress; // 0..1
  final double currentMbps;
  final int pingMs;
  final int jitterMs;
  final double downloadMbps;
  final double uploadMbps;
  final String? errorMessage;

  const SpeedTestProgress({
    required this.phase,
    this.progress = 0,
    this.currentMbps = 0,
    this.pingMs = 0,
    this.jitterMs = 0,
    this.downloadMbps = 0,
    this.uploadMbps = 0,
    this.errorMessage,
  });
}

class SpeedTestService {
  static Future<SpeedTestResult> runRealTest({
    required void Function(SpeedTestProgress) onProgress,
    bool Function()? isCancelled,
  }) async {
    final client = http.Client();
    try {
      // 1) PING + JITTER
      onProgress(const SpeedTestProgress(phase: SpeedTestPhase.ping, progress: 0.05));
      final samples = <int>[];
      final pingUri = Uri.parse('https://speed.cloudflare.com/__down?bytes=0');
      for (var i = 0; i < 4; i++) {
        if (isCancelled?.call() == true) throw _CancelledException();
        final sw = Stopwatch()..start();
        try {
          await client.head(pingUri).timeout(const Duration(seconds: 4));
          sw.stop();
          samples.add(sw.elapsedMilliseconds);
        } catch (_) {
          // fallback try google generate_204
          final sw2 = Stopwatch()..start();
          await client
              .head(Uri.parse('https://www.google.com/generate_204'))
              .timeout(const Duration(seconds: 4));
          sw2.stop();
          samples.add(sw2.elapsedMilliseconds);
        }
        onProgress(SpeedTestProgress(
          phase: SpeedTestPhase.ping,
          progress: 0.05 + (i + 1) * 0.05,
          pingMs: samples.isEmpty ? 0 : samples.reduce(min),
        ));
      }

      final pingMs = samples.isEmpty ? 0 : samples.reduce(min);
      int jitterMs = 0;
      if (samples.length >= 2) {
        var diffSum = 0;
        for (var i = 1; i < samples.length; i++) {
          diffSum += (samples[i] - samples[i - 1]).abs();
        }
        jitterMs = (diffSum / (samples.length - 1)).round();
      }

      // 2) DOWNLOAD (stream up to 8 MB or 7 seconds)
      onProgress(SpeedTestProgress(
        phase: SpeedTestPhase.download,
        progress: 0.28,
        pingMs: pingMs,
        jitterMs: jitterMs,
      ));

      const downloadTargetBytes = 8 * 1024 * 1024;
      final dlReq = http.Request(
        'GET',
        Uri.parse('https://speed.cloudflare.com/__down?bytes=$downloadTargetBytes'),
      );
      final dlRes = await client.send(dlReq).timeout(const Duration(seconds: 8));
      var receivedBytes = 0;
      final dlSw = Stopwatch()..start();
      double latestDlMbps = 0;

      await for (final chunk in dlRes.stream) {
        if (isCancelled?.call() == true) throw _CancelledException();
        receivedBytes += chunk.length;
        final secs = dlSw.elapsedMilliseconds / 1000.0;
        if (secs > 0.15) {
          latestDlMbps = (receivedBytes * 8) / (secs * 1000000.0);
          final p = (0.28 + (receivedBytes / downloadTargetBytes) * 0.36).clamp(0.28, 0.64);
          onProgress(SpeedTestProgress(
            phase: SpeedTestPhase.download,
            progress: p,
            currentMbps: latestDlMbps,
            downloadMbps: latestDlMbps,
            pingMs: pingMs,
            jitterMs: jitterMs,
          ));
        }
        if (dlSw.elapsedMilliseconds >= 8000) break;
      }
      dlSw.stop();
      final totalDlSecs = max(dlSw.elapsedMilliseconds / 1000.0, 0.1);
      final finalDownloadMbps = (receivedBytes * 8) / (totalDlSecs * 1000000.0);

      // 3) UPLOAD (2.5 MB POST payload)
      onProgress(SpeedTestProgress(
        phase: SpeedTestPhase.upload,
        progress: 0.66,
        pingMs: pingMs,
        jitterMs: jitterMs,
        downloadMbps: finalDownloadMbps,
      ));

      const uploadSize = 2 * 1024 * 1024;
      final payload = Uint8List(uploadSize);
      final ulSw = Stopwatch()..start();
      final ulFuture = client
          .post(
            Uri.parse('https://speed.cloudflare.com/__up'),
            headers: {'Content-Type': 'application/octet-stream'},
            body: payload,
          )
          .timeout(const Duration(seconds: 12));

      // Gentle UI progress while upload runs
      var ulTicks = 0;
      final ticker = Timer.periodic(const Duration(milliseconds: 250), (_) {
        ulTicks++;
        final elapsed = max(ulSw.elapsedMilliseconds / 1000.0, 0.2);
        final est = (uploadSize * 8 * min(ulTicks / 10.0, 0.9)) / (elapsed * 1000000.0);
        onProgress(SpeedTestProgress(
          phase: SpeedTestPhase.upload,
          progress: (0.66 + ulTicks * 0.025).clamp(0.66, 0.94),
          currentMbps: est,
          downloadMbps: finalDownloadMbps,
          uploadMbps: est,
          pingMs: pingMs,
          jitterMs: jitterMs,
        ));
      });

      try {
        await ulFuture;
      } finally {
        ticker.cancel();
      }
      ulSw.stop();
      final totalUlSecs = max(ulSw.elapsedMilliseconds / 1000.0, 0.15);
      final finalUploadMbps = (uploadSize * 8) / (totalUlSecs * 1000000.0);

      final result = SpeedTestResult(
        id: 'spd_${DateTime.now().millisecondsSinceEpoch}',
        timestamp: DateTime.now(),
        downloadMbps: double.parse(finalDownloadMbps.toStringAsFixed(1)),
        uploadMbps: double.parse(finalUploadMbps.toStringAsFixed(1)),
        pingMs: pingMs,
        jitterMs: jitterMs,
        serverName: 'Cloudflare Edge',
        isDemo: false,
      );

      onProgress(SpeedTestProgress(
        phase: SpeedTestPhase.done,
        progress: 1,
        pingMs: pingMs,
        jitterMs: jitterMs,
        downloadMbps: result.downloadMbps,
        uploadMbps: result.uploadMbps,
      ));

      return result;
    } finally {
      client.close();
    }
  }

  static Future<SpeedTestResult> runSimulatedTest({
    required void Function(SpeedTestProgress) onProgress,
    bool Function()? isCancelled,
  }) async {
    final rng = Random();
    final targetPing = 22 + rng.nextInt(24);
    final jitter = 2 + rng.nextInt(6);
    final targetDown = 26.0 + rng.nextDouble() * 14.0;
    final targetUp = 3.2 + rng.nextDouble() * 3.8;

    for (var i = 1; i <= 4; i++) {
      if (isCancelled?.call() == true) throw _CancelledException();
      await Future.delayed(const Duration(milliseconds: 220));
      onProgress(SpeedTestProgress(
        phase: SpeedTestPhase.ping,
        progress: i * 0.06,
        pingMs: targetPing,
        jitterMs: jitter,
      ));
    }

    for (var i = 1; i <= 12; i++) {
      if (isCancelled?.call() == true) throw _CancelledException();
      await Future.delayed(const Duration(milliseconds: 160));
      final wave = (targetDown * (0.4 + 0.6 * (i / 12.0))) + (rng.nextDouble() - 0.5) * 3.2;
      onProgress(SpeedTestProgress(
        phase: SpeedTestPhase.download,
        progress: 0.24 + (i / 12.0) * 0.38,
        currentMbps: wave.clamp(1.0, 99.0),
        downloadMbps: wave.clamp(1.0, 99.0),
        pingMs: targetPing,
        jitterMs: jitter,
      ));
    }

    for (var i = 1; i <= 10; i++) {
      if (isCancelled?.call() == true) throw _CancelledException();
      await Future.delayed(const Duration(milliseconds: 150));
      final wave = (targetUp * (0.35 + 0.65 * (i / 10.0))) + (rng.nextDouble() - 0.5) * 0.8;
      onProgress(SpeedTestProgress(
        phase: SpeedTestPhase.upload,
        progress: 0.62 + (i / 10.0) * 0.36,
        currentMbps: wave.clamp(0.5, 40.0),
        downloadMbps: targetDown,
        uploadMbps: wave.clamp(0.5, 40.0),
        pingMs: targetPing,
        jitterMs: jitter,
      ));
    }

    final result = SpeedTestResult(
      id: 'spd_${DateTime.now().millisecondsSinceEpoch}',
      timestamp: DateTime.now(),
      downloadMbps: double.parse(targetDown.toStringAsFixed(1)),
      uploadMbps: double.parse(targetUp.toStringAsFixed(1)),
      pingMs: targetPing,
      jitterMs: jitter,
      serverName: 'محاكاة تجريبية',
      isDemo: true,
    );

    onProgress(SpeedTestProgress(
      phase: SpeedTestPhase.done,
      progress: 1,
      pingMs: targetPing,
      jitterMs: jitter,
      downloadMbps: result.downloadMbps,
      uploadMbps: result.uploadMbps,
    ));

    return result;
  }
}

class _CancelledException implements Exception {}
