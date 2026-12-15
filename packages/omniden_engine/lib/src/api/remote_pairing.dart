import 'dart:async';
import 'dart:io';

import 'api_error.dart';
import 'command_args.dart';
import 'engine_core.dart';
import '../devices/atv/atv_channel.dart' show atvRemotePinOnAdb;
import '../devices/atv/atv_link.dart';
import '../devices/atv/atv_names.dart' show atvPairedSecret;
import '../devices/atv/atv_messages.dart' show atvPairingCodePattern;
import '../devices/device.dart';
import '../devices/tv/tv_socket.dart' show TvCertificateMismatchException;
import '../manifest/driver_manifest.dart';
import '../storage/secret_store.dart' show deviceSecretKey;
import '../transports/udp_transport.dart' show TransportTimeoutException;

/// Pairs [device] over the Android TV Remote protocol v2 in two calls:
/// `{id}` makes the TV show a code, and `{id, code}` answers it. Used by
/// `device.pair` for an `android_tv_remote` thing and by `remote.pair` for
/// an Android TV over ADB that gains the remote route. The code is never
/// stored, logged or put in an error.
Future<Map<String, Object?>> pairWithCode(
  EngineCore core,
  Device device,
  DriverManifest manifest,
  Map<String, Object?> args,
) async {
  final name = device.name.isEmpty ? device.id : device.name;
  final code = args['code'];
  try {
    if (code == null) {
      await core.atv.pairStart(device, manifest);
      return {
        'paired': false,
        'needsCode': true,
        'message':
            '$name shows a code of six letters and digits. Type it in to '
            'finish pairing',
      };
    }
    if (code is! String || !atvPairingCodePattern.hasMatch(code.trim())) {
      throw ApiError(
        'invalid',
        'code is the six letters and digits $name shows',
      );
    }
    await core.atv.pairFinish(device, manifest, code.trim());
    return {
      'paired': true,
      'message': '$name is paired. Its remote works without developer mode',
    };
  } on AtvPairingException catch (e) {
    throw ApiError(
      'pairing_failed',
      e.wrongCode
          ? '${e.message}. Check the code on $name and type it again'
          : e.message,
    );
  } on TransportTimeoutException {
    throw ApiError(
      'timeout',
      '$name did not answer. Check it is on and on this Wi-Fi',
    );
  } on SocketException catch (e) {
    throw ApiError(
      'timeout',
      '$name could not be reached (${e.osError?.message ?? e.message})',
    );
  } on TvCertificateMismatchException catch (e) {
    throw ApiError('certificate_mismatch', e.message);
  }
}

/// `remote.pair {id, code?}` for a device whose driver has no code pairing
/// of its own (an Android TV over ADB): the remote becomes a second route.
Future<Map<String, Object?>> pairRemoteRoute(
  EngineCore core,
  Map<String, Object?> args,
) async {
  final device = await core.device(stringArg(args, 'id'));
  final manifest =
      core.registry[device.driverId] ??
      (throw ApiError('not_found', 'no driver ${device.driverId}'));
  final type = manifest.transport.type;
  if (type != TransportType.atvremote &&
      !(type == TransportType.adb && manifest.category != 'phone')) {
    throw ApiError(
      'invalid',
      '${device.id} is not an Android TV, so it has no remote to pair',
    );
  }
  return {
    'id': device.id,
    'method': PairingMethod.code.wireName,
    ...await pairWithCode(core, device, manifest, args),
  };
}

/// Whether [manifest] drives an Android TV, over the remote protocol or
/// over ADB, so the TV can have both routes.
bool isAndroidTv(DriverManifest manifest) =>
    manifest.transport.type == TransportType.atvremote ||
    (manifest.transport.type == TransportType.adb &&
        manifest.category != 'phone');

/// The remote route of an Android TV for device JSON: `{paired}`, false
/// when it was never paired or the TV no longer trusts this engine (with
/// `lost` true then). Null for anything else.
Future<Map<String, Object?>?> remoteRouteJson(
  EngineCore core,
  Device device,
) async {
  final manifest = core.registry[device.driverId];
  if (manifest == null || !isAndroidTv(manifest)) return null;
  final lost = core.atv.refused(device.id);
  return {
    'paired': !lost && await core.atv.isPaired(device, manifest),
    if (lost) 'lost': true,
  };
}

/// The driver an Android TV over ADB uses.
const adbTvDriverId = 'android_tv_adb';

/// `remote.adb {id, port?}`: gives an Android TV paired with its code an
/// ADB route too, so files, mirroring and the console work on it. The TV
/// asks "Allow USB debugging?" once network debugging is on in its
/// Developer options. When it lets the key in, the thing moves to the ADB
/// driver and keeps its remote pairing as the second route, so keys and
/// typing still take the remote. [relive] restarts its state reads on the
/// new driver.
Future<Map<String, Object?>> pairAdbRoute(
  EngineCore core,
  Map<String, Object?> args, {
  required void Function(Device device) relive,
}) async {
  final device = await core.device(stringArg(args, 'id'));
  final manifest =
      core.registry[device.driverId] ??
      (throw ApiError('not_found', 'no driver ${device.driverId}'));
  final name = device.name.isEmpty ? device.id : device.name;
  if (manifest.transport.type != TransportType.atvremote) {
    throw ApiError(
      'invalid',
      isAndroidTv(manifest)
          ? '$name already takes ADB'
          : '${device.id} is not an Android TV paired with its code',
    );
  }
  final adb =
      core.registry[adbTvDriverId] ??
      (throw ApiError('not_found', 'no driver $adbTvDriverId'));
  final port = optIntArg(args, 'port');
  if (port != null && (port < 1 || port > 65535)) {
    throw ApiError('invalid', 'port is 1 to 65535');
  }
  Device onAdb(Device d) => Device(
    id: d.id,
    name: d.name,
    driverId: adb.id,
    host: d.host,
    port: port,
    room: d.room,
    stableId: d.stableId,
    settings: d.settings,
    state: d.state,
    lastSeen: d.lastSeen,
    favourite: d.favourite,
    order: d.order,
  );
  final bool prompted;
  try {
    prompted = await core.adb.pair(onAdb(device), adb);
  } on TransportTimeoutException {
    throw ApiError(
      'timeout',
      '$name does not answer over ADB. On the TV open Settings, Developer '
          'options, turn on network debugging, then try again',
    );
  }
  final pinned = deviceSecretKey(device.id, atvPairedSecret);
  final pin = await core.secrets.read(pinned);
  if (pin != null) {
    await core.secrets.write(
      deviceSecretKey(device.id, atvRemotePinOnAdb),
      pin,
    );
  }
  final moved = await core.devices.updateDevice(device.id, onAdb);
  if (pin != null) await core.secrets.delete(pinned);
  // The open remote connection was made under the old driver's pin.
  core.atv.forget(device.id);
  relive(moved);
  core.emit({
    'event': 'device.changed',
    'command': 'remote.adb',
    'id': device.id,
  });
  return {
    'id': device.id,
    'driver': adb.id,
    'paired': true,
    'prompted': prompted,
    'remotePaired': pin != null,
    'message':
        '$name takes ADB now, so files, mirroring and the console work. '
        '${pin == null ? 'Pair its remote too, so keys work without developer mode' : 'Its keys still go over the remote'}',
  };
}
