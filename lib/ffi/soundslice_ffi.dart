import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import '../models/project_models.dart';

/// Zero-dependency C allocator bridge for dart:ffi string marshaling.
class _CAllocator {
  _CAllocator() {
    final lib = DynamicLibrary.process();
    _calloc = lib.lookupFunction<Pointer<Void> Function(Size, Size),
        Pointer<Void> Function(int, int)>('calloc');
    _free = lib.lookupFunction<Void Function(Pointer<Void>),
        void Function(Pointer<Void>)>('free');
  }

  late final Pointer<Void> Function(int, int) _calloc;
  late final void Function(Pointer<Void>) _free;

  Pointer<Char> toNativeUtf8(String value) {
    final units = utf8.encode(value);
    final ptr = _calloc(units.length + 1, 1).cast<Uint8>();
    final view = ptr.asTypedList(units.length + 1);
    view.setAll(0, units);
    view[units.length] = 0;
    return ptr.cast<Char>();
  }

  String fromNativeUtf8(Pointer<Char> ptr) {
    if (ptr == nullptr) return '';
    final bytes = <int>[];
    final u8 = ptr.cast<Uint8>();
    var i = 0;
    while (u8[i] != 0) {
      bytes.add(u8[i]);
      i++;
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  void release(Pointer<NativeType> ptr) {
    if (ptr != nullptr) _free(ptr.cast<Void>());
  }
}

final class _NativeExportOptions extends Struct {
  @Int32()
  external int format;

  @Int32()
  external int sampleRate;

  @Int32()
  external int bitrateKbps;

  @Int32()
  external int bitDepth;

  @Int32()
  external int channels;
}

/// Bridge to the shared C++ SoundSlice audio engine (`libsoundslice_engine`).
/// Falls back gracefully to headless Dart mode if the native binary isn't built
/// on the current host (for example during widget tests).
class SoundSliceNativeEngine {
  SoundSliceNativeEngine._(this._lib, this._enginePtr, this._alloc)
      : isNativeLoaded = _lib != null && _enginePtr != nullptr;

  final DynamicLibrary? _lib;
  final Pointer<Void> _enginePtr;
  final _CAllocator? _alloc;
  final bool isNativeLoaded;

  String get version {
    if (!isNativeLoaded || _lib == null || _alloc == null) {
      return 'dart-fallback';
    }
    final fn = _lib.lookupFunction<Pointer<Char> Function(),
        Pointer<Char> Function()>('ss_engine_version');
    return _alloc.fromNativeUtf8(fn());
  }

  bool get hasJuce {
    if (!isNativeLoaded || _lib == null) return false;
    final fn = _lib.lookupFunction<Int32 Function(), int Function()>(
        'ss_engine_has_juce');
    return fn() == 1;
  }

  bool get hasLame {
    if (!isNativeLoaded || _lib == null) return false;
    final fn = _lib.lookupFunction<Int32 Function(), int Function()>(
        'ss_engine_has_lame');
    return fn() == 1;
  }

  static SoundSliceNativeEngine tryOpen({
    int sampleRate = 44100,
    int maxTracks = 8,
  }) {
    final candidates = <String>[
      if (Platform.isAndroid) 'libsoundslice_engine.so',
      if (Platform.isLinux) ...[
        '${Directory.current.path}/native/engine/build/libsoundslice_engine.so',
        'libsoundslice_engine.so',
      ],
      if (Platform.isIOS) '',
    ];

    for (final path in candidates) {
      try {
        final lib = path.isEmpty
            ? DynamicLibrary.process()
            : DynamicLibrary.open(path);
        final create = lib.lookupFunction<
            Pointer<Void> Function(Int32, Int32),
            Pointer<Void> Function(int, int)>('ss_engine_create');
        final ptr = create(sampleRate, maxTracks);
        if (ptr != nullptr) {
          return SoundSliceNativeEngine._(lib, ptr, _CAllocator());
        }
      } catch (_) {
        // Try next candidate
      }
    }

    return SoundSliceNativeEngine._(null, nullptr, null);
  }

  void dispose() {
    if (!isNativeLoaded || _lib == null) return;
    final destroy = _lib.lookupFunction<Void Function(Pointer<Void>),
        void Function(Pointer<Void>)>('ss_engine_destroy');
    destroy(_enginePtr);
  }

  int newProject(String id, String name, int sampleRate) {
    if (!isNativeLoaded || _lib == null || _alloc == null) return 0;
    final fn = _lib.lookupFunction<
        Int32 Function(Pointer<Void>, Pointer<Char>, Pointer<Char>, Int32),
        int Function(Pointer<Void>, Pointer<Char>, Pointer<Char>, int)>(
        'ss_project_new');
    final idPtr = _alloc.toNativeUtf8(id);
    final namePtr = _alloc.toNativeUtf8(name);
    try {
      return fn(_enginePtr, idPtr, namePtr, sampleRate);
    } finally {
      _alloc.release(idPtr);
      _alloc.release(namePtr);
    }
  }

  int saveProject(String filePath) {
    if (!isNativeLoaded || _lib == null || _alloc == null) return 0;
    final fn = _lib.lookupFunction<
        Int32 Function(Pointer<Void>, Pointer<Char>),
        int Function(Pointer<Void>, Pointer<Char>)>('ss_project_save');
    final pathPtr = _alloc.toNativeUtf8(filePath);
    try {
      return fn(_enginePtr, pathPtr);
    } finally {
      _alloc.release(pathPtr);
    }
  }

  int openProject(String filePath) {
    if (!isNativeLoaded || _lib == null || _alloc == null) return 0;
    final fn = _lib.lookupFunction<
        Int32 Function(Pointer<Void>, Pointer<Char>),
        int Function(Pointer<Void>, Pointer<Char>)>('ss_project_open');
    final pathPtr = _alloc.toNativeUtf8(filePath);
    try {
      return fn(_enginePtr, pathPtr);
    } finally {
      _alloc.release(pathPtr);
    }
  }

  int importWavSource({
    required String sourceId,
    required String filePath,
    required String peakCachePath,
    int binsPerSecond = 40,
  }) {
    if (!isNativeLoaded || _lib == null || _alloc == null) return 0;
    final fn = _lib.lookupFunction<
        Int32 Function(
            Pointer<Void>,
            Pointer<Char>,
            Pointer<Char>,
            Pointer<Char>,
            Int32,
            Pointer<Int64>,
            Pointer<Int32>),
        int Function(
            Pointer<Void>,
            Pointer<Char>,
            Pointer<Char>,
            Pointer<Char>,
            int,
            Pointer<Int64>,
            Pointer<Int32>)>('ss_source_import_wav');
    final sid = _alloc.toNativeUtf8(sourceId);
    final fp = _alloc.toNativeUtf8(filePath);
    final pp = _alloc.toNativeUtf8(peakCachePath);
    try {
      return fn(_enginePtr, sid, fp, pp, binsPerSecond, nullptr, nullptr);
    } finally {
      _alloc.release(sid);
      _alloc.release(fp);
      _alloc.release(pp);
    }
  }

  int addClip({
    required String trackId,
    required String clipId,
    required String sourceId,
    required int timelineStartMs,
    required int sourceInMs,
    required int sourceOutMs,
  }) {
    if (!isNativeLoaded || _lib == null || _alloc == null) return 0;
    final fn = _lib.lookupFunction<
        Int32 Function(Pointer<Void>, Pointer<Char>, Pointer<Char>,
            Pointer<Char>, Int64, Int64, Int64),
        int Function(Pointer<Void>, Pointer<Char>, Pointer<Char>, Pointer<Char>,
            int, int, int)>('ss_edit_add_clip');
    final tid = _alloc.toNativeUtf8(trackId);
    final cid = _alloc.toNativeUtf8(clipId);
    final sid = _alloc.toNativeUtf8(sourceId);
    try {
      return fn(_enginePtr, tid, cid, sid, timelineStartMs, sourceInMs,
          sourceOutMs);
    } finally {
      _alloc.release(tid);
      _alloc.release(cid);
      _alloc.release(sid);
    }
  }

  int play() {
    if (!isNativeLoaded || _lib == null) return 0;
    return _lib.lookupFunction<Int32 Function(Pointer<Void>),
        int Function(Pointer<Void>)>('ss_playback_play')(_enginePtr);
  }

  int pause() {
    if (!isNativeLoaded || _lib == null) return 0;
    return _lib.lookupFunction<Int32 Function(Pointer<Void>),
        int Function(Pointer<Void>)>('ss_playback_pause')(_enginePtr);
  }

  int seek(int positionMs) {
    if (!isNativeLoaded || _lib == null) return 0;
    return _lib.lookupFunction<Int32 Function(Pointer<Void>, Int64),
        int Function(Pointer<Void>, int)>('ss_playback_seek')(
        _enginePtr, positionMs);
  }

  int setTrackGain(String trackId, double gainDb) {
    if (!isNativeLoaded || _lib == null || _alloc == null) return 0;
    final fn = _lib.lookupFunction<
        Int32 Function(Pointer<Void>, Pointer<Char>, Float),
        int Function(Pointer<Void>, Pointer<Char>, double)>(
        'ss_mix_set_track_gain');
    final tid = _alloc.toNativeUtf8(trackId);
    try {
      return fn(_enginePtr, tid, gainDb);
    } finally {
      _alloc.release(tid);
    }
  }

  int setTrackPan(String trackId, double pan) {
    if (!isNativeLoaded || _lib == null || _alloc == null) return 0;
    final fn = _lib.lookupFunction<
        Int32 Function(Pointer<Void>, Pointer<Char>, Float),
        int Function(Pointer<Void>, Pointer<Char>, double)>(
        'ss_mix_set_track_pan');
    final tid = _alloc.toNativeUtf8(trackId);
    try {
      return fn(_enginePtr, tid, pan);
    } finally {
      _alloc.release(tid);
    }
  }

  int setTrackSpeedPitch(String trackId, double speed, double pitchSemitones) {
    if (!isNativeLoaded || _lib == null || _alloc == null) return 0;
    final fn = _lib.lookupFunction<
        Int32 Function(Pointer<Void>, Pointer<Char>, Float, Float),
        int Function(Pointer<Void>, Pointer<Char>, double, double)>(
        'ss_mix_set_track_speed_pitch');
    final tid = _alloc.toNativeUtf8(trackId);
    try {
      return fn(_enginePtr, tid, speed, pitchSemitones);
    } finally {
      _alloc.release(tid);
    }
  }

  int setLatencyOffsetMs(int offsetMs) {
    if (!isNativeLoaded || _lib == null) return 0;
    return _lib.lookupFunction<Int32 Function(Pointer<Void>, Int32),
        int Function(Pointer<Void>, int)>('ss_record_set_latency_offset_ms')(
        _enginePtr, offsetMs);
  }

  int startExport(String outputPath, ExportSettings settings) {
    if (!isNativeLoaded || _lib == null || _alloc == null) return 0;
    final fn = _lib.lookupFunction<
        Int32 Function(
          Pointer<Void>,
          Pointer<Char>,
          Pointer<_NativeExportOptions>,
          Pointer<Void>,
          Pointer<Void>,
        ),
        int Function(
          Pointer<Void>,
          Pointer<Char>,
          Pointer<_NativeExportOptions>,
          Pointer<Void>,
          Pointer<Void>,
        )>('ss_export_start');

    final outPtr = _alloc.toNativeUtf8(outputPath);
    final optsPtr = _alloc._calloc(sizeOf<_NativeExportOptions>(), 1)
        .cast<_NativeExportOptions>();
    optsPtr.ref
      ..format = settings.format.nativeValue
      ..sampleRate = settings.sampleRate
      ..bitrateKbps = settings.bitrateKbps
      ..bitDepth = settings.bitDepth
      ..channels = settings.channels;

    try {
      return fn(_enginePtr, outPtr, optsPtr, nullptr, nullptr);
    } finally {
      _alloc.release(outPtr);
      _alloc.release(optsPtr);
    }
  }
}
