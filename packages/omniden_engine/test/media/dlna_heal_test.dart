import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_engine/src/media/upnp/dlna_backend.dart';
import 'package:test/test.dart';

import 'fake_upnp.dart';

/// A renderer that moved to a new address, with no description setting:
/// the search for its description finds nothing at the address it had, and
/// the engine must then look it up by its USN and follow it, as it does any
/// device that moved, rather than fail with "did not answer a search".
void main() {
  late FakeRenderer tv;

  setUp(() async => tv = await FakeRenderer.start());
  tearDown(() => tv.close());

  test('a renderer with no description setting is found again at its new '
      'address', () async {
    final store = InMemoryDeviceStore();
    await store.put(
      Device(
        id: 'bedroom_tv',
        name: 'Bedroom TV',
        driverId: 'dlna_renderer',
        host: '10.0.0.99',
        port: tv.port,
        stableId: 'fake-renderer-1',
      ),
    );
    // The renderer answers the description search only from where it is
    // now, as a real one does.
    final backend = DlnaBackend(
      locate: (t) async => t.host == '127.0.0.1'
          ? Uri.parse('http://127.0.0.1:${tv.port}${tv.descriptionPath}')
          : null,
    );
    String? lookedUp;
    final service = DeviceService(
      registry: DriverRegistry.withBuiltIns(),
      store: store,
      channels: {
        TransportType.dlna: DlnaChannel(backend, InMemorySecretStore()),
      },
      locator: (_, stableId) async {
        lookedUp = stableId;
        return '127.0.0.1';
      },
    );
    await service.invoke('bedroom_tv', 'volume', {'value': 33});
    expect(lookedUp, 'fake-renderer-1');
    expect(tv.volume, 33);
    expect((await store.get('bedroom_tv'))!.host, '127.0.0.1');
  });
}
