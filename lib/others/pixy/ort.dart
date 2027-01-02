import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

// The append-only OrtApi C ABI, through AddSessionConfigEntry. Each slot is
// one function pointer. All fields below are in the v1.23.2 public header:
// https://github.com/microsoft/onnxruntime/blob/v1.23.2/include/onnxruntime/core/session/onnxruntime_c_api.h
typedef _Handle = Pointer<Void>;
typedef _Out = Pointer<_Handle>;
typedef _String = Pointer<Utf8>;
typedef _Names = Pointer<_String>;
typedef _Release = Pointer<NativeFunction<Void Function(_Handle)>>;
typedef _GetApi = Pointer<_Api> Function(Uint32);

final class _Api extends Struct {
  @Array(2)
  external Array<_Handle> status;
  external Pointer<NativeFunction<_String Function(_Handle)>> errorMessage;
  external Pointer<NativeFunction<_Handle Function(Int32, _String, _Out)>>
      createEnv;
  @Array(2)
  external Array<_Handle> logging;
  external Pointer<NativeFunction<_Handle Function(_Handle)>> disableTelemetry;
  external Pointer<
          NativeFunction<_Handle Function(_Handle, _String, _Handle, _Out)>>
      createSession;
  external _Handle createSessionFromArray;
  external Pointer<
      NativeFunction<
          _Handle Function(
              _Handle, _Handle, _Names, _Out, Size, _Names, Size, _Out)>> run;
  external Pointer<NativeFunction<_Handle Function(_Out)>> createOptions;
  @Array(13)
  external Array<_Handle> sessionOptions;
  external Pointer<NativeFunction<_Handle Function(_Handle, Int32)>> setThreads;
  @Array(24)
  external Array<_Handle> sessionAndRun;
  external Pointer<
          NativeFunction<
              _Handle Function(
                  _Handle, _Handle, Size, Pointer<Int64>, Size, Int32, _Out)>>
      createTensor;
  @Array(19)
  external Array<_Handle> tensorOps;
  external Pointer<NativeFunction<_Handle Function(Int32, Int32, _Out)>>
      cpuMemory;
  @Array(22)
  external Array<_Handle> allocationAndKernel;
  external _Release releaseEnv;
  external _Release releaseStatus;
  external _Release releaseMemory;
  external _Release releaseSession;
  external _Release releaseValue;
  @Array(3)
  external Array<_Handle> releaseOther;
  external _Release releaseOptions;
  @Array(29)
  external Array<_Handle> entries101To129;
  external Pointer<NativeFunction<_Handle Function(_Handle, _String, _String)>>
      addSessionConfigEntry;
}

_Api _load(String library) {
  final base = DynamicLibrary.open(library).lookupFunction<
      Pointer<Pointer<NativeFunction<_GetApi>>> Function(),
      Pointer<Pointer<NativeFunction<_GetApi>>> Function()>('OrtGetApiBase')();
  final api = base.value.asFunction<Pointer<_Api> Function(int)>()(23);
  if (api == nullptr) throw UnsupportedError('ONNX Runtime API 23 required');
  return api.ref;
}

typedef Tensor = (TypedData, List<int>);

/// One arena per drawing, a shorter-lived one per Run. Never pass native
/// pointers across isolates. ORT checks the preallocated output shape.
class OrtRuntime {
  OrtRuntime(this._arena, String library, int threads,
      {String? disabledOptimizers})
      : _api = _load(library) {
    final id = 'pixy'.toNativeUtf8(allocator: _arena);
    _env = _owned(
        _arena,
        _api.releaseEnv,
        (out) => _api.createEnv
            .asFunction<_Handle Function(int, _String, _Out)>()(3, id, out));
    _check(_api.disableTelemetry.asFunction<_Handle Function(_Handle)>()(_env));
    _options = _owned(_arena, _api.releaseOptions,
        _api.createOptions.asFunction<_Handle Function(_Out)>());
    _check(_api.setThreads.asFunction<_Handle Function(_Handle, int)>()(
        _options, threads));
    if (disabledOptimizers != null) {
      final configure = _api.addSessionConfigEntry
          .asFunction<_Handle Function(_Handle, _String, _String)>();
      _check(configure(
          _options,
          'optimization.disable_specified_optimizers'
              .toNativeUtf8(allocator: _arena),
          disabledOptimizers.toNativeUtf8(allocator: _arena)));
    }
    _memory = _owned(
        _arena,
        _api.releaseMemory,
        (out) => _api.cpuMemory.asFunction<_Handle Function(int, int, _Out)>()(
            1, 0, out));
  }

  final Arena _arena;
  final _Api _api;
  late final _Handle _env, _options, _memory;

  void _check(_Handle status) {
    if (status == nullptr) return;
    try {
      final message =
          _api.errorMessage.asFunction<_String Function(_Handle)>()(status);
      throw StateError(message.toDartString());
    } finally {
      _api.releaseStatus.asFunction<void Function(_Handle)>()(status);
    }
  }

  _Handle _owned(Arena arena, _Release release, _Handle Function(_Out) create) {
    final out = arena<_Handle>();
    _check(create(out));
    return arena.using(out.value, release.asFunction<void Function(_Handle)>());
  }

  OrtSession open(String path) {
    final name = path.toNativeUtf8(allocator: _arena);
    final create = _api.createSession
        .asFunction<_Handle Function(_Handle, _String, _Handle, _Out)>();
    return OrtSession._(
        this,
        _owned(_arena, _api.releaseSession,
            (out) => create(_env, name, _options, out)));
  }

  _Handle _tensor(Arena arena, Tensor tensor) {
    final (data, shape) = tensor;
    final type = switch (data) {
      Float32List() => 1,
      Int32List() => 6,
      Int64List() => 7,
      _ => throw ArgumentError('Unexpected Pixy tensor type'),
    };
    if (shape.fold(1, (a, b) => a * b) * data.elementSizeInBytes !=
        data.lengthInBytes) {
      throw ArgumentError('Tensor length disagrees with dimensions');
    }
    final buffer = arena<Uint8>(data.lengthInBytes);
    buffer.asTypedList(data.lengthInBytes).setAll(
        0, data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
    return _wrap(arena, buffer.cast(), data.lengthInBytes, shape, type);
  }

  _Handle _wrap(
      Arena arena, _Handle data, int bytes, List<int> shape, int type) {
    final dims = arena<Int64>(shape.length);
    dims.asTypedList(shape.length).setAll(0, shape);
    final create = _api.createTensor.asFunction<
        _Handle Function(
            _Handle, _Handle, int, Pointer<Int64>, int, int, _Out)>();
    return _owned(arena, _api.releaseValue,
        (out) => create(_memory, data, bytes, dims, shape.length, type, out));
  }
}

class OrtSession {
  OrtSession._(this._runtime, this._handle);

  final OrtRuntime _runtime;
  final _Handle _handle;

  Float32List run(Map<String, Tensor> inputs, String name, List<int> shape) =>
      using((arena) {
        final count = inputs.length;
        final names = arena<_String>(count);
        final values = arena<_Handle>(count);
        var index = 0;
        for (final entry in inputs.entries) {
          names[index] = entry.key.toNativeUtf8(allocator: arena);
          values[index++] = _runtime._tensor(arena, entry.value);
        }
        final length = shape.fold(1, (a, b) => a * b);
        final buffer = arena<Float>(length);
        final output = arena<_Handle>();
        output.value = _runtime._wrap(
            arena, buffer.cast(), length * sizeOf<Float>(), shape, 1);
        final outputName = arena<_String>();
        outputName.value = name.toNativeUtf8(allocator: arena);
        final run = _runtime._api.run.asFunction<
            _Handle Function(
                _Handle, _Handle, _Names, _Out, int, _Names, int, _Out)>();
        _runtime._check(
            run(_handle, nullptr, names, values, count, outputName, 1, output));
        return Float32List.fromList(buffer.asTypedList(length));
      });
}
