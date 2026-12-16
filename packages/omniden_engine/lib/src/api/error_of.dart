import 'dart:io' show FileSystemException;

import 'api_error.dart';
import 'host_key_commands.dart';
import '../dag/error_text.dart';
import '../dag/expression.dart';
import '../devices/adb/adb_channel.dart';
import '../devices/board.dart' show BoardAsleepException;
import '../devices/atv/atv_link.dart' show AtvPairingException;
import '../devices/channels.dart';
import '../devices/device_service.dart';
import '../devices/http_channel.dart';
import '../devices/tv/tv_socket.dart';
import '../manifest/validation.dart';
import '../media/media_backend.dart';
import '../storage/secret_store.dart';
import '../template/template_renderer.dart';
import '../transports/host_exec.dart';
import '../transports/ssh_executor.dart';
import '../transports/udp_transport.dart';

/// The typed error a failure becomes, so a command result and a background
/// event (a poll that failed, a device gone offline) carry the same type and
/// a message without the exception's class name.
ApiError apiErrorOf(Object e) => switch (e) {
  ApiError() => e,
  ValidationException() => ApiError('invalid', e.subject, issues: e.issues),
  DeviceNotFoundException() => ApiError('not_found', e.message),
  BoardAsleepException() => ApiError('asleep', e.message),
  LocalNetworkRefusedException() => ApiError('needs_local_network', e.message),
  TransportTimeoutException() => ApiError('timeout', e.message),
  PairingRequiredException() => ApiError('needs_user', e.message),
  SecretNeededException() => ApiError('needs_user', e.message),
  TvCertificateMismatchException() => ApiError(
    'certificate_mismatch',
    e.message,
  ),
  AdbPairingException() => ApiError('pairing_failed', e.message),
  TvPairingException() => ApiError('pairing_failed', e.message),
  AtvPairingException() => ApiError('pairing_failed', e.message),
  MediaUnsupportedException() => ApiError('invalid', e.message),
  MediaFailedException() => ApiError('unavailable', e.message),
  LinkButtonNotPressedException() => ApiError('pairing_failed', e.message),
  SecretRejectedException() => ApiError('secret_rejected', e.message),
  HostKeyMismatchException() => hostKeyError(e),
  CommandFailedException() => ApiError('device_error', e.message),
  MissingSecretException() => ApiError(
    'missing_secret',
    'no secret stored for ${e.key}. Set it with omni secret set',
  ),
  CommandTimeoutException() => ApiError(
    'timeout',
    '${e.argv.first} did not finish within ${e.timeout.inSeconds} s',
  ),
  TemplateException() => ApiError('template', e.message),
  ArgumentError() => ApiError('invalid', '${e.message}'),
  StateError() => ApiError('not_ready', e.message),
  ExpressionException() => ApiError('invalid', e.message),
  // A file or folder the user named that is not there or cannot be used,
  // and text that is not in the form it should be, are the user's to fix.
  FileSystemException() => fileError(e),
  FormatException() => ApiError('invalid', e.message),
  _ => ApiError('internal', withoutTypeName('$e')),
};

/// What went wrong with a file or folder, in plain words: "permission
/// denied", "there is no such file or folder".
String fileProblem(FileSystemException e) => switch (e.osError?.errorCode) {
  2 => 'there is no such file or folder',
  1 || 13 => 'permission denied',
  30 => 'it is on a read-only disk',
  20 => 'part of the path is a file, not a folder',
  21 => 'it is a folder, not a file',
  28 => 'the disk is full',
  _ => e.osError?.message ?? e.message,
};

/// The typed error of a file or folder that failed: not there is
/// `not_found`, one that cannot be used is `invalid`, and a full disk
/// `unavailable`.
ApiError fileError(FileSystemException e) {
  final where = e.path == null ? '' : '${e.path}: ';
  final type = switch (e.osError?.errorCode) {
    2 => 'not_found',
    28 => 'unavailable',
    _ => 'invalid',
  };
  return ApiError(type, '$where${fileProblem(e)}');
}

/// The `error` and `errorType` fields of a background failure event.
Map<String, Object?> errorFields(Object e) {
  final error = apiErrorOf(e);
  return {'error': error.message, 'errorType': error.type};
}
