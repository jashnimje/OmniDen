import 'dart:convert';
import 'dart:io';

import '../devices/adb/adb_commands.dart' show adbPhoneAgentKeys;
import 'android_names.dart';
import 'device_history.dart' show changedByAgent;
import 'sim_commands.dart' show agentSimRunWall, simWallArg;
import '../maker/session/session_commands.dart' show sessionByAgent;

/// How much an AI agent may do through MCP. The user picks it in the app or
/// with `omni agent access`, and no agent can change it.
enum AgentAccess {
  /// Read everything, try rules out, and save automations that wait for the
  /// user where they are high risk. The default.
  read,

  /// Also set the home up end to end: find and add things, configure them,
  /// name them and put them in rooms, places, tags, scenes, and save,
  /// enable, run and remove automations.
  setup;

  static AgentAccess? parse(Object? name) =>
      values.where((a) => a.name == name).firstOrNull;
}

/// The commands an agent may send at [AgentAccess.read]: they only read or
/// simulate.
const _readCommands = {
  // Home's Favourites with their states for widgets, its row of kinds, its
  // layout, a favourite to suggest, the drafts, the automations offered
  // after an add, and which devices a new one could stand in for.
  'favourite.tiles',
  'home.kinds',
  'home.layout',
  'favourite.suggestion',
  'automation.draft.list',
  'automation.ideas',
  'device.replace.offers',
  // TVs, media and devices: what a TV's remote can do and shows, what
  // plays, what a media server holds, where a cast can go, the Sonos
  // groups, a WLED's effects, an ESPHome device's parts, whether a Tuya
  // sign-in is kept (never the secret), the light effects and music sync,
  // the IR library and remotes, and a mirror's frame counts.
  'remote.info',
  'remote.state',
  'remote.apps',
  'remote.inputs',
  'media.state',
  'media.browse',
  'media.players',
  'cast.targets',
  'sonos.groups',
  'wled.info',
  'esphome.info',
  'tuya.cloud.status',
  'lights.effect.list',
  'lights.music.status',
  'ir.codesets',
  'ir.remote',
  'ir.status',
  'ir.encode',
  'tv.mirror.status',
  'agent.access',
  'agent.describe',
  'android.find',
  'ask.pending',
  'automation.dry_run',
  'automation.get',
  'automation.list',
  'automation.log',
  'automation.templates',
  // Why an automation did not run, which ones fight over a device, and
  // its earlier versions.
  'automation.conflicts',
  'automation.skips',
  'automation.versions',
  // The recently removed automations, which can be put back for 30 days,
  // and Recently removed of every kind.
  'automation.removed',
  'removed.list',
  // An automation as a diagram, with a run's path lit.
  'automation.diagram',
  // One automation or a saved template as a file to share.
  'automation.export',
  'automation.template.export',
  'board.describe',
  'board.ports',
  // The board catalogue: every board, one in full, and what a board or one
  // of its pins can do. Read from boards/, changing nothing.
  'catalog.list',
  'catalog.board',
  'catalog.support',
  // The lessons: reading them, their wiring, what is next, whether they
  // work here, and running a check in the simulator, which saves progress
  // only at setup (agentArgs). A check on the real board is the user's
  // (agentRefusal).
  'learn.list',
  'learn.show',
  'learn.wiring',
  'learn.next',
  'learn.doctor',
  'learn.verify',
  // A lesson's drawn scenes and the pin history of a run of its program.
  'learn.scene',
  'learn.trace',
  // The workbench's circuits: reading them, their nets and wiring checks,
  // the file text, a copy for pasting, and running one in the simulator.
  'sim.list',
  'sim.show',
  'sim.save',
  'sim.nets',
  'sim.check',
  'sim.copy',
  'sim.run',
  // A circuit written as diagram.json or as a circuit file, to read.
  'sim.export',
  // Sessions on a simulator target: open one, run, pause, step, reset,
  // stop and close it, press its buttons, type on its serial monitor, act
  // on its simulated network, watch it, and run it headless. A real board
  // as a target is the user's, refused below.
  'session.open',
  'session.list',
  'session.run',
  'session.pause',
  'session.step',
  'session.reset',
  'session.stop',
  'session.close',
  'session.input',
  'session.prop',
  'session.serial.write',
  'session.net',
  'session.watch',
  'session.speed',
  'session.runFor',
  // Projects and My parts, to read: the list, a project, its parts with
  // Have and Need, its order list, its code versions, how it joins
  // the home, and running its checks in the simulator, which saves results
  // only at setup (agentArgs). A check on the real board is the user's
  // (agentRefusal).
  'project.list',
  'project.show',
  'project.parts',
  'project.order',
  'project.code',
  'project.home',
  'project.test',
  'parts.list',
  'parts.kinds',
  'serial.ports',
  // What answers on a board's I2C bus.
  'board.scan',
  'device.discover',
  'device.get',
  'device.history',
  // Long-term history by the hour, day, week or month, the home logbook
  // and Home's Activity, with the private keys left out as in
  // device.history.
  'device.history.series',
  'logbook.list',
  'home.activity',
  'device.list',
  'driver.list',
  'driver.validate',
  // Energy use per plug and its price.
  'energy.price',
  'energy.summary',
  'energy.cost',
  'engine.status',
  'flow.dryRun',
  'flow.get',
  'flow.list',
  'flow.log',
  'flow.validate',
  'home.stats',
  'hub.clients',
  'hub.discover',
  // The houses a home is split into, with how much each holds.
  'house.list',
  'link.list',
  'link.options',
  'room.list',
  'room.state',
  'rule.tokens',
  // A sentence read into a rule, never saved, and habits offered as rules.
  'rule.parse',
  // An unsaved rule's words and what it still needs, never saved.
  'rule.words',
  'suggest.list',
  // Whether a newer release is out, read from the public GitHub releases.
  'update.check',
  'scene.list',
  'tag.list',
  'thing.next',
  'tv.app.permissions',
  'tv.apps',
  'tv.capabilityRisk',
  'tv.files.list',
  'tv.files.stat',
  'tv.helper.status',
  'tv.keys',
  'tv.processes',
  'tv.settings.catalog',
  'tv.settings.get',
  'tv.settings.list',
  'tv.state',
  'tv.system',
  'var.list',
  'zone.list',
  // The MQTT brokers (never a password) and the hub's webhooks (never a
  // token).
  'mqtt.broker.list',
  'webhook.list',
  // A sentence read into the command it stands for, which is never sent,
  // and the records the app would write on a tag, which are never written.
  'command.interpret',
  'tag.write_payload',
};

/// What [AgentAccess.setup] adds: setting the home up. Automations an agent
/// saves are still untrusted, so a high-risk one waits for the user.
const _setupCommands = {
  // Switching a favourite (never a lock or a door: an agent cannot unlock
  // the phone), every light off, Home's layout, Not now on a suggested
  // favourite, asking every lost device again, drafts, Undo for a scene
  // run and a look on the network for what is new.
  'favourite.toggle',
  'home.allOff',
  'home.layout.set',
  'favourite.suggestion.dismiss',
  'device.findAll',
  'automation.draft.save',
  'automation.draft.remove',
  'scene.undo',
  'thing.found',
  // Marking a lesson done, with the quiz answers, changes the learner's
  // progress.
  'learn.done',
  // The parts the learner has, which marks each lesson's parts.
  'learn.kit',
  // The learner's own copy of a lesson's code, kept for when they come
  // back.
  'learn.sketch',
  // Making and editing the workbench's circuits, and the program each runs.
  'sim.new',
  // A new circuit from a diagram.json or circuit file.
  'sim.import',
  'sim.open',
  'sim.rename',
  'sim.remove',
  'sim.program',
  'sim.place',
  'sim.move',
  'sim.rotate',
  'sim.flip',
  'sim.delete',
  'sim.wire',
  'sim.unwire',
  'sim.bend',
  'sim.colour',
  'sim.set',
  'sim.seat',
  'sim.paste',
  'sim.hide',
  'sim.unhide',
  'sim.lock',
  'sim.unlock',
  'sim.disable',
  'sim.enable',
  'sim.group',
  'sim.ungroup',
  'sim.order',
  'sim.undo',
  'sim.redo',
  // Making and editing projects. One an agent makes is saved untrusted
  // (agentArgs), so its checks wait until the user opens it. A photo from
  // a file on this computer is the user's (agentRefusal).
  'project.new',
  'project.update',
  'project.require.add',
  'project.require.set',
  'project.part.set',
  'project.bought',
  'project.code.save',
  'project.code.use',
  'project.task.add',
  'project.task.set',
  'project.log.add',
  'project.log.set',
  'project.photo.add',
  'project.circuit.save',
  'project.circuit.restore',
  'project.home.link',
  // My parts: the counts, prices and suppliers.
  'parts.set',
  // A TV's remote keys, text, apps, inputs and power, as a person with the
  // remote would. Typing on another person's phone stays the user's.
  'remote.key',
  'remote.text',
  'remote.launch',
  'remote.input',
  'remote.power',
  'tv.helper.text',
  // A TV app opened, stopped or described. Any other action changes or
  // removes the app, and agentRefusal keeps those the user's.
  'tv.app',
  // Playing, pausing and volume, casting a link (a file from this phone is
  // the user's), Sonos groups and announcements, light effects and music
  // sync (the engine never opens a microphone), and IR remotes.
  'media.control',
  'media.volume',
  'media.play',
  'cast.play',
  'cast.stop',
  'sonos.join',
  'sonos.leave',
  'sonos.announce',
  'lights.effect.save',
  'lights.effect.start',
  'lights.effect.stop',
  // Removing a moving scene keeps it in Recently removed.
  'lights.effect.remove',
  'lights.music.start',
  'lights.music.frame',
  'lights.music.stop',
  'ir.send',
  'ir.ac',
  'ir.add',
  // An imported automation is always saved untrusted, so a risky step
  // waits for the user, and saved templates are the home's own.
  'automation.import',
  'automation.template.import',
  'automation.template.remove',
  'automation.template.save',
  'automation.enable',
  'automation.remove',
  'automation.run',
  'automation.save',
  // The same handlers as automation.enable and automation.remove.
  'flow.enable',
  'flow.remove',
  'board.pins',
  // Sending a board the pins it already has, as board.pins does after a
  // change.
  'board.provision',
  // One pin off a board, kept in Recently removed.
  'board.pin.remove',
  // A sensor's rate, a remote's code learned or saved as a button, and
  // keeping a sleeping board awake.
  'board.button',
  'board.learn',
  'board.sensor',
  'board.wake',
  // config.export shows the whole home and home.location where it is, so
  // neither is open at read.
  'config.export',
  // A high-risk capability (a host command, a TV setting) is still
  // refused: agent.call checks the capability first.
  'device.invoke',
  'device.organize',
  'device.refresh',
  // The sun curve and away plan follow home's location and when people are
  // out, so like home.location they need setup, reads included.
  'awaylight.get',
  'awaylight.preview',
  'awaylight.set',
  'energy.price.set',
  'sunlight.apply',
  'sunlight.get',
  'sunlight.set',
  'weather.add',
  'weather.refresh',
  'flow.save',
  'home.location',
  'home.location.set',
  'link.create',
  'link.remove',
  'room.order',
  'favourite.order',
  'room.remove',
  'room.save',
  'scene.remove',
  'scene.run',
  'scene.save',
  // Hiding a suggestion changes what the person is offered.
  'suggest.dismiss',
  'tag.remove',
  'tag.save',
  'thing.add',
  'thing.configure',
  'tv.input.swipe',
  'tv.input.tap',
  'tv.key',
  'tv.notifications',
  'tv.pointer',
  'tv.pointer.click',
  'tv.record.start',
  'tv.record.status',
  'tv.record.stop',
  // A screenshot shows what is on the TV, which may be private, so it
  // needs the same allowance as pressing its keys.
  'tv.screenshot',
  'tv.text',
  'tv.volume',
  'var.remove',
  'var.set',
  'zone.save',
  // A place's circle on the map, kept in Recently removed.
  'zone.area.remove',
  // The home helpers: the house mode, named timers, the built-in alerts, a
  // room as one light (high-risk capabilities are never sent to a room)
  // and a scene of how things are now, saved untrusted.
  'alerts.get',
  'alerts.set',
  'alerts.device',
  'home.mode',
  'home.mode.set',
  'room.invoke',
  'scene.capture',
  'timer.cancel',
  'timer.list',
  'timer.pause',
  'timer.resume',
  'timer.start',
  // Putting a removed automation back saves it as it was, and the daily
  // backup's folder and switch, since a backup holds the whole home.
  'automation.unremove',
  // Putting back what Recently removed keeps, as it was. A webhook is the
  // user's (agentRefusal).
  'removed.restore',
  'backup.auto.get',
  'backup.auto.set',
  // Adding a house and naming it, as setting the home up does. Removing one
  // is the user's.
  'house.add',
  'house.rename',
  // The security mode says whether the home is empty, so reading it needs
  // setup, like home's location. Arming only makes the home safer.
  'security.get',
  'security.arm',
  // The MQTT brokers automations use, and the topic browser, which shows
  // what devices report like the packet view, so it needs setup too.
  'mqtt.broker.save',
  'mqtt.broker.remove',
  'mqtt.browse.start',
  'mqtt.browse.stop',
  'mqtt.browse.tree',
  'mqtt.publish',
  // Waking a saved computer, as pressing its power button would.
  'net.wake',
};

/// Why each command no agent may send is the user's alone.
const _userOnly = {
  'device.replace': 'it changes every automation that uses the device',
  'learn.flash': 'writing a lesson to a board replaces what it runs',
  'learn.export': 'it writes a sketch folder on this computer',
  'learn.import': 'it reads sketch folders on this computer',
  'project.remove':
      'it removes the project with its code versions, log and photos',
  'project.require.remove': 'it removes a requirement and its test results',
  'project.part.remove': 'it takes a part off the project',
  'project.task.remove': 'it removes a task',
  'project.log.remove': 'it removes a build log entry and its photos',
  'project.photo.remove': 'it removes a photo for good',
  'project.photo':
      'a build log photo stays on this device, and an agent would carry it '
      'off it',
  'project.trust':
      'only the user decides that a project from a file or an agent may run '
      'its checks and go on a board',
  'project.flash': 'writing a project to a board replaces what it runs',
  'project.home.apply':
      'it sets the pins of a board in the home, which changes what it runs',
  'project.export': 'it writes a project file on this computer',
  'project.import': 'it reads a project file on this computer',
  'parts.remove': 'it takes a part, with its price and supplier, off My parts',
  'remote.pair': 'pairing needs someone at the TV to read its code',
  'remote.adb': 'the TV asks someone in front of it to allow the key',
  'plex.link.start': 'it signs in to your Plex account',
  'plex.link.finish': 'keys and passwords never pass through an agent',
  'tuya.cloud.signin': 'keys and passwords never pass through an agent',
  'tuya.cloud.devices': 'it uses your Tuya cloud sign-in',
  'tuya.cloud.fetch':
      'it stores device keys, and keys never pass through an agent',
  'tuya.cloud.forget': 'it changes what the secret store keeps',
  'ir.send.raw': 'raw infrared can send any code to anything in the room',
  'phone.ir': 'only the phone itself says what hardware it has',
  'tv.mirror.start':
      'a live picture of the TV screen is the user\'s, and it runs a server '
      'on the TV',
  'tv.mirror.stop': 'it ends the user\'s own mirror',
  'agent.access.set': 'only the user decides what an agent may do',
  'automation.approve': 'approving a high-risk automation is the user check',
  'automation.restore':
      'going back to an earlier version replaces the automation, and only '
      'you choose to',
  'flow.approve': 'approving a high-risk automation is the user check',
  'device.pair': 'pairing needs someone at the device',
  'android.pair':
      'pairing needs someone at the phone, and the code never passes '
      'through an agent',
  'device.hostkey': 'trusting a host key is a security decision',
  'device.remove': 'removing a thing deletes its secrets and history',
  'secret.set': 'keys and passwords never pass through an agent',
  'web.secret.set': 'keys and passwords never pass through an agent',
  'wiz.import':
      'it stores your WiZ home key, and keys never pass through an agent',
  'driver.register':
      'use register_custom_driver_manifest, which refuses '
      'drivers that run host commands',
  'driver.approve': 'approving a driver an agent added is the user check',
  'tv.shell': 'a shell on the TV is the user\'s',
  'tv.install': 'installing apps is the user\'s',
  'tv.helper.install': 'installing apps is the user\'s',
  'tv.settings.put': 'raw TV setting writes are the user\'s',
  'tv.settings.delete': 'raw TV setting writes are the user\'s',
  'tv.files.delete': 'deleting files is the user\'s',
  'tv.files.copy': 'changing files on the TV is the user\'s',
  'tv.files.move': 'changing files on the TV is the user\'s',
  'tv.files.rename': 'changing files on the TV is the user\'s',
  'tv.files.mkdir': 'changing files on the TV is the user\'s',
  'tv.files.download': 'it writes files on this computer',
  'tv.files.upload': 'it sends a file from this computer to the TV',
  'tv.app.permission': 'granting or revoking app permissions is the user\'s',
  'tv.app.backup': 'it writes files on this computer',
  'tv.cache.trim': 'clearing every app cache is the user\'s',
  'tv.power': 'restarting or shutting down the TV is the user\'s',
  'presence.set': 'saying where the user is would fire automations falsely',
  'ask.answer': 'an answer stands for the person, so only they give it',
  'phone.app': 'what the phone reports would fire automations falsely',
  'phone.notification': 'what the phone reports would fire automations falsely',
  'phone.bluetooth': 'what the phone reports would fire automations falsely',
  'phone.screen': 'what the phone reports would fire automations falsely',
  'phone.dnd': 'what the phone reports would fire automations falsely',
  'phone.actionDone': 'only the phone that was asked answers for itself',
  'phone.ready': 'only the phone itself says it is connected',
  'phone.alarm': 'what the phone reports would fire automations falsely',
  'phone.call': 'what the phone reports would fire automations falsely',
  'phone.media': 'what the phone reports would fire automations falsely',
  'phone.calendar': 'what the phone reports would fire automations falsely',
  'phone.shake': 'what the phone reports would fire automations falsely',
  'phone.faceDown': 'what the phone reports would fire automations falsely',
  'phone.headphones': 'what the phone reports would fire automations falsely',
  'phone.boot': 'what the phone reports would fire automations falsely',
  'phone.package': 'what the phone reports would fire automations falsely',
  'phone.geofence': 'what the phone reports would fire automations falsely',
  'phone.location': 'what the phone reports would fire automations falsely',
  'zone.remove': 'removing a place deletes it with its history',
  'board.flash': 'writing firmware replaces what a board runs',
  'board.write': 'writing firmware replaces what a board runs',
  'board.erase': 'erasing a board deletes what it runs',
  'serial.open': 'a serial terminal reaches a board\'s own console',
  'serial.write': 'a serial terminal reaches a board\'s own console',
  'serial.set': 'the reset lines restart a board',
  'serial.close': 'a serial terminal reaches a board\'s own console',
  'serial.send': 'a serial terminal reaches a board\'s own console',
  'board.update': 'writing firmware replaces what a board runs',
  'board.setup': 'it opens a board\'s USB port, which restarts it',
  'board.periph': 'it opens a board\'s USB port, which restarts it',
  'board.sleep': 'it opens a board\'s USB port, which restarts it',
  'nfc.scanned': 'only the phone\'s reader says a tag was scanned',
  'phone.battery': 'what the phone reports would fire automations falsely',
  'phone.wifi': 'what the phone reports would fire automations falsely',
  'phone.ble': 'what the phone reports would fire automations falsely',
  'sensor.wifi': 'what the phone reports would fire automations falsely',
  'sensor.ble': 'what the phone reports would fire automations falsely',
  'device.add':
      'it can replace a thing and point it at any address, so an agent adds '
      'things with thing.add',
  'flow.run':
      'an agent runs automation.run, which refuses a high-risk automation '
      'and the inputs a trigger gives',
  'hub.phone.drop':
      'which phones may reach the hub is set on the hub computer, and only '
      'you choose',
  'hub.start': 'starting the hub runs every automation, and only you do it',
  'hub.stop': 'stopping the hub stops every automation, and only you do it',
  'device.move':
      'pointing a device at a new address decides where its commands go',
  'house.remove':
      'removing a house deletes its rooms and settings, and only you '
      'choose to',
  'config.import':
      'restoring a backup replaces the home, and only you choose to',
  'security.disarm':
      'disarming opens the home to anyone there, so only you do it',
  'security.set':
      'which sensors and sirens guard the home, and the delays, are yours '
      'to choose',
  'backup.auto.copied':
      'only the phone that copied a backup says whether it worked',
  'mqtt.broker.password': 'keys and passwords never pass through an agent',
  'mqtt.retained.clear':
      'it deletes the message the broker keeps, which devices read when '
      'they start',
  'webhook.create':
      'a webhook\'s token is a key, and keys never pass through an agent',
  'webhook.rotate':
      'a webhook\'s token is a key, and keys never pass through an agent',
  'webhook.remove': 'removing a webhook stops the service that calls it',
  'webhook.listen.set':
      'where the hub listens decides who can reach it, and only you choose',
  // The network tools list every device on the home network with its
  // address, maker and open ports, which maps the home for anyone who
  // reads it, so none of them is open to agents at any level.
  'net.networks': _netPrivate,
  'net.scan': _netPrivate,
  'net.devices': _netPrivate,
  'net.forget': _netPrivate,
  'net.ping': _netPrivate,
  'net.ports': _netPrivate,
  'net.mac.set': _netPrivate,
  'net.watch': _netPrivate,
  'net.watch.check': _netPrivate,
  'net.settings': _netPrivate,
  'net.settings.set': _netPrivate,
  'net.alerts.set': _netPrivate,
  'net.speed': 'a speed test uses the internet connection for a while',
  'net.speed.history': _netPrivate,
  'net.speed.schedule.set': 'a speed test uses the internet connection',
  'net.wifi': 'the Wi-Fi networks in reach say where the phone or computer is',
};

const _netPrivate =
    'the devices on your network and what they answer are a map of your '
    'home, so only you see them';

/// Each `tv.*` command is also an `android.*` one, and both names get the
/// same entry here.
final agentReadCommands = withAndroidCommandNames(_readCommands);
final agentSetupCommands = withAndroidCommandNames(_setupCommands);
final agentUserOnly = withAndroidNames(_userOnly);

/// On another person's phone (an ADB device in the phone category) the
/// screen is theirs: tapping, typing and a screenshot together are the
/// whole phone, so these are the user's even at setup. On a TV they stay
/// at setup.
const _phoneScreenOnly = {
  'tv.helper.text': 'typing on another person\'s phone is the user\'s',
  'tv.input.tap': 'tapping another person\'s phone is the user\'s',
  'tv.input.swipe': 'swiping on another person\'s phone is the user\'s',
  'tv.text': 'typing on another person\'s phone is the user\'s',
  'tv.screenshot': 'what is on another person\'s screen is theirs',
  'tv.record.start': 'what is on another person\'s screen is theirs',
  'tv.record.stop': 'what is on another person\'s screen is theirs',
  'tv.notifications':
      'another person\'s notifications are theirs, so opening the shade is '
      'the user\'s',
  'tv.pointer': 'pointing on another person\'s phone is the user\'s',
  'tv.pointer.click': 'clicking on another person\'s phone is the user\'s',
};

/// What an agent at read sees on a TV, but on another person's phone only
/// at setup: its files, its apps, what runs and its settings, secure ones
/// included.
const _phoneSetupReads = {
  'tv.app.permissions',
  'tv.apps',
  'tv.files.list',
  'tv.files.stat',
  'tv.processes',
  'tv.settings.get',
  'tv.settings.list',
};

/// The `tv.*` and `android.*` commands that are the user's on a phone, with
/// why, and those that need setup there.
final agentPhoneUserOnly = withAndroidNames(_phoneScreenOnly);
final agentPhoneSetupReads = withAndroidCommandNames(_phoneSetupReads);

/// What the phone itself reports that says where its person has been and
/// what they do: the Wi-Fi network and access point (a location trail),
/// the app on screen and the Bluetooth devices nearby. Like home's
/// location, an agent sees them only at setup.
const agentPrivateStateKeys = {
  'wifi_ssid',
  'wifi_bssid',
  'app_on_screen',
  'bluetooth_devices',
};

/// The phone events whose details (the app, the Bluetooth device, what is
/// playing) are habits, so an agent at read sees only that one happened.
const agentPrivateEventKeys = {
  'app_opened',
  'app_closed',
  'app_installed',
  'app_updated',
  'bluetooth_connected',
  'bluetooth_disconnected',
  'media_started',
  'media_stopped',
  // A device that joined the network: its address, MAC and name.
  'new_device',
};

/// [result] as an agent at [level] may see it: at read, the
/// [agentPrivateStateKeys] leave every state map, their history entries
/// are dropped, and the payload of a [agentPrivateEventKeys] event is
/// emptied, wherever they sit (a thing, a run log, a diagram).
Object? agentReadView(Object? result, AgentAccess level) =>
    level == AgentAccess.setup ? result : _withoutPrivate(result);

/// The key a place keeps its area on the map under. Its centre is as
/// private as home's location, so at read only its size is left.
const agentPrivateGeoKey = 'geo';

Object? _withoutPrivate(Object? value) {
  if (value is List) {
    return [
      for (final item in value)
        if (!_isPrivateHistoryEntry(item)) _withoutPrivate(item),
    ];
  }
  if (value is! Map) return value;
  final privateEvent = agentPrivateEventKeys.contains(value['key']);
  return {
    for (final e in value.entries)
      if (e.key == 'state' && e.value is Map)
        e.key: {
          for (final s in (e.value as Map).entries)
            if (!agentPrivateStateKeys.contains(s.key))
              s.key: _withoutPrivate(s.value),
        }
      else if (privateEvent && e.key == 'payload' && e.value is Map)
        e.key: const <String, Object?>{}
      else if (e.key == agentPrivateGeoKey && e.value is Map)
        e.key: {
          for (final g in (e.value as Map).entries)
            if (g.key != 'latitude' && g.key != 'longitude') g.key: g.value,
        }
      else if (!agentPrivateVariables.contains(e.key))
        e.key: _withoutPrivate(e.value),
  };
}

/// The engine's own globals that carry a [agentPrivateStateKeys] reading:
/// the Wi-Fi network the phone is on now.
const agentPrivateVariables = {'WifiSsid', r'$WifiSsid'};

/// A `device.history` entry, `{at, key, value, by?}`, of a private key.
bool _isPrivateHistoryEntry(Object? item) =>
    item is Map &&
    agentPrivateStateKeys.contains(item['key']) &&
    item.containsKey('at') &&
    item.containsKey('value');

/// The level an agent needs to watch the packets the engine sends and
/// receives: they carry what devices report (MQTT and Home Assistant
/// payloads), so read is not enough.
const agentPacketsLevel = AgentAccess.setup;

/// Null when an agent at [level] may watch packets, else why not.
String? agentPacketsRefusal(AgentAccess level) => level == agentPacketsLevel
    ? null
    : 'watching packets shows what every device reports, which needs the '
          'user to allow setup: in the app, Settings, Agents, What agents can '
          'do, choose Set up everything (or run omni agent allow setup)';

/// Globals the engine keeps for itself (presence and Wi-Fi, which rules
/// trigger on), which no agent may set or remove. Names come without `$`.
bool reservedVariable(Object? name) {
  if (name is! String) return false;
  final bare = name.startsWith(r'$') ? name.substring(1) : name;
  return bare.startsWith('_') ||
      bare.startsWith('Zone_') ||
      bare == 'WifiSsid' ||
      bare == 'HomeWifiConnected';
}

/// TV app actions an agent may take: the rest change or remove the app.
const _agentTvAppActions = {'open', 'stop', 'info'};

/// Null when an agent at [level] may send [command] with [args], else why
/// not, for a `needs_user` reply. [onPhone] says the device [args] names is
/// another person's phone over ADB rather than a TV.
/// The commands whose `moveTo` moves a thing or an automation to another
/// house.
const houseMoveCommands = {
  'device.organize',
  'automation.save',
  'flow.save',
  'scene.save',
  'scene.capture',
  'link.create',
};

String? agentRefusal(
  String command,
  Map<String, Object?> args,
  AgentAccess level, {
  bool onPhone = false,
}) {
  if (agentUserOnly[command] case final why?) {
    return '$command is for the user only: $why';
  }
  if (onPhone) {
    if (agentPhoneUserOnly[command] case final why?) {
      return '$command is for the user only: $why';
    }
    if (tvNameOf(command) == 'tv.key' && !_phoneKeyOpen(args)) {
      return '$command is for the user only on a phone, apart from the '
          'power, volume and media keys: other keys type or move around '
          'another person\'s screen';
    }
    if (agentPhoneSetupReads.contains(command) && level != AgentAccess.setup) {
      return _needsSetup(command);
    }
  }
  if (tvNameOf(command) == 'tv.app') {
    if (level != AgentAccess.setup) return _needsSetup(command);
    return _agentTvAppActions.contains(args['action'])
        ? null
        : '$command ${args['action']} is for the user only: it changes or '
              'removes the app';
  }
  if ((command == 'var.set' || command == 'var.remove') &&
      reservedVariable(args['name'] ?? args['var'])) {
    return '${args['name'] ?? args['var']} is the engine\'s own: it says '
        'where you are, and only your phone sets it';
  }
  if (command == 'removed.restore' && args['kind'] == 'webhook') {
    return 'putting a webhook back is for the user only: its token is a '
        'key, and it opens the hub to the service that calls it again';
  }
  if (command == 'removed.restore' &&
      args['kind'] == 'value' &&
      reservedVariable(args['id'])) {
    return '${args['id']} is the engine\'s own: it says where you are, and '
        'only your phone sets it';
  }
  if ((command == 'cast.play' || command == 'sonos.announce') &&
      args['path'] != null) {
    return '$command with a file is for the user only: it serves a file '
        'from this phone or computer to a device on the network';
  }
  if (command == 'thing.add' &&
      args['replace'] != null &&
      args['replace'] != false) {
    return 'adding a thing again over one you have is for the user only: it '
        'can give the thing another address or driver, which changes what '
        'every automation that uses it drives';
  }
  if (houseMoveCommands.contains(command) && args['moveTo'] != null) {
    return 'moving a thing or an automation to another house is for the '
        'user only: it can turn off the automations of the old house';
  }
  if (command == 'project.test' &&
      (args['port'] != null ||
          args['reading'] != null ||
          args['seen'] != null)) {
    return 'checking a project on the real board is for the user only: it '
        'opens the board\'s port, which restarts it, and the reading and '
        'what was seen are the maker\'s to give';
  }
  if (command == 'project.photo.add' && args['path'] != null) {
    return 'a photo from a file is for the user only: it reads a file on '
        'this computer';
  }
  if (command == 'learn.verify' &&
      (args['port'] != null ||
          args['reading'] != null ||
          args['seen'] != null)) {
    return 'checking a lesson on the real board is for the user only: it '
        'opens the board\'s port, which restarts it, and the reading and '
        'what was seen are the learner\'s to give';
  }
  if (command.startsWith(sessionCommandPrefix) &&
      (args['port'] != null || _realTarget(args['target']))) {
    return 'a session on a real board is for the user only: it flashes '
        'the board, which replaces what it runs';
  }
  if (command == 'backup.auto.set' && args['target'] != null) {
    return 'choosing where backups go is for the user only: the folder '
        'decides where a copy of the whole home is written';
  }
  if (command == 'device.history.series' &&
      agentPrivateStateKeys.contains(args['key']) &&
      level != AgentAccess.setup) {
    return _needsSetup(command);
  }
  if (agentReadCommands.contains(command)) return null;
  if (agentSetupCommands.contains(command)) {
    return level == AgentAccess.setup ? null : _needsSetup(command);
  }
  return '$command is not open to agents';
}

/// Whether a `tv.key` on a phone presses a key by name that neither types
/// nor moves around the screen. A raw key code could be any key.
bool _phoneKeyOpen(Map<String, Object?> args) {
  final key = args['key'];
  return args['keycode'] == null &&
      key is String &&
      adbPhoneAgentKeys.contains(key);
}

/// The prefix of the session commands, which the policy keys by the target
/// a session runs on as well as by name.
const sessionCommandPrefix = 'session.';

/// Whether [target] names a real board or a debug probe, not a simulator.
bool _realTarget(Object? target) =>
    target is String &&
    (target.startsWith('board:') || target.startsWith('probe:'));

String _needsSetup(String command) =>
    '$command sets the home up, which needs the user to allow it: in the app, '
    'Settings, Agents, What agents can do, choose Set up everything (or '
    'run omni agent allow setup)';

/// The commands that run a stored automation. Whatever level the policy
/// gives each, `agent.call` refuses one on a high-risk automation, which
/// only the user starts.
const agentRunCommands = {'automation.run', 'scene.run', 'flow.run'};

/// The discovery methods an agent may use: none opens a USB port.
const agentFindMethods = ['udp_broadcast', 'mdns', 'tuya_broadcast', 'hello'];

/// Arguments an agent never chooses: its saves are untrusted, so a
/// high-risk automation waits for the user, and nothing it runs may start a
/// pairing prompt. Below [level] setup, a lesson check runs but saves no
/// progress.
Map<String, Object?> agentArgs(
  String command,
  Map<String, Object?> args, {
  AgentAccess level = AgentAccess.read,
}) => switch (command) {
  'learn.verify' when level != AgentAccess.setup => {...args, 'record': false},
  'project.test' when level != AgentAccess.setup => {...args, 'record': false},
  // A project an agent makes waits for the user before its checks run.
  'project.new' => {...args, 'trusted': false},
  // A run in the simulator stops after a few seconds of real time, so an
  // agent cannot keep the hub's processor busy.
  'sim.run' => {...args, simWallArg: agentSimRunWall.inMilliseconds},
  // A session an agent opens is its own: it may hold two, and each closes
  // after two idle minutes. A batch run keeps the short budget.
  'session.open' => {...args, 'owner': sessionByAgent},
  'session.runFor' => {...args, simWallArg: agentSimRunWall.inMilliseconds},
  'automation.save' ||
  'flow.save' ||
  'scene.save' ||
  'scene.capture' ||
  'link.create' => {...args, 'trusted': false},
  'device.invoke' => {...args, 'allowPairing': false, 'by': changedByAgent},
  'favourite.toggle' => {...args, 'unlocked': false, 'by': changedByAgent},
  'home.allOff' ||
  'device.findAll' ||
  'scene.undo' => {...args, 'by': changedByAgent},
  // A room sent by an agent is the agent's change, not a habit.
  'room.invoke' => {...args, 'by': changedByAgent},
  _
      when tvNameOf(command).startsWith(tvCommandPrefix) ||
          command == 'device.refresh' =>
    {...args, 'allowPairing': false},
  // Opening a USB port resets an ESP32 or an Uno, so an agent looks on
  // the network only.
  'device.discover' => {...args, 'serial': false},
  'thing.add' when args['candidate'] == null && args['driver'] == null => {
    ...args,
    'methods': agentFindMethods,
  },
  // A fresh look before listing what was found is a thing.add too.
  'thing.found' when args['scan'] == true => {
    ...args,
    'methods': agentFindMethods,
  },
  // An agent runs an automation as it is: the inputs a trigger gives
  // are not its to choose.
  'automation.run' || 'scene.run' => {
    for (final e in args.entries)
      if (e.key != 'msg' && e.key != 'trigger') e.key: e.value,
  },
  _ => args,
};

/// The access level, kept in `agent.json` next to the database, where only
/// the engine's own process can write.
class AgentAccessStore {
  AgentAccessStore(Directory home) : _file = File('${home.path}/agent.json');

  final File _file;

  Future<AgentAccess> read() async {
    try {
      final json = jsonDecode(await _file.readAsString());
      if (json is Map) {
        return AgentAccess.parse(json['access']) ?? AgentAccess.read;
      }
    } on FileSystemException {
      // Never set: the default.
    } on FormatException {
      // A damaged file falls back to the safest level.
    }
    return AgentAccess.read;
  }

  Future<void> write(AgentAccess access) async {
    final temp = File('${_file.path}.tmp');
    await temp.writeAsString(jsonEncode({'access': access.name}), flush: true);
    await temp.rename(_file.path);
  }
}
