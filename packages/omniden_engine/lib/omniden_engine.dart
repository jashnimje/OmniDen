/// Omni Den engine: the one core API shared by the omni CLI and the app.
library;

export 'src/api/command_bar.dart';
export 'src/api/clock_words.dart';
export 'src/api/local_client.dart'
    show
        EngineConnection,
        InProcessConnection,
        LocalClient,
        LocalSocketException,
        localSocketPath;
export 'src/api/hub_runtime.dart' show HubClient, HubClients, sshMdnsService;
export 'src/api/local_server.dart'
    show LocalServer, helloCommand, preparePrivateHome;
export 'src/api/ssh_hub_client.dart';
export 'src/api/nfc_tags.dart' show normalizeUid, nfcTagDriverId;
export 'src/api/adb_phone_connection.dart';
export 'src/api/agent_policy.dart';
export 'src/api/catalog_commands.dart' show CatalogCommands;
export 'src/api/rule_words_commands.dart'
    show keepStepsLast, ruleMissing, stepsFilled, typedValue;
export 'src/api/omni_engine.dart';
export 'src/api/smart_lights.dart'
    show deviceToKelvin, deviceToPercent, isWhiteScale;
export 'src/api/update_check.dart' show FetchLatestRelease, UpdateCheck;
export 'src/api/security_mode.dart'
    show
        SecurityStates,
        securityArmModes,
        securitySensorKinds,
        securityDelayMax;
export 'src/api/thing_setup.dart'
    show nextSetupStep, pairingProofSecret, settingPresent;
export 'src/cli/hub_cli.dart';
export 'src/cli/logbook_cli.dart' show dayOffsets;
export 'src/cli/omni_command_runner.dart';
export 'src/codecs/crc32.dart';
export 'src/codecs/tuya_codec.dart';
export 'src/learn/code_pins.dart';
export 'src/learn/scenes.dart';
export 'src/learn/sim_hal.dart' show SimHal;
export 'src/maker/session/session_commands.dart';
export 'src/maker/session/session_core.dart'
    show SessionState, SessionOp, measureSessionSpeed, sessionMaxFrames;
export 'src/maker/session/session_event.dart';
export 'src/maker/session/session_runner.dart'
    show
        SessionRunner,
        SessionRunnerFactory,
        SessionEvents,
        LocalSessionRunner,
        IsolateSessionRunner;
export 'src/maker/session/session_spec.dart';
export 'src/maker/wiring_check.dart';
export 'src/maker/support.dart';
export 'src/projects/photos.dart' show isHeifPhoto;
export 'src/learn/wire_steps.dart' show boardPinWords;
export 'src/dag/aligned_times.dart' show alignedWords, nextAlignedTime;
export 'src/dag/as_if.dart';
export 'src/dag/asks.dart';
export 'src/dag/cards.dart';
export 'src/dag/conditions.dart';
export 'src/dag/data_steps.dart';
export 'src/dag/error_text.dart' show asSentence;
export 'src/dag/executor.dart';
export 'src/dag/flow_engine.dart';
export 'src/dag/links.dart';
export 'src/dag/web_request.dart';
export 'src/dag/migrate.dart';
export 'src/dag/expression.dart';
export 'src/dag/flow.dart';
export 'src/dag/node_types.dart';
export 'src/dag/rule_shorthand.dart';
export 'src/dag/rule_tokens.dart';
export 'src/dag/rules.dart';
export 'src/dag/sun.dart';
export 'src/dag/transformers.dart';
export 'src/dag/validator.dart';
export 'src/devices/adb/adb_channel.dart';
export 'src/devices/adb/adb_commands.dart' show AdbAction, TvShell, shellQuote;
export 'src/devices/adb/app_labels.dart' show appLabelFor;
export 'src/devices/adb/tv_keys.dart' show tvKeyCodes, tvKeyGroups;
export 'src/devices/adb/adb_key.dart' show adbHostKeySecret;
export 'src/devices/board.dart';
export 'src/devices/channels.dart';
export 'src/devices/device.dart';
export 'src/devices/device_service.dart';
export 'src/devices/discovery.dart';
export 'src/devices/discovery/mdns_discovery.dart';
export 'src/devices/discovery/tuya_broadcast.dart';
export 'src/devices/http_channel.dart';
export 'src/devices/mqtt_channel.dart';
export 'src/devices/nfc/ndef.dart';
export 'src/devices/presence_push.dart';
export 'src/devices/serial_channel.dart';
export 'src/api/serial_commands.dart' show DescribedSerialPorts, SerialCommands;
export 'src/devices/serial_lines.dart';
export 'src/devices/tuya_channel.dart';
export 'src/devices/virtual_channel.dart';
export 'src/devices/tv/tv_channel.dart';
export 'src/devices/tv/tv_socket.dart'
    show TvPairingException, TvCertificateMismatchException, certificateSha256;
export 'src/devices/wiz_push.dart';
export 'src/net/net_platform.dart' show NetPlatform, LocalNet, PortState;
export 'src/net/speed_test.dart' show SpeedServer, SpeedSample;
export 'src/devices/wiz_scenes.dart'
    show colourWords, lightStepWords, whiteWords;
export 'src/manifest/capability.dart';
export 'src/mcp/omni_mcp.dart';
export 'src/manifest/driver_manifest.dart';
export 'src/manifest/driver_registry.dart';
export 'src/manifest/param_spec.dart';
export 'src/manifest/validation.dart';
export 'src/platform/platform_parity.dart';
export 'src/platform/platform_parity_doc.dart';
export 'src/storage/database.dart';
export 'src/storage/file_secret_store.dart';
export 'src/storage/keychain_secret_store.dart';
export 'src/storage/secret_store.dart';
export 'src/template/template_renderer.dart';
export 'src/transports/host_exec.dart';
export 'src/transports/native_serial.dart';
export 'src/transports/ndjson.dart';
export 'src/transports/packet_tap.dart';
export 'src/transports/ssh_executor.dart';
export 'src/transports/udp_transport.dart';
export 'src/version.dart';
export 'src/zones/zones.dart';
