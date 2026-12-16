import 'dart:convert';
import 'dart:io';

/// Reads a file on this device. Tests pass a fake.
typedef ReadLocalFile = Future<List<int>> Function(String path);

Future<List<int>> _readFile(String path) => File(path).readAsBytes();

/// What a `board.flash` from the app becomes on its way to a hub: its
/// `file` and `images[].file` name files on this device (a firmware image
/// the app unpacked, or one the person picked), which the hub cannot open
/// and a phone may not name. So the files are read here and sent as
/// `board.write` with their bytes, and the board plugged into the hub gets
/// the same firmware. Returns the command and args to send, or an error
/// result when a file cannot be read.
Future<
  ({String command, Map<String, Object?>? args, Map<String, Object?>? error})
>
flashForHub(Map<String, Object?> args, {ReadLocalFile? read}) async {
  final reader = read ?? _readFile;
  final listed = args['images'];
  final file = args['file'];
  final images = <({String path, Object? offset})>[
    if (file is String) (path: file, offset: args['offset'] ?? 0),
    if (listed is List)
      for (final entry in listed)
        if (entry is Map && entry['file'] is String)
          (path: entry['file'] as String, offset: entry['offset']),
  ];
  final sent = <Map<String, Object?>>[];
  for (final image in images) {
    final List<int> bytes;
    try {
      bytes = await reader(image.path);
    } on FileSystemException catch (e) {
      return (
        command: 'board.write',
        args: null,
        error: {
          'ok': false,
          'error': {
            'type': 'not_found',
            'message':
                'the firmware ${image.path} could not be read: '
                '${e.osError?.message ?? e.message}',
          },
        },
      );
    }
    sent.add({
      'offset': image.offset ?? 0,
      'name': image.path.split(Platform.pathSeparator).last,
      'data': base64Encode(bytes),
    });
  }
  return (
    command: 'board.write',
    args: {
      for (final e in args.entries)
        if (e.key != 'file' && e.key != 'offset' && e.key != 'images')
          e.key: e.value,
      'images': sent,
    },
    error: null,
  );
}
