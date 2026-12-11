import 'dart:async';
import 'dart:io' show File;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'node.dart';
import 'protocol.dart';
import 'update.dart';

// The chosen look: black background, dark green boxes, teal buttons,
// dark orange gauges, white text. Simple mode by default, Detailed on request.
const bg = Color(0xFF000000);
const box = Color(0xFF0E3A2A);
const box2 = Color(0xFF145036);
const line = Color(0xFF1E6649);
const accent = Color(0xFF11A99A);
const online = Color(0xFF5EEAD4);
const ring = Color(0xFFC2410C);
const off = Color(0xFF6B7F75);
const bad = Color(0xFFF0736A);
const white = Colors.white;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final node = NexusNode()..start();
  runApp(NexusApp(node: node));
}

class NexusApp extends StatelessWidget {
  const NexusApp({super.key, required this.node});
  final NexusNode node;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: Brightness.dark,
    ).copyWith(primary: accent, onPrimary: white, surface: box, onSurface: white);
    return MaterialApp(
      title: 'Nexus',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      darkTheme: ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        scaffoldBackgroundColor: bg,
        textTheme: ThemeData.dark().textTheme.apply(bodyColor: white, displayColor: white),
      ),
      home: HomePage(node: node),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.node});
  final NexusNode node;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _ipField = TextEditingController();
  final _updater = Updater();
  NexusNode get node => widget.node;

  @override
  void initState() {
    super.initState();
    _updater.check();
    // Another device asked this phone to update: look for the new version now.
    node.updateNudge.addListener(_updater.check);
  }

  @override
  void dispose() {
    node.updateNudge.removeListener(_updater.check);
    _ipField.dispose();
    _updater.dispose();
    super.dispose();
  }

  Widget _downloadButton(BuildContext context) => SizedBox(
        width: double.infinity,
        child: _SecondaryButton(
          label: 'Download on a PC',
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => DownloadPage(node: node))),
        ),
      );

  Widget _photosButton(BuildContext context) => SizedBox(
        width: double.infinity,
        child: _SecondaryButton(
          label: '📷 Send photos to a PC',
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PhotosPage(node: node))),
        ),
      );

  Widget _sleepButton(BuildContext context) => SizedBox(
        width: double.infinity,
        child: _SecondaryButton(
          label: "Why won't it sleep?",
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SleepPage(node: node))),
        ),
      );

  Widget _findButton(BuildContext context) => SizedBox(
        width: double.infinity,
        child: _SecondaryButton(
          label: 'Find a file on all devices',
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => FindPage(node: node))),
        ),
      );

  Widget _updateCenterButton(BuildContext context) => SizedBox(
        width: double.infinity,
        child: _SecondaryButton(
          label: 'Update center',
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => UpdateCenterPage(node: node, updater: _updater)),
          ),
        ),
      );

  /// The main PC's group first, then other groups, then the rest; inside each the
  /// main PC first, then by name.
  List<PairedPeer> get _sorted => [...node.paired]..sort((a, b) {
      final mg = node.mainPeer?.group;
      if (mg != null && a.group != b.group && (a.group == mg || b.group == mg)) return a.group == mg ? -1 : 1;
      if (node.isMain(a) != node.isMain(b)) return node.isMain(a) ? -1 : 1;
      if (a.group.isEmpty != b.group.isEmpty) return a.group.isEmpty ? 1 : -1;
      final g = a.group.toLowerCase().compareTo(b.group.toLowerCase());
      return g != 0 ? g : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

  /// After a reinstall: get the old paired devices back.
  Widget _restoreBox() => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: _Box(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Reinstalled Nexus?', style: TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            const Text(
                'If “All files access” was on before, your devices can come back without pairing again. '
                'Turn it on for Nexus, then come back here.',
                style: TextStyle(fontSize: 13)),
            const SizedBox(height: 8),
            _SecondaryButton(
              label: 'Bring back my devices',
              onPressed: () async {
                if (await node.allFilesShared()) {
                  final ok = await node.restoreAfterReinstall();
                  if (!ok && mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('No saved devices found on this phone — pair them once more.')));
                  }
                } else {
                  await node.askAllFiles();
                }
              },
            ),
          ]),
        ),
      );

  /// While nothing is kept: how to keep paired devices if Nexus is ever reinstalled.
  Widget _keepHint() => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: _Box(
          child: Row(children: [
            const Expanded(
              child: Text(
                  'Turn on “All files access” and your paired devices stay even if you reinstall Nexus.',
                  style: TextStyle(fontSize: 13)),
            ),
            const SizedBox(width: 8),
            _SecondaryButton(label: 'Turn on', onPressed: () => node.askAllFiles()),
          ]),
        ),
      );

  /// A device's name, with a star when it is the main PC.
  String _title(PairedPeer p) => node.isMain(p) ? '★ ${p.name}' : p.name;

  /// A box at the top for the main PC: open it, lock it, or wake it.
  List<Widget> _mainPcBox(BuildContext context) {
    final p = node.mainPeer;
    if (p == null) return const [];
    final st = node.statusOf(p);
    final on = st.kind == StatusKind.verified || st.kind == StatusKind.checking;
    final waking = node.waking.containsKey(p.id);
    return [
      _Box(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('★ MAIN PC', style: TextStyle(color: online, fontSize: 11, letterSpacing: 1.5)),
          Row(children: [
            _Dot(color: _statusLine(st).$1),
            const SizedBox(width: 10),
            Expanded(child: Text(p.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
            Text(_statusLine(st).$2, style: const TextStyle(fontSize: 12)),
          ]),
          const SizedBox(height: 10),
          if (on)
            Row(children: [
              Expanded(
                flex: 2,
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: accent, minimumSize: const Size(0, 46)),
                  onPressed: () => Navigator.of(context)
                      .push(MaterialPageRoute<void>(builder: (_) => ScreenViewPage(node: node, peer: p))),
                  child: const Text('Open main PC', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(child: _SecondaryButton(label: 'Lock', onPressed: () => node.sendCommand(p, 'lock'))),
            ])
          else if (p.macs.isNotEmpty)
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: accent, minimumSize: const Size(0, 46)),
                onPressed: waking ? null : () => node.wake(p),
                child: Text(waking ? 'Waking…' : 'Wake main PC', style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            )
          else
            const Text("It's off. Turn it on once with Nexus open on it, then Wake works from here.",
                style: TextStyle(fontSize: 12, color: off)),
        ]),
      ),
      const SizedBox(height: 14),
    ];
  }

  /// The sorted devices split by group ("" = no group, last).
  List<(String, List<PairedPeer>)> _grouped(List<PairedPeer> peers) {
    final out = <(String, List<PairedPeer>)>[];
    for (final p in peers) {
      if (out.isNotEmpty && out.last.$1 == p.group) {
        out.last.$2.add(p);
      } else {
        out.add((p.group, [p]));
      }
    }
    // A place for this phone's own group, even when no other device is in it.
    final my = node.myGroup;
    if (my.isNotEmpty && !out.any((x) => x.$1 == my)) {
      var at = out.indexWhere((x) => x.$1.isEmpty || x.$1.toLowerCase().compareTo(my.toLowerCase()) > 0);
      if (at < 0) at = out.length;
      out.insert(at, (my, <PairedPeer>[]));
    }
    return out;
  }

  /// "2 h 15 min", "3 days 4 h", "12 min", "under a minute".
  static String _span(int secs) {
    final d = secs ~/ 86400, h = secs ~/ 3600 % 24, m = secs ~/ 60 % 60;
    if (d > 0) return '$d day${d == 1 ? '' : 's'} $h h';
    if (h > 0) return '$h h $m min';
    if (m > 0) return '$m min';
    return 'under a minute';
  }

  /// Who is signed in, how long it's been used and on — or when it was last seen.
  List<String> _activityLines(PairedPeer p, PeerStatus st) {
    final out = <String>[];
    final online = st.kind == StatusKind.verified || st.kind == StatusKind.checking;
    final s = st.stats;
    if (online && s != null) {
      if (s.user != null) out.add('Signed in: ${s.user}');
      if (s.today != null) {
        out.add('Used today: ${_span(s.today!)}${s.total != null ? ' · in total: ${_span(s.total!)}' : ''}');
      }
      if (s.uptime != null) out.add('On for ${_span(s.uptime!)} since the last restart');
    } else if (!online) {
      if (p.lastSeen > 0) {
        final ago = DateTime.now().millisecondsSinceEpoch ~/ 1000 - p.lastSeen;
        out.add(ago < 60 ? 'Last seen just now' : 'Last seen ${_span(ago)} ago');
      } else {
        out.add('Not seen online yet');
      }
    }
    return out;
  }

  bool _isOnline(PairedPeer p) {
    final k = node.statusOf(p).kind;
    return k == StatusKind.verified || k == StatusKind.checking;
  }

  /// A group's title, with Lock / Sleep / Wake for all its computers at once.
  Widget _groupHeader(String group, List<PairedPeer> members) {
    final pcs = members.where((p) => p.controllable).toList();
    final on = pcs.where(_isOnline).toList();
    final asleep = pcs.where((p) => !_isOnline(p) && p.macs.isNotEmpty).toList();
    // This phone counts too when it is in the group.
    final meIn = group.isNotEmpty && group == node.myGroup ? 1 : 0;
    final onlineCount = members.where(_isOnline).length + meIn;
    final total = members.length + meIn;
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          if (group.isNotEmpty)
            GestureDetector(
              onTap: () => _confirmDeleteGroup(group),
              child: const Padding(
                padding: EdgeInsets.only(right: 6),
                child: Icon(Icons.delete_outline, size: 20, color: off),
              ),
            ),
          Text(group.isEmpty ? 'OTHER DEVICES' : group.toUpperCase(),
              style: const TextStyle(color: online, fontSize: 13, fontWeight: FontWeight.w800, letterSpacing: 1.2)),
          const SizedBox(width: 8),
          if (total > 0) Text('$onlineCount of $total online', style: const TextStyle(fontSize: 12)),
        ]),
        if (group.isNotEmpty && (on.isNotEmpty || asleep.isNotEmpty)) ...[
          const SizedBox(height: 6),
          Row(children: [
            if (on.isNotEmpty) ...[
              Expanded(
                child: _SecondaryButton(
                  label: 'Lock all',
                  onPressed: () {
                    for (final p in on) {
                      node.sendCommand(p, 'lock');
                    }
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _SecondaryButton(
                  label: 'Sleep all',
                  onPressed: () {
                    for (final p in on) {
                      node.sendCommand(p, 'sleep');
                    }
                  },
                ),
              ),
            ],
            if (on.isNotEmpty && asleep.isNotEmpty) const SizedBox(width: 8),
            if (asleep.isNotEmpty)
              Expanded(
                child: _SecondaryButton(
                  label: 'Wake all',
                  onPressed: () {
                    for (final p in asleep) {
                      node.wake(p);
                    }
                  },
                ),
              ),
          ]),
        ],
      ]),
    );
  }

  Future<void> _confirmDeleteGroup(String group) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: box,
        title: Text('Delete the group $group?'),
        content: const Text('The devices stay paired. They are just no longer in this group, on all your devices.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel', style: TextStyle(color: white))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB4413A)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) await node.deleteGroup(group);
  }

  /// "This phone" inside its own group.
  Widget _thisPhoneRow(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: _Box(
          padding: const EdgeInsets.fromLTRB(18, 12, 12, 12),
          child: Row(children: [
            const _Dot(color: online),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(node.myLabel, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                const Text('THIS PHONE', style: TextStyle(color: online, fontSize: 11, letterSpacing: 1.2)),
              ]),
            ),
            _SecondaryButton(label: 'Edit', onPressed: () => _editLabels(context, null)),
          ]),
        ),
      );

  /// A nickname, an icon and a group for a device, or for this phone when [p] is null.
  /// Shared with all paired devices.
  Future<void> _editLabels(BuildContext context, PairedPeer? p) async {
    const icons = ['', '🖥', '💻', '📱', '🎮', '📺', '🏠', '💼', '⭐'];
    final nickCtl = TextEditingController(text: p?.nick ?? node.myNick);
    final groupCtl = TextEditingController(text: p?.group ?? node.myGroup);
    var icon = p?.icon ?? node.myIcon;
    var isMain = p != null && node.isMain(p);
    final reported = p?.deviceName ?? node.name;
    final groups = node.groups;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          backgroundColor: box,
          title: const Text('Name, icon & group'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p == null ? 'This phone: “$reported”.' : 'It calls itself “$reported”.',
                  style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 10),
              // This phone's own name is changed with Rename.
              if (p != null)
                TextField(
                  controller: nickCtl,
                  maxLength: 40,
                  decoration: InputDecoration(labelText: 'Nickname', hintText: reported),
                ),
              const Text('Icon', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final i in icons)
                  ChoiceChip(
                    label: Text(i.isEmpty ? 'None' : i, style: TextStyle(fontSize: i.isEmpty ? 13 : 20)),
                    selected: icon == i,
                    selectedColor: accent,
                    onSelected: (_) => setLocal(() => icon = i),
                  ),
              ]),
              const SizedBox(height: 10),
              TextField(
                controller: groupCtl,
                maxLength: 30,
                decoration: const InputDecoration(labelText: 'Group', hintText: 'For example Home or Office'),
              ),
              if (groups.isNotEmpty)
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final g in groups)
                    ActionChip(label: Text(g), onPressed: () => setLocal(() => groupCtl.text = g)),
                  ActionChip(label: const Text('No group'), onPressed: () => setLocal(() => groupCtl.text = '')),
                ]),
              if (p != null && p.controllable)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeColor: accent,
                  title: const Text('★ My main PC'),
                  subtitle: const Text('Shown first everywhere, with Open, Lock and Wake buttons at the top.',
                      style: TextStyle(fontSize: 12)),
                  value: isMain,
                  onChanged: (v) => setLocal(() => isMain = v),
                ),
              const SizedBox(height: 8),
              const Text('Shared with all your paired devices, so they show the same names and groups.',
                  style: TextStyle(fontSize: 12)),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel', style: TextStyle(color: white))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok == true) {
      if (p == null) {
        await node.setMyLabels(nick: nickCtl.text, icon: icon, group: groupCtl.text);
      } else {
        await node.setLabels(p, nick: nickCtl.text, icon: icon, group: groupCtl.text);
        if (p.controllable) await node.setMain(p, isMain);
      }
    }
    nickCtl.dispose();
    groupCtl.dispose();
  }

  int get _onlineCount => node.paired.where((p) {
        final k = node.statusOf(p).kind;
        return k == StatusKind.verified || k == StatusKind.checking;
      }).length;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: node,
      builder: (context, _) {
        if (!node.ready) {
          return const Scaffold(body: Center(child: CircularProgressIndicator(color: accent)));
        }
        return Stack(children: [
          Scaffold(
            body: SafeArea(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                children: [
                  if (node.startupError != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(node.startupError!, style: const TextStyle(color: bad)),
                    ),
                  _UpdateCard(updater: _updater),
                  ...(node.detailed ? _detailed(context) : _simple(context)),
                  const SizedBox(height: 16),
                  _VersionLine(updater: _updater),
                ],
              ),
            ),
          ),
          if (node.pair != null) _PairOverlay(node: node, session: node.pair!),
        ]);
      },
    );
  }

  /* ------------------------------------------------------------ shared */

  Widget _header(BuildContext context, {String? overline, required String title}) {
    return Row(children: [
      const _Logo(size: 28),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (overline != null)
            Text(overline, style: const TextStyle(fontSize: 11, letterSpacing: 2, fontWeight: FontWeight.w700)),
          Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: 1.2)),
        ]),
      ),
      _ModeSwitch(detailed: node.detailed, onChanged: node.setDetailed),
    ]);
  }

  Widget _pairButton(String label) {
    if (node.windowOpen) {
      final left = node.windowLeft.inSeconds;
      return _Box(
        child: Row(children: [
          const Icon(Icons.wifi_tethering, color: online),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Pairing on · ${left ~/ 60}:${(left % 60).toString().padLeft(2, '0')}\nTap Pair on the other device',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          _SecondaryButton(label: 'Stop', onPressed: node.stopPairing),
        ]),
      );
    }
    return SizedBox(
      height: 52,
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontWeight: FontWeight.w800, letterSpacing: 1.2, fontSize: 15),
        ),
        onPressed: node.allowPairing,
        icon: const Icon(Icons.add),
        label: Text(label),
      ),
    );
  }

  (Color, String) _statusLine(PeerStatus st) => switch (st.kind) {
        StatusKind.verified => (online, 'Online · ${st.rttMs} ms'),
        StatusKind.checking => (online, 'Online · checking'),
        StatusKind.notAnswering => (ring, 'Not answering'),
        StatusKind.identityChanged => (bad, 'Key changed · not trusted'),
        StatusKind.offline => (off, 'Offline'),
      };

  void _pair(Seen s) => node.pairWith(PairTarget(
        host: s.addr.address,
        port: s.tcpPort,
        name: s.name,
        expectedId: s.id,
        expectedKey: s.publicKey,
      ));

  /* ------------------------------------------------------------ simple */

  List<Widget> _simple(BuildContext context) {
    final peers = _sorted;
    return [
      _header(context, title: 'NEXUS'),
      const SizedBox(height: 18),
      _pairButton('ADD DEVICE'),
      const SizedBox(height: 18),
      ..._mainPcBox(context),
      Text('$_onlineCount of ${peers.length} devices online', style: const TextStyle(fontSize: 15)),
      const SizedBox(height: 10),
      if (peers.isEmpty)
        const _Box(
          child: Text(
            'No devices yet. Open Nexus on your PC, press “+ ADD DEVICE” on one of them, then tap “Pair” on the other.',
          ),
        ),
      if (peers.isEmpty) _restoreBox(),
      if (peers.isNotEmpty && !node.kept) _keepHint(),
      for (final (g, members) in _grouped(peers)) ...[
      if (peers.any((p) => p.group.isNotEmpty) || node.myGroup.isNotEmpty) _groupHeader(g, members),
      if (g.isNotEmpty && g == node.myGroup) _thisPhoneRow(context),
      for (final p in members) ...[
        _Box(
          padding: const EdgeInsets.fromLTRB(18, 12, 12, 12),
          child: Row(children: [
            _Dot(color: _statusLine(node.statusOf(p)).$1),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_title(p), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                Text(_statusLine(node.statusOf(p)).$2),
              ]),
            ),
            _SecondaryButton(label: 'Details', onPressed: () => _showDetails(context, p)),
          ]),
        ),
        const SizedBox(height: 10),
      ],
      ],
      if (_onlineCount > 0) ...[
        const SizedBox(height: 4),
        _watchAllButton(context),
        const SizedBox(height: 10),
      ],
      _findButton(context),
      const SizedBox(height: 10),
      _downloadButton(context),
      const SizedBox(height: 10),
      _photosButton(context),
      const SizedBox(height: 10),
      _sleepButton(context),
      const SizedBox(height: 10),
      _updateCenterButton(context),
      const SizedBox(height: 10),
      for (final s in node.nearby) ...[
        const SizedBox(height: 6),
        _NearbyBox(name: s.name, sub: '${s.os} · ${s.addr.address}', onPair: node.pair == null ? () => _pair(s) : null),
      ],
      const SizedBox(height: 16),
      _PhoneSharingBox(node: node),
      const SizedBox(height: 12),
      _StayConnectedBox(node: node),
      const SizedBox(height: 12),
      _ClipboardBox(node: node),
      const SizedBox(height: 24),
      Center(
        child: TextButton(
          onPressed: () => _rename(context),
          child: Text('This phone: ${node.myLabel}', style: const TextStyle(color: white)),
        ),
      ),
      Center(
        child: TextButton(
          onPressed: () => _editLabels(context, null),
          child: const Text('Icon & group for this phone', style: TextStyle(color: online)),
        ),
      ),
    ];
  }

  /* ---------------------------------------------------------- detailed */

  List<Widget> _detailed(BuildContext context) {
    final peers = _sorted;
    return [
      _header(context, overline: 'CONTROL CENTER', title: 'MY DEVICES'),
      const SizedBox(height: 16),
      _pairButton('ALLOW PAIRING'),
      const SizedBox(height: 14),
      ..._mainPcBox(context),
      Row(children: [
        Expanded(child: _Tile(label: 'ONLINE', value: _onlineCount)),
        const SizedBox(width: 8),
        Expanded(child: _Tile(label: 'PAIRED', value: peers.length)),
        const SizedBox(width: 8),
        Expanded(child: _Tile(label: 'NEARBY', value: node.nearby.length)),
      ]),
      const SizedBox(height: 14),
      if (peers.isEmpty)
        const _Box(child: Text('No paired devices yet. Press “ALLOW PAIRING” on one device, then “Pair” on the other.')),
      if (peers.isEmpty) _restoreBox(),
      if (peers.isNotEmpty && !node.kept) _keepHint(),
      for (final (g, members) in _grouped(peers)) ...[
        if (peers.any((p) => p.group.isNotEmpty) || node.myGroup.isNotEmpty) _groupHeader(g, members),
        if (g.isNotEmpty && g == node.myGroup) _thisPhoneRow(context),
        for (final p in members) ...[_deviceCard(context, p), const SizedBox(height: 12)],
      ],
      for (final s in node.nearby) ...[
        _NearbyBox(
          label: 'NEW SIGNAL',
          name: s.name,
          sub: '${s.os} · ${s.addr.address}',
          onPair: node.pair == null ? () => _pair(s) : null,
        ),
        const SizedBox(height: 10),
      ],
      const SizedBox(height: 6),
      _pairByIp(context),
      const SizedBox(height: 18),
      if (_onlineCount > 0) ...[
        _watchAllButton(context),
        const SizedBox(height: 12),
      ],
      _findButton(context),
      const SizedBox(height: 12),
      _downloadButton(context),
      const SizedBox(height: 12),
      _photosButton(context),
      const SizedBox(height: 12),
      _sleepButton(context),
      const SizedBox(height: 12),
      _updateCenterButton(context),
      const SizedBox(height: 12),
      _activity(),
      const SizedBox(height: 12),
      _PhoneSharingBox(node: node),
      const SizedBox(height: 12),
      _StayConnectedBox(node: node),
      const SizedBox(height: 12),
      _ClipboardBox(node: node),
      const SizedBox(height: 12),
      _Box(
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('● THIS PHONE', style: TextStyle(color: online, fontSize: 11, letterSpacing: 1.5)),
              Text(node.myLabel, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              Text('key ${node.fingerprintText}', style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
            ]),
          ),
          Column(children: [
            _SecondaryButton(label: 'Rename', onPressed: () => _rename(context)),
            const SizedBox(height: 6),
            _SecondaryButton(label: 'Icon & group', onPressed: () => _editLabels(context, null)),
          ]),
        ]),
      ),
    ];
  }

  Widget _watchAllButton(BuildContext context) => SizedBox(
        width: double.infinity,
        child: _SecondaryButton(
          label: 'Watch all screens',
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => ScreenGridPage(node: node)),
          ),
        ),
      );

  Widget _deviceCard(BuildContext context, PairedPeer p) {
    final st = node.statusOf(p);
    final (color, text) = _statusLine(st);
    final isOnline = st.kind == StatusKind.verified || st.kind == StatusKind.checking;
    final addr = node.addressOf(p);
    return GestureDetector(
      onTap: () => _showDetails(context, p),
      child: Container(
      decoration: BoxDecoration(
        color: box,
        borderRadius: BorderRadius.circular(12),
        border: Border(
          top: BorderSide(color: isOnline ? online : line, width: 3),
          left: const BorderSide(color: line),
          right: const BorderSide(color: line),
          bottom: const BorderSide(color: line),
        ),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_title(p).toUpperCase(), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: .5)),
              Text('${p.os}${addr != null ? ' · $addr' : ''}', style: const TextStyle(fontSize: 12.5)),
            ]),
          ),
          Text(text.toUpperCase(),
              style: TextStyle(color: color, fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 1)),
        ]),
        const SizedBox(height: 14),
        if (isOnline)
          Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
            _Gauge(value: st.stats?.cpu, label: 'CPU'),
            _Gauge(value: st.stats?.ram, label: 'RAM'),
            _Gauge(value: st.stats?.battery, label: 'BATTERY'),
          ])
        else
          Container(
            height: 76,
            alignment: Alignment.center,
            decoration: BoxDecoration(border: Border.all(color: line), borderRadius: BorderRadius.circular(8)),
            child: const Text('Not reachable right now'),
          ),
        const SizedBox(height: 10),
        for (final line in _activityLines(p, st)) Text(line, style: const TextStyle(fontSize: 12.5)),
        if (isOnline)
          for (final w in st.stats?.disk ?? const <String>[])
            Text('⚠ $w', style: const TextStyle(fontSize: 12.5, color: bad, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
            child: Text('key ${_fp(p.id)}', style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5)),
          ),
          _SecondaryButton(label: 'Remove', onPressed: () => _confirmRemove(context, p)),
        ]),
      ]),
      ),
    );
  }

  /// The fingerprint is the device ID shown as `3F9A 0C21 77DE 51B0`, same as on the PC.
  String _fp(String id) => id.toUpperCase().replaceAllMapped(RegExp(r'.{4}'), (m) => '${m[0]} ').trim();

  Widget _pairByIp(BuildContext context) {
    void go() {
      final input = _ipField.text.trim();
      if (input.isEmpty || node.pair != null) return;
      var host = input;
      var port = defaultTcpPort;
      final i = input.lastIndexOf(':');
      if (i > 0) {
        host = input.substring(0, i);
        port = int.tryParse(input.substring(i + 1)) ?? defaultTcpPort;
      }
      FocusScope.of(context).unfocus();
      node.pairWith(PairTarget(host: host, port: port, name: host));
    }

    return Row(children: [
      Expanded(
        child: TextField(
          controller: _ipField,
          style: const TextStyle(color: white),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Not listed? Pair by IP address',
            labelStyle: const TextStyle(color: white),
            hintText: '192.168.1.31',
            filled: true,
            fillColor: box,
            isDense: true,
            enabledBorder: OutlineInputBorder(borderSide: const BorderSide(color: line), borderRadius: BorderRadius.circular(10)),
            focusedBorder: OutlineInputBorder(borderSide: const BorderSide(color: accent), borderRadius: BorderRadius.circular(10)),
          ),
          onSubmitted: (_) => go(),
        ),
      ),
      const SizedBox(width: 8),
      _SecondaryButton(label: 'Pair', onPressed: go),
    ]);
  }

  Widget _activity() {
    return Container(
      decoration: BoxDecoration(color: box, borderRadius: BorderRadius.circular(12), border: Border.all(color: line)),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          iconColor: white,
          collapsedIconColor: white,
          title: Text('ACTIVITY (${node.log.length})', style: const TextStyle(fontWeight: FontWeight.w700, letterSpacing: 1)),
          children: [
            for (final l in node.log.take(40))
              ListTile(
                dense: true,
                leading: Text(_ago(l.at), style: const TextStyle(fontFamily: 'monospace', color: white)),
                title: Text(l.text, style: const TextStyle(color: white)),
              ),
          ],
        ),
      ),
    );
  }

  /* ------------------------------------------------------------ dialogs */

  void _showDetails(BuildContext context, PairedPeer p) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: box,
      showDragHandle: true,
      // Let the sheet grow taller and scroll, so the bottom buttons can always be reached.
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => ListenableBuilder(
        listenable: node,
        builder: (ctx, _) {
          if (!node.isPaired(p.id)) return const SizedBox(height: 80);
          final st = node.statusOf(p);
          final (color, text) = _statusLine(st);
          final addr = node.addressOf(p);
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 28 + MediaQuery.of(ctx).padding.bottom),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.name.toUpperCase(), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Row(children: [_Dot(color: color), const SizedBox(width: 8), Text(text)]),
              const SizedBox(height: 18),
              Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
                _Gauge(value: st.stats?.cpu, label: 'CPU'),
                _Gauge(value: st.stats?.ram, label: 'RAM'),
                _Gauge(value: st.stats?.battery, label: 'BATTERY'),
              ]),
              const SizedBox(height: 18),
              Text('${p.os}${addr != null ? ' · $addr' : ''}'),
              for (final line in _activityLines(p, st)) Text(line),
              for (final w in st.stats?.disk ?? const <String>[])
                Text('⚠ $w', style: const TextStyle(color: bad, fontWeight: FontWeight.w700)),
              Text('key ${_fp(p.id)}', style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
              const SizedBox(height: 16),
              ..._powerControls(context, p, st),
              if (st.kind == StatusKind.verified || st.kind == StatusKind.checking) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: _SecondaryButton(
                    label: 'Browse files',
                    onPressed: () {
                      Navigator.pop(ctx);
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(builder: (_) => FileBrowserPage(node: node, peer: p)),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: _SecondaryButton(
                    label: 'View screen',
                    onPressed: () {
                      Navigator.pop(ctx);
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(builder: (_) => ScreenViewPage(node: node, peer: p)),
                      );
                    },
                  ),
                ),
                if (p.controllable) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: _SecondaryButton(
                      label: 'View all monitors',
                      onPressed: () {
                        Navigator.pop(ctx);
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(builder: (_) => ScreenGridPage(node: node, onlyPeer: p)),
                        );
                      },
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: _SecondaryButton(
                    label: 'Apps and monitoring',
                    onPressed: () {
                      Navigator.pop(ctx);
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(builder: (_) => MonitorPage(node: node, peer: p)),
                      );
                    },
                  ),
                ),
                if (p.controllable) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: _SecondaryButton(
                      label: 'Automation',
                      onPressed: () {
                        Navigator.pop(ctx);
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(builder: (_) => AutomationPage(node: node, peer: p)),
                        );
                      },
                    ),
                  ),
                ],
              ],
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: _SecondaryButton(
                  label: 'Name, icon & group',
                  onPressed: () {
                    Navigator.pop(ctx);
                    _editLabels(context, p);
                  },
                ),
              ),
              const SizedBox(height: 8),
              _SecondaryButton(
                label: 'Remove device',
                onPressed: () async {
                  Navigator.pop(ctx);
                  await _confirmRemove(context, p);
                },
              ),
            ]),
          );
        },
      ),
    );
  }

  /// Lock / Sleep / Restart / Shut down (when the computer is online) and Wake (when it's offline).
  /// Only shown for computers — a phone can't be controlled this way.
  List<Widget> _powerControls(BuildContext context, PairedPeer p, PeerStatus st) {
    if (!p.controllable) return const [];
    final isOnline = st.kind == StatusKind.verified || st.kind == StatusKind.checking;
    if (isOnline) {
      return [
        Row(children: [
          Expanded(child: _SecondaryButton(label: 'Lock', onPressed: () => node.sendCommand(p, 'lock'))),
          const SizedBox(width: 8),
          Expanded(child: _SecondaryButton(label: 'Sleep', onPressed: () => node.sendCommand(p, 'sleep'))),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: _SecondaryButton(label: 'Restart', onPressed: () => _confirmPower(context, p, 'restart'))),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: white,
                backgroundColor: box2,
                side: const BorderSide(color: bad),
                minimumSize: const Size(0, 44),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                textStyle: const TextStyle(fontWeight: FontWeight.w700),
              ),
              onPressed: () => _confirmPower(context, p, 'shutdown'),
              child: const Text('Shut down'),
            ),
          ),
        ]),
      ];
    }
    if (p.macs.isEmpty) {
      return [
        SizedBox(
          width: double.infinity,
          height: 46,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(disabledBackgroundColor: box2, disabledForegroundColor: off),
            onPressed: null,
            icon: const Icon(Icons.power_settings_new),
            label: const Text('Wake'),
          ),
        ),
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            "Nexus doesn't know this PC's network card yet. Turn the PC on once with Nexus open on it "
            '(build 31 or newer) — after that, Wake works.',
            style: TextStyle(fontSize: 12, color: off),
          ),
        ),
      ];
    }
    {
      final since = node.waking[p.id];
      final failed = node.wakeFailed.contains(p.id);
      final hint = node.wakeHints[p.id];
      final String? tip = failed
          ? "It didn't wake up. On that PC: open Nexus → Settings → Set up waking, connect it with a network cable, "
              'and check that Wake-on-LAN is on in its BIOS.'
          : switch (hint) {
              'wifi' => "That PC uses Wi-Fi. Most PCs can't be woken over Wi-Fi — a network cable works best.",
              'off' => "Waking isn't set up on that PC. On it, open Nexus → Settings → Set up waking.",
              _ => null,
            };
      return [
        SizedBox(
          width: double.infinity,
          height: 46,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: white,
              disabledBackgroundColor: box2,
              disabledForegroundColor: white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              textStyle: const TextStyle(fontWeight: FontWeight.w800),
            ),
            onPressed: since == null ? () => node.wake(p) : null,
            icon: since == null
                ? const Icon(Icons.power_settings_new)
                : const SizedBox(
                    width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: white)),
            label: Text(since == null ? 'Wake' : 'Waking… (can take up to a minute)'),
          ),
        ),
        if (tip != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(tip, style: TextStyle(fontSize: 12, color: failed ? bad : off)),
          ),
      ];
    }
    return const [];
  }

  Future<void> _confirmPower(BuildContext context, PairedPeer p, String action) async {
    final label = action == 'restart' ? 'Restart' : 'Shut down';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: box,
        title: Text('$label ${p.name}?'),
        content: Text('This will $action the computer now.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel', style: TextStyle(color: white))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB4413A)),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Yes, $label'),
          ),
        ],
      ),
    );
    if (ok == true) await node.sendCommand(p, action);
  }

  Future<void> _rename(BuildContext context) async {
    final ctl = TextEditingController(text: node.name);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: box,
        title: const Text('Name this phone'),
        content: TextField(
          controller: ctl,
          autofocus: true,
          maxLength: 40,
          decoration: const InputDecoration(helperText: 'Other devices see this name'),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel', style: TextStyle(color: white))),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctl.text), child: const Text('Save')),
        ],
      ),
    );
    ctl.dispose();
    if (result != null) await node.rename(result);
  }

  Future<void> _confirmRemove(BuildContext context, PairedPeer p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: box,
        title: Text('Remove ${p.name}?'),
        content: const Text('It will no longer be trusted by this phone. You can pair again later.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel', style: TextStyle(color: white))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB4413A)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (ok == true) await node.removePeer(p.id);
  }
}

String _ago(DateTime at) {
  final s = DateTime.now().difference(at).inSeconds;
  if (s < 60) return '${s}s';
  if (s < 3600) return '${s ~/ 60}m';
  return '${s ~/ 3600}h';
}

/* ------------------------------------------------------------ pieces */

class _Box extends StatelessWidget {
  const _Box({required this.child, this.padding = const EdgeInsets.all(16)});
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: padding,
        decoration: BoxDecoration(color: box, borderRadius: BorderRadius.circular(12), border: Border.all(color: line)),
        child: DefaultTextStyle.merge(style: const TextStyle(color: white), child: child),
      );
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color});
  final Color color;
  @override
  Widget build(BuildContext context) =>
      Container(width: 12, height: 12, decoration: BoxDecoration(color: color, shape: BoxShape.circle));
}

class _SecondaryButton extends StatelessWidget {
  const _SecondaryButton({required this.label, required this.onPressed});
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => OutlinedButton(
        style: OutlinedButton.styleFrom(
          foregroundColor: white,
          backgroundColor: box2,
          side: const BorderSide(color: line),
          minimumSize: const Size(0, 44),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
        onPressed: onPressed,
        child: Text(label),
      );
}

class _Tile extends StatelessWidget {
  const _Tile({required this.label, required this.value});
  final String label;
  final int value;

  @override
  Widget build(BuildContext context) => _Box(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(fontSize: 11, letterSpacing: 1.5, fontWeight: FontWeight.w700)),
          Text(value.toString().padLeft(2, '0'), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
        ]),
      );
}

class _NearbyBox extends StatelessWidget {
  const _NearbyBox({this.label = 'Found nearby', required this.name, required this.sub, required this.onPair});
  final String label, name, sub;
  final VoidCallback? onPair;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(18, 12, 12, 12),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: accent)),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: const TextStyle(color: online, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1)),
              Text(name, style: const TextStyle(color: white, fontSize: 17, fontWeight: FontWeight.w700)),
              Text(sub, style: const TextStyle(color: white, fontSize: 12)),
            ]),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: white,
              minimumSize: const Size(0, 44),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              textStyle: const TextStyle(fontWeight: FontWeight.w800),
            ),
            onPressed: onPair,
            child: const Text('Pair'),
          ),
        ]),
      );
}

class _ModeSwitch extends StatelessWidget {
  const _ModeSwitch({required this.detailed, required this.onChanged});
  final bool detailed;
  final ValueChanged<bool> onChanged;

  Widget _seg(String label, bool value) {
    final on = detailed == value;
    return GestureDetector(
      onTap: on ? null : () => onChanged(value),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(color: on ? accent : Colors.transparent, borderRadius: BorderRadius.circular(8)),
        child: Text(label, style: const TextStyle(color: white, fontWeight: FontWeight.w700, fontSize: 13)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Simple or detailed view',
        child: Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(color: box, borderRadius: BorderRadius.circular(10), border: Border.all(color: line)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [_seg('Simple', false), _seg('Detailed', true)]),
        ),
      );
}

class _Logo extends StatelessWidget {
  const _Logo({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: Stack(alignment: Alignment.center, children: [
          Transform.rotate(
            angle: math.pi / 4,
            child: Container(
              width: size * 0.68,
              height: size * 0.68,
              decoration: BoxDecoration(border: Border.all(color: accent, width: 2)),
            ),
          ),
          Text('N', style: TextStyle(color: white, fontWeight: FontWeight.w800, fontSize: size * 0.4)),
        ]),
      );
}

class _Gauge extends StatelessWidget {
  const _Gauge({required this.value, required this.label});
  final double? value;
  final String label;

  @override
  Widget build(BuildContext context) => Column(children: [
        SizedBox(
          width: 66,
          height: 66,
          child: CustomPaint(
            painter: _GaugePainter(value),
            child: Center(
              child: Text(value == null ? '—' : '${value!.round()}%',
                  style: const TextStyle(color: white, fontWeight: FontWeight.w700, fontSize: 14)),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(label, style: const TextStyle(color: white, fontSize: 11, letterSpacing: 1.2, fontWeight: FontWeight.w700)),
      ]);
}

class _GaugePainter extends CustomPainter {
  _GaugePainter(this.value);
  final double? value;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final r = rect.deflate(4);
    final track = Paint()
      ..color = line
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5;
    canvas.drawArc(r, 0, math.pi * 2, false, track);
    final v = value;
    if (v != null && v > 0) {
      final arc = Paint()
        ..color = ring
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(r, -math.pi / 2, math.pi * 2 * (v.clamp(0, 100) / 100), false, arc);
    }
  }

  @override
  bool shouldRepaint(_GaugePainter old) => old.value != value;
}

/// Browse a paired device's files: navigate folders, download, and upload.
class FileBrowserPage extends StatefulWidget {
  const FileBrowserPage({super.key, required this.node, required this.peer, this.initialPath = const []});
  final NexusNode node;
  final PairedPeer peer;

  /// The folder to open first (path parts), for example from a search result.
  final List<String> initialPath;

  @override
  State<FileBrowserPage> createState() => _FileBrowserPageState();
}

class _FileBrowserPageState extends State<FileBrowserPage> {
  final List<String> _path = [];
  List<FsEntry> _entries = [];
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String? _status;

  NexusNode get node => widget.node;
  PairedPeer get peer => widget.peer;
  String get _rel => _path.join('/');

  @override
  void initState() {
    super.initState();
    _path.addAll(widget.initialPath);
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await node.fsList(peer, _rel);
      if (!mounted) return;
      setState(() {
        _entries = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _entries = [];
        _loading = false;
        _error = e is NexusError ? e.message : '$e';
      });
    }
  }

  void _into(String name) {
    setState(() => _path.add(name));
    _load();
  }

  void _up() {
    if (_path.isEmpty) return;
    setState(() => _path.removeLast());
    _load();
  }

  String _child(String name) => _path.isEmpty ? name : '$_rel/$name';

  Future<void> _download(FsEntry e) async {
    setState(() {
      _busy = true;
      _status = 'Downloading ${e.name}…';
    });
    try {
      final saved = await node.fsGet(peer, _child(e.name), e.name);
      if (mounted) setState(() => _status = 'Saved to $saved');
    } catch (err) {
      if (mounted) setState(() => _status = 'Download failed: ${err is NexusError ? err.message : err}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _upload() async {
    final picked = await FilePicker.platform.pickFiles();
    final path = picked?.files.single.path;
    if (path == null) return;
    setState(() {
      _busy = true;
      _status = 'Uploading…';
    });
    try {
      final saved = await node.fsPut(peer, path);
      if (mounted) setState(() => _status = 'Uploaded $saved to ${peer.name}’s “Nexus Inbox”');
    } catch (err) {
      if (mounted) setState(() => _status = 'Upload failed: ${err is NexusError ? err.message : err}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: box,
        foregroundColor: white,
        title: Text('${peer.name} · files', style: const TextStyle(fontWeight: FontWeight.w700)),
        actions: [
          IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh)),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: accent,
        foregroundColor: white,
        onPressed: _busy ? null : _upload,
        icon: const Icon(Icons.upload_file),
        label: const Text('Upload'),
      ),
      body: Column(
        children: [
          // Breadcrumb
          Container(
            width: double.infinity,
            color: box,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(children: [
              const Icon(Icons.folder_open, size: 16, color: online),
              const SizedBox(width: 8),
              Expanded(
                child: Text('/${_path.join('/')}',
                    style: const TextStyle(color: white, fontFamily: 'monospace', fontSize: 13), overflow: TextOverflow.ellipsis),
              ),
              if (_path.isNotEmpty)
                TextButton(onPressed: _busy ? null : _up, child: const Text('Up', style: TextStyle(color: online))),
            ]),
          ),
          if (_busy) const LinearProgressIndicator(color: accent, backgroundColor: box2, minHeight: 2),
          if (_status != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(_status!, style: const TextStyle(color: online, fontSize: 13)),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text(_error!, style: const TextStyle(color: bad)),
            ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator(color: accent))
                : ListView(
                    children: [
                      for (final e in _entries)
                        ListTile(
                          leading: Icon(e.dir ? Icons.folder : Icons.insert_drive_file, color: e.dir ? online : white),
                          title: Text(e.name, style: const TextStyle(color: white)),
                          subtitle: e.dir ? null : Text(_humanSize(e.size), style: const TextStyle(color: off)),
                          trailing: e.dir
                              ? const Icon(Icons.chevron_right, color: white)
                              : IconButton(
                                  icon: const Icon(Icons.download, color: online),
                                  onPressed: _busy ? null : () => _download(e),
                                ),
                          onTap: e.dir ? () => _into(e.name) : null,
                        ),
                      if (_entries.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(child: Text('This folder is empty', style: TextStyle(color: off))),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

String _humanSize(int bytes) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var v = bytes.toDouble();
  var i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  return i == 0 ? '$bytes B' : '${v.toStringAsFixed(1)} ${units[i]}';
}

/// Covers the screen while a pairing is in progress.
class _PairOverlay extends StatelessWidget {
  const _PairOverlay({required this.node, required this.session});
  final NexusNode node;
  final PairSession session;

  @override
  Widget build(BuildContext context) {
    final s = session;
    final title = s.role == Role.outgoing ? 'Pair with ${s.peerName}' : '${s.peerName} wants to pair';
    final code = s.code ?? '';
    final cancel = Align(alignment: Alignment.centerRight, child: _SecondaryButton(label: 'Cancel', onPressed: node.closePair));

    final List<Widget> body = switch (s.phase) {
      Phase.connecting => [
          Row(children: [
            const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: accent)),
            const SizedBox(width: 12),
            Expanded(child: Text('Connecting to ${s.peerName}…')),
          ]),
          const SizedBox(height: 16),
          cancel,
        ],
      Phase.compare || Phase.waiting => [
          Text('Check that ${s.peerName} shows the same number:'),
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 14),
            decoration: BoxDecoration(color: box2, borderRadius: BorderRadius.circular(12)),
            child: Text(
              code.length == 6 ? '${code.substring(0, 3)} ${code.substring(3)}' : code,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 42, fontWeight: FontWeight.w800, fontFamily: 'monospace', letterSpacing: 2),
            ),
          ),
          const SizedBox(height: 18),
          if (s.phase == Phase.compare)
            Row(children: [
              Expanded(child: _SecondaryButton(label: "Don't match", onPressed: () => s.answer(false))),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: white,
                    minimumSize: const Size(0, 44),
                    textStyle: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  onPressed: () => s.answer(true),
                  child: const Text('Numbers match'),
                ),
              ),
            ])
          else ...[
            Row(children: [
              const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: accent)),
              const SizedBox(width: 12),
              Expanded(child: Text('Waiting for ${s.peerName} to confirm…')),
            ]),
            const SizedBox(height: 10),
            cancel,
          ],
        ],
      Phase.done => [
          Row(children: [
            const Icon(Icons.check_circle, color: online),
            const SizedBox(width: 10),
            Expanded(child: Text('Paired with ${s.peerName}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700))),
          ]),
          const SizedBox(height: 6),
          const Text('It now shows in your device list.'),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: accent, foregroundColor: white),
              onPressed: node.closePair,
              child: const Text('Done'),
            ),
          ),
        ],
      Phase.failed => [
          Text(s.error ?? 'Pairing failed', style: const TextStyle(color: bad)),
          const SizedBox(height: 16),
          Align(alignment: Alignment.centerRight, child: _SecondaryButton(label: 'Close', onPressed: node.closePair)),
        ],
    };

    return Positioned.fill(
      child: Container(
        color: Colors.black87,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Material(
            color: box,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: line)),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: DefaultTextStyle.merge(
                style: const TextStyle(color: white),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 14),
                    ...body,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Live view of a paired device's screen. Keeps this phone's screen awake while
/// open (as requested), and shows incoming JPEG frames as they arrive.
class ScreenViewPage extends StatefulWidget {
  const ScreenViewPage({super.key, required this.node, required this.peer, this.monitor = 0});

  final NexusNode node;
  final PairedPeer peer;

  /// Which monitor of a PC to show first (0 = its main monitor).
  final int monitor;

  @override
  State<ScreenViewPage> createState() => _ScreenViewPageState();
}

/// Picture presets for screen viewing.
enum ViewQuality {
  smooth('Smooth · 60 fps', 60, 1600, 65),
  balanced('Balanced · 30 fps', 30, 1920, 75),
  sharp('Sharp · 30 fps', 30, 2560, 85);

  const ViewQuality(this.label, this.fps, this.maxW, this.quality);
  final String label;
  final int fps;
  final int maxW;
  final int quality;
}

class _ScreenViewPageState extends State<ScreenViewPage> {
  /// Two sliders: that PC's own Windows volume (with mute) and how loud its sound
  /// plays on this phone.
  Future<void> _volumeSheet() async {
    final node = widget.node, p = widget.peer;
    (int, bool)? pc;
    String? err;
    double? dragging;
    var asked = false;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: box,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        Future<void> send({int? level, bool? mute}) async {
          try {
            final r = await node.pcVolume(p, level: level, mute: mute);
            pc = r;
            err = null;
          } catch (e) {
            err = e is NexusError ? e.message : '$e';
          }
          if (ctx.mounted) set(() => dragging = null);
        }

        if (!asked) {
          asked = true;
          send();
        }
        final cur = pc;
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text("${p.name}'s volume", style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            if (err != null) Text(err!, style: const TextStyle(color: bad, fontSize: 13)),
            if (cur == null && err == null) const Padding(padding: EdgeInsets.all(8), child: Text('Reading…')),
            if (cur != null)
              Row(children: [
                IconButton(
                  tooltip: cur.$2 ? 'Unmute' : 'Mute',
                  icon: Icon(cur.$2 ? Icons.volume_off : Icons.volume_up, color: cur.$2 ? bad : online),
                  onPressed: () => send(mute: !cur.$2),
                ),
                Expanded(
                  child: Slider(
                    value: dragging ?? cur.$1.toDouble(),
                    min: 0,
                    max: 100,
                    divisions: 100,
                    activeColor: accent,
                    label: '${(dragging ?? cur.$1.toDouble()).round()} %',
                    onChanged: (v) => set(() => dragging = v),
                    onChangeEnd: (v) => send(level: v.round()),
                  ),
                ),
                SizedBox(width: 44, child: Text('${(dragging ?? cur.$1.toDouble()).round()} %')),
              ]),
            const SizedBox(height: 12),
            const Text('My volume', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            const Text('How loud you hear that PC on this phone', style: TextStyle(fontSize: 12, color: off)),
            Row(children: [
              const Icon(Icons.headphones, color: white),
              Expanded(
                child: Slider(
                  value: node.listenVolume * 100,
                  min: 0,
                  max: 100,
                  divisions: 100,
                  activeColor: accent,
                  onChanged: (v) => set(() => node.listenVolume = v / 100),
                ),
              ),
              SizedBox(width: 44, child: Text('${(node.listenVolume * 100).round()} %')),
            ]),
          ]),
        );
      }),
    );
  }

  StreamSubscription<ScreenFrame>? _sub;
  late int _monitor = widget.monitor;
  int _mons = 1;
  StreamSubscription<(int, Uint8List)>? _soundSub;
  bool _sound = false;
  Uint8List? _frame;
  int _w = 0, _h = 0, _count = 0;
  String? _error;
  ViewQuality _quality = ViewQuality.balanced;
  bool _fullscreen = false;
  final _zoom = TransformationController();
  bool _zoomed = false;

  // Frames-per-second readout.
  Timer? _fpsTimer;
  int _fpsFrames = 0;
  double _fps = 0;
  DateTime? _lastFrameAt;

  // Remote control.
  bool _control = false;
  bool _ctlBusy = false;
  bool _dragging = false;
  ScreenControl? _ctl;
  String? _ctlError;
  final _typed = TextEditingController();
  final _typeFocus = FocusNode();
  String _sent = '';

  ScreenControl? get _live => (_ctl?.isOpen ?? false) ? _ctl : null;

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable();
    _zoom.addListener(() {
      final zoomed = _zoom.value.getMaxScaleOnAxis() > 1.01;
      if (zoomed != _zoomed && mounted) setState(() => _zoomed = zoomed);
    });
    _fpsTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _fps = (_count - _fpsFrames).toDouble();
        _fpsFrames = _count;
      });
    });
    _listen();
  }

  /// Tries the picture again a few seconds after the link drops.
  Timer? _retry;

  void _reconnectSoon(String why) {
    if (!mounted) return;
    setState(() => _error = '$why — reconnecting…');
    _retry?.cancel();
    _retry = Timer(const Duration(seconds: 3), () {
      if (mounted) _listen();
    });
  }

  void _listen() {
    _retry?.cancel();
    _sub?.cancel();
    _sub = widget.node
        .screenStream(widget.peer,
            fps: _quality.fps, maxW: _quality.maxW, quality: _quality.quality, monitor: _monitor)
        .listen(
      (f) {
        if (!mounted) return;
        setState(() {
          _mons = f.mons;
          _frame = f.jpeg;
          _w = f.w;
          _h = f.h;
          _count++;
          _lastFrameAt = DateTime.now();
          _error = null;
        });
      },
      onError: (Object e) => _reconnectSoon('$e'),
      onDone: () => _reconnectSoon('The connection ended'),
      cancelOnError: true,
    );
  }

  void _setQuality(ViewQuality q) {
    if (q == _quality) return;
    setState(() {
      _quality = q;
      _error = null;
    });
    _listen();
  }

  /// Shows another monitor of the same PC.
  void _setMonitor(int m) {
    if (m == _monitor) return;
    setState(() {
      _monitor = m;
      _frame = null;
      _error = null;
    });
    _ctl?.monitor = m;
    _zoom.value = Matrix4.identity();
    _listen();
  }

  /// Plays the PC's sound on this phone while on.
  void _setSound(bool on) {
    setState(() => _sound = on);
    _soundSub?.cancel();
    _soundSub = null;
    widget.node.soundStop();
    if (!on) return;
    var started = false;
    _soundSub = widget.node.soundStream(widget.peer).listen(
      (chunk) {
        if (!started) {
          started = true;
          widget.node.soundPlay(chunk.$1);
        }
        widget.node.soundWrite(chunk.$2);
      },
      onError: (Object e) {
        widget.node.soundStop();
        if (!mounted) return;
        setState(() => _sound = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Sound: $e')));
      },
      cancelOnError: true,
    );
  }

  void _showAllMonitors() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => ScreenGridPage(node: widget.node, onlyPeer: widget.peer)),
    );
  }

  void _setFullscreen(bool on) {
    setState(() => _fullscreen = on);
    SystemChrome.setEnabledSystemUIMode(on ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
  }

  @override
  void dispose() {
    _retry?.cancel();
    _sub?.cancel();
    if (_soundSub != null) {
      _soundSub!.cancel();
      widget.node.soundStop();
    }
    _fpsTimer?.cancel();
    _ctl?.close();
    _typed.dispose();
    _typeFocus.dispose();
    _zoom.dispose();
    if (_fullscreen) SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    WakelockPlus.disable();
    super.dispose();
  }

  Future<void> _setControl(bool on) async {
    setState(() {
      _control = on;
      _ctlError = null;
    });
    if (!on || _live != null || _ctlBusy) return;
    setState(() => _ctlBusy = true);
    try {
      final c = await widget.node.screenControl(widget.peer);
      if (!mounted) {
        c.close();
        return;
      }
      c.monitor = _monitor;
      setState(() => _ctl = c);
    } catch (e) {
      if (mounted) {
        setState(() {
          _ctlError = '$e';
          _control = false;
        });
      }
    } finally {
      if (mounted) setState(() => _ctlBusy = false);
    }
  }

  (double, double) _norm(Offset p, Size s) =>
      ((p.dx / s.width).clamp(0.0, 1.0).toDouble(), (p.dy / s.height).clamp(0.0, 1.0).toDouble());

  /// Live typing: sends what was added to the field, or backspaces for what was removed.
  void _onTyped(String v) {
    final c = _live;
    if (c != null) {
      var same = 0;
      while (same < v.length && same < _sent.length && v.codeUnitAt(same) == _sent.codeUnitAt(same)) {
        same++;
      }
      for (var i = 0; i < _sent.length - same; i++) {
        c.key('backspace');
      }
      final added = v.substring(same);
      if (added.isNotEmpty) c.text(added);
    }
    _sent = v;
  }

  void _onSubmit(String _) {
    _live?.key('enter');
    _typed.clear();
    _sent = '';
    _typeFocus.requestFocus();
  }

  bool get _isLive => _lastFrameAt != null && DateTime.now().difference(_lastFrameAt!) < const Duration(seconds: 4);

  Widget _picture() {
    final picture =
        Image.memory(_frame!, gaplessPlayback: true, filterQuality: FilterQuality.medium, fit: BoxFit.fill);
    return LayoutBuilder(builder: (ctx, area) {
      final aspect = (_w > 0 && _h > 0) ? _w / _h : 16 / 9;
      var dw = area.maxWidth, dh = dw / aspect;
      if (dh > area.maxHeight) {
        dh = area.maxHeight;
        dw = dh * aspect;
      }
      final size = Size(dw, dh);
      final c = _live;
      final controlling = _control && c != null;
      Widget img = SizedBox(width: dw, height: dh, child: picture);
      if (_control && c != null) {
        // One finger drives the other device; two fingers pinch-zoom (handled by
        // InteractiveViewer). Positions here are in picture coordinates, so zoom
        // does not change where taps land.
        img = GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) {
            final (x, y) = _norm(d.localPosition, size);
            c.click('left', x, y);
          },
          onLongPressStart: (d) {
            final (x, y) = _norm(d.localPosition, size);
            c.click('right', x, y);
          },
          onPanStart: (d) {
            final (x, y) = _norm(d.localPosition, size);
            _dragging = true;
            c.button('left', true, x, y);
          },
          onPanUpdate: (d) {
            final (x, y) = _norm(d.localPosition, size);
            c.move(x, y);
          },
          onPanEnd: (_) {
            if (_dragging) c.button('left', false);
            _dragging = false;
          },
          onPanCancel: () {
            if (_dragging) c.button('left', false);
            _dragging = false;
          },
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(border: Border.all(color: online, width: 1.5)),
            child: img,
          ),
        );
      }
      return InteractiveViewer(
        transformationController: _zoom,
        maxScale: 6,
        panEnabled: !controlling,
        child: SizedBox(width: area.maxWidth, height: area.maxHeight, child: Center(child: img)),
      );
    });
  }

  Widget _toolbar() {
    final live = _isLive;
    return Container(
      color: bg,
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
      child: Row(children: [
        Icon(Icons.circle, size: 10, color: live ? online : off),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            _frame == null
                ? (live ? 'LIVE' : 'Connecting…')
                : '${live ? 'LIVE' : 'WAITING'} · $_w×$_h · ${_fps.toStringAsFixed(0)} fps',
            style: TextStyle(color: live ? online : off, fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ),
        IconButton(
            tooltip: _sound ? 'Sound on — tap to mute' : 'Hear this device',
            icon: Icon(_sound ? Icons.volume_up : Icons.volume_off, color: _sound ? online : white),
            onPressed: () => _setSound(!_sound),
          ),
        if (widget.peer.controllable)
          IconButton(
            tooltip: 'Volume',
            icon: const Icon(Icons.tune, color: white),
            onPressed: _volumeSheet,
          ),
        if (_mons > 1)
          PopupMenuButton<int>(
            tooltip: 'Monitor',
            initialValue: _monitor,
            onSelected: (m) => m < 0 ? _showAllMonitors() : _setMonitor(m),
            color: box,
            itemBuilder: (_) => [
              for (var m = 0; m < _mons; m++)
                PopupMenuItem(value: m, child: Text('Monitor ${m + 1}', style: const TextStyle(color: white))),
              const PopupMenuItem(value: -1, child: Text('Show all monitors', style: TextStyle(color: white))),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(children: [
                const Icon(Icons.monitor, color: white, size: 20),
                const SizedBox(width: 4),
                Text('${_monitor + 1}/$_mons', style: const TextStyle(color: white, fontSize: 13)),
              ]),
            ),
          ),
        PopupMenuButton<ViewQuality>(
          tooltip: 'Picture quality',
          initialValue: _quality,
          onSelected: _setQuality,
          color: box,
          itemBuilder: (_) => [
            for (final q in ViewQuality.values)
              PopupMenuItem(value: q, child: Text(q.label, style: const TextStyle(color: white))),
          ],
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(children: [
              const Icon(Icons.high_quality, color: white, size: 20),
              const SizedBox(width: 4),
              Text(_quality.label, style: const TextStyle(color: white, fontSize: 13)),
            ]),
          ),
        ),
        if (_zoomed)
          IconButton(
            tooltip: 'Fit to screen',
            icon: const Icon(Icons.fit_screen, color: white),
            onPressed: () => _zoom.value = Matrix4.identity(),
          ),
        IconButton(
          tooltip: 'Pop out — a small floating window over your other apps',
          icon: const Icon(Icons.picture_in_picture_alt, color: white),
          onPressed: _popOut,
        ),
        IconButton(
          tooltip: 'Fullscreen',
          icon: const Icon(Icons.fullscreen, color: white),
          onPressed: () => _setFullscreen(true),
        ),
      ]),
    );
  }

  Widget _controlBar() {
    final c = _live;
    Widget chip(String label, void Function(ScreenControl) act) => Padding(
          padding: const EdgeInsets.only(right: 6),
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: white,
              side: const BorderSide(color: line),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              minimumSize: const Size(44, 40),
            ),
            onPressed: c == null ? null : () => act(c),
            child: Text(label),
          ),
        );
    return Container(
      color: bg,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _typed,
            focusNode: _typeFocus,
            enabled: c != null,
            autocorrect: false,
            enableSuggestions: false,
            style: const TextStyle(color: white),
            textInputAction: TextInputAction.send,
            onChanged: _onTyped,
            onSubmitted: _onSubmit,
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Type here — it appears on the other screen',
              hintStyle: const TextStyle(color: off),
              filled: true,
              fillColor: box,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
            ),
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                chip('⌫', (c) => c.key('backspace')),
                chip('Enter', (c) => c.key('enter')),
                chip('Tab', (c) => c.key('tab')),
                chip('Esc / Back', (c) => c.key('escape')),
                chip('Start / Home', (c) => c.key('win')),
                chip('←', (c) => c.key('left')),
                chip('↑', (c) => c.key('up')),
                chip('↓', (c) => c.key('down')),
                chip('→', (c) => c.key('right')),
                chip('Scroll ▲', (c) => c.scroll(3)),
                chip('Scroll ▼', (c) => c.scroll(-3)),
                chip('Alt+Tab', (c) => c.key('tab', ['alt'])),
                chip('Ctrl+C', (c) => c.key('c', ['ctrl'])),
                chip('Ctrl+V', (c) => c.key('v', ['ctrl'])),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _body() {
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Text(_error!, style: const TextStyle(color: bad), textAlign: TextAlign.center),
      );
    }
    if (_frame == null) {
      return const Column(mainAxisSize: MainAxisSize.min, children: [
        CircularProgressIndicator(color: accent),
        SizedBox(height: 14),
        Text('Connecting to the screen…', style: TextStyle(color: white)),
      ]);
    }
    return _picture();
  }

  /// Shrinks Nexus into a floating window showing just this screen. Drag it around,
  /// pinch to resize, tap it to go back to the full app.
  Future<void> _popOut() async {
    if (_fullscreen) _setFullscreen(false);
    final ok = await widget.node.enterPip(_w, _h);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This phone can\'t show a floating window — turn on "Picture-in-picture" for Nexus in Android settings')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: widget.node.pip,
      builder: (context, floating, _) {
        if (!floating) return _page(context);
        // In the floating window: only the picture.
        return Scaffold(
          backgroundColor: Colors.black,
          body: Center(
            child: _frame != null
                ? Image.memory(_frame!, gaplessPlayback: true, fit: BoxFit.contain)
                : const CircularProgressIndicator(color: accent),
          ),
        );
      },
    );
  }

  Widget _page(BuildContext context) {
    if (_fullscreen) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _setFullscreen(false);
        },
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(children: [
            Positioned.fill(child: Center(child: _body())),
            Positioned(
              top: 8,
              right: 8,
              child: Row(children: [
                _RoundIcon(
                  icon: _control ? Icons.touch_app : Icons.pan_tool_outlined,
                  tooltip: _control ? 'Control is on' : 'Control is off',
                  active: _control,
                  onTap: (_ctlBusy || _frame == null) ? null : () => _setControl(!_control),
                ),
                const SizedBox(width: 8),
                _RoundIcon(icon: Icons.fullscreen_exit, tooltip: 'Exit fullscreen', onTap: () => _setFullscreen(false)),
              ]),
            ),
          ]),
        ),
      );
    }
    final String status;
    if (_ctlError != null) {
      status = _ctlError!;
    } else if (_control && _live != null) {
      status = 'Tap = click · Hold = right-click · Drag = drag · Pinch = zoom';
    } else {
      status = 'Pinch to zoom · this phone stays on while viewing';
    }
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: bg,
        foregroundColor: white,
        title: Text(_mons > 1 ? '${widget.peer.name} · ${_monitor + 1}' : widget.peer.name),
        actions: [
          Text(_ctlBusy ? 'Connecting…' : 'Control', style: const TextStyle(color: white)),
          Switch(
            value: _control,
            activeTrackColor: accent,
            onChanged: (_ctlBusy || _frame == null) ? null : _setControl,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          _toolbar(),
          Expanded(child: Center(child: _body())),
          if (_control) _controlBar(),
          Container(
            width: double.infinity,
            color: bg,
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
            child: Text(
              status,
              style: TextStyle(color: _ctlError != null ? bad : off, fontSize: 12),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}

/// A small round translucent button used over the picture in fullscreen.
class _RoundIcon extends StatelessWidget {
  const _RoundIcon({required this.icon, required this.tooltip, required this.onTap, this.active = false});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: (active ? accent : Colors.black).withValues(alpha: 0.6),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Padding(padding: const EdgeInsets.all(10), child: Icon(icon, color: white, size: 22)),
        ),
      ),
    );
  }
}

/// Several screens at once: a live tile for every online paired device, or (with
/// [onlyPeer]) one tile for every monitor of one PC.
class ScreenGridPage extends StatefulWidget {
  const ScreenGridPage({super.key, required this.node, this.onlyPeer});

  final NexusNode node;
  final PairedPeer? onlyPeer;

  @override
  State<ScreenGridPage> createState() => _ScreenGridPageState();
}

class _ScreenGridPageState extends State<ScreenGridPage> {
  /// How many monitors the one PC has (learned from its first picture).
  int _count = 1;

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable();
  }

  @override
  void dispose() {
    WakelockPlus.disable();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: bg,
        foregroundColor: white,
        title: Text(widget.onlyPeer == null ? 'All screens' : '${widget.onlyPeer!.name} — all monitors'),
      ),
      body: widget.onlyPeer != null ? _onePc(widget.onlyPeer!) : ListenableBuilder(
        listenable: widget.node,
        builder: (context, _) {
          final peers = widget.node.paired.where((p) {
            final k = widget.node.statusOf(p).kind;
            return k == StatusKind.verified || k == StatusKind.checking;
          }).toList()
            ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
          if (peers.isEmpty) {
            return const Center(child: Text('No devices are online right now', style: TextStyle(color: white)));
          }
          return LayoutBuilder(builder: (context, area) {
            final columns = (area.maxWidth / 340).floor().clamp(1, 4);
            return GridView.count(
              crossAxisCount: columns,
              padding: const EdgeInsets.all(10),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 16 / 11,
              children: [for (final p in peers) _LiveTile(key: ValueKey(p.id), node: widget.node, peer: p)],
            );
          });
        },
      ),
    );
  }

  Widget _onePc(PairedPeer p) {
    return LayoutBuilder(builder: (context, area) {
      final columns = (area.maxWidth / 340).floor().clamp(1, 4);
      return GridView.count(
        crossAxisCount: columns,
        padding: const EdgeInsets.all(10),
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 16 / 11,
        children: [
          for (var m = 0; m < _count; m++)
            _LiveTile(
              key: ValueKey('${p.id}#$m'),
              node: widget.node,
              peer: p,
              monitor: m,
              fixed: true,
              onMons: m == 0
                  ? (n) {
                      if (n != _count && mounted) setState(() => _count = n);
                    }
                  : null,
            ),
        ],
      );
    });
  }
}

/// One small live screen in the grid; tap it to open the full viewer.
class _LiveTile extends StatefulWidget {
  const _LiveTile({super.key, required this.node, required this.peer, this.monitor = 0, this.fixed = false, this.onMons});

  final NexusNode node;
  final PairedPeer peer;

  /// Which monitor to show; with [fixed] false a button switches between them.
  final int monitor;
  final bool fixed;

  /// Told how many monitors the PC has.
  final void Function(int)? onMons;

  @override
  State<_LiveTile> createState() => _LiveTileState();
}

class _LiveTileState extends State<_LiveTile> {
  StreamSubscription<ScreenFrame>? _sub;
  late int _monitor = widget.monitor;
  int _mons = 1;
  Uint8List? _frame;
  String? _error;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Timer? _retry;

  void _again(String why) {
    if (!mounted) return;
    setState(() => _error = '$why — reconnecting…');
    _retry?.cancel();
    _retry = Timer(const Duration(seconds: 3), () {
      if (mounted) _start();
    });
  }

  void _start() {
    _retry?.cancel();
    _sub?.cancel();
    _sub = widget.node.screenStream(widget.peer, fps: 5, maxW: 960, quality: 60, monitor: _monitor).listen(
      (f) {
        if (!mounted) return;
        if (f.mons != _mons) widget.onMons?.call(f.mons);
        setState(() {
          _frame = f.jpeg;
          _mons = f.mons;
        });
      },
      onError: (Object e) => _again('$e'),
      onDone: () => _again('The connection ended'),
      cancelOnError: true,
    );
  }

  @override
  void dispose() {
    _retry?.cancel();
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () async {
        _retry?.cancel();
        _sub?.cancel(); // free the connection while the big viewer is open
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => ScreenViewPage(node: widget.node, peer: widget.peer, monitor: _monitor),
          ),
        );
        if (mounted) {
          setState(() => _error = null);
          _start();
        }
      },
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF050807),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: _frame != null ? online : line),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(children: [
          Positioned.fill(
            child: _frame != null
                ? Image.memory(_frame!, gaplessPlayback: true, fit: BoxFit.contain)
                : Center(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        _error ?? 'Connecting…',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: _error != null ? bad : off, fontSize: 12),
                      ),
                    ),
                  ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              color: Colors.black.withValues(alpha: 0.55),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Row(children: [
                Icon(Icons.circle, size: 9, color: _frame != null ? online : off),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                      _mons > 1 ? '${widget.peer.name} · monitor ${_monitor + 1}/$_mons' : widget.peer.name,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: white, fontWeight: FontWeight.w700)),
                ),
                if (_mons > 1 && !widget.fixed)
                  GestureDetector(
                    onTap: () {
                      setState(() {
                        _monitor = (_monitor + 1) % _mons;
                        _frame = null;
                        _error = null;
                      });
                      _start();
                    },
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8),
                      child: Row(children: [
                        Icon(Icons.monitor, size: 16, color: online),
                        SizedBox(width: 3),
                        Text('Next', style: TextStyle(color: online, fontSize: 12, fontWeight: FontWeight.w700)),
                      ]),
                    ),
                  ),
                const Icon(Icons.open_in_full, size: 16, color: white),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Lets paired devices see and control this phone. Screen sharing needs Android's
/// "start casting" prompt each time; control needs the Nexus Accessibility service.
class _PhoneSharingBox extends StatefulWidget {
  const _PhoneSharingBox({required this.node});

  final NexusNode node;

  @override
  State<_PhoneSharingBox> createState() => _PhoneSharingBoxState();
}

class _PhoneSharingBoxState extends State<_PhoneSharingBox> with WidgetsBindingObserver {
  bool _sharing = false;
  bool _control = false;
  bool _sound = false;
  bool _battery = true;
  bool _files = false;
  bool _busy = false;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
    // Sharing can also be stopped from the notification, so check now and then.
    _poll = Timer.periodic(const Duration(seconds: 3), (_) => _refresh());
  }

  @override
  void dispose() {
    _poll?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Only check while Nexus is on screen, to save battery.
    _poll?.cancel();
    _poll = null;
    if (state == AppLifecycleState.resumed) {
      _refresh();
      _poll = Timer.periodic(const Duration(seconds: 3), (_) => _refresh());
    }
  }

  Future<void> _refresh() async {
    final sharing = await widget.node.isScreenShared();
    final control = await widget.node.controlEnabled();
    final sound = await widget.node.soundAllowed();
    final battery = await widget.node.batteryFree();
    final files = await widget.node.allFilesShared();
    if (mounted &&
        (sharing != _sharing || control != _control || sound != _sound || battery != _battery || files != _files)) {
      setState(() {
        _sharing = sharing;
        _control = control;
        _sound = sound;
        _battery = battery;
        _files = files;
      });
    }
  }

  Future<void> _toggleSharing(bool on) async {
    setState(() => _busy = true);
    if (on) {
      final ok = await widget.node.startScreenShare();
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Screen sharing was not allowed')),
        );
      }
    } else {
      await widget.node.stopScreenShare();
    }
    await Future<void>.delayed(const Duration(milliseconds: 400));
    await _refresh();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return _Box(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('SHARE THIS PHONE', style: TextStyle(color: online, fontSize: 11, letterSpacing: 1.5)),
        const SizedBox(height: 6),
        Row(children: [
          const Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text("Share this phone's screen", style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              Text('Paired devices can see it. Android asks first and shows a notification while sharing.',
                  style: TextStyle(fontSize: 12)),
            ]),
          ),
          Switch(value: _sharing, activeTrackColor: accent, onChanged: _busy ? null : _toggleSharing),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Let paired devices control this phone',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              Text(
                _control
                    ? 'On — paired devices can tap, swipe and type while viewing.'
                    : 'Off — turn on "Nexus remote control" in Accessibility settings.',
                style: TextStyle(fontSize: 12, color: _control ? online : off),
              ),
            ]),
          ),
          _SecondaryButton(
            label: _control ? 'Settings' : 'Turn on',
            onPressed: () => widget.node.openControlSettings(),
          ),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Let paired devices hear this phone',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              Text(
                _sound
                    ? 'Allowed — they can turn on sound while your screen is shared.'
                    : 'Android asks once. Works while the screen is shared.',
                style: TextStyle(fontSize: 12, color: _sound ? online : off),
              ),
            ]),
          ),
          if (!_sound)
            _SecondaryButton(
              label: 'Allow',
              onPressed: () async {
                await widget.node.allowSound();
                await Future<void>.delayed(const Duration(seconds: 1));
                await _refresh();
              },
            ),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Keep sharing when the phone is locked',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              Text(
                _battery
                    ? 'On — Android won\'t stop Nexus to save battery.'
                    : 'Android may stop sharing to save battery. Tap Allow, then choose "Allow".',
                style: TextStyle(fontSize: 12, color: _battery ? online : off),
              ),
            ]),
          ),
          if (!_battery)
            _SecondaryButton(
              label: 'Allow',
              onPressed: () => widget.node.askBatteryFree(),
            ),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text("Let paired devices browse this phone's files",
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              Text(
                _files
                    ? 'On — your PCs can browse, search and download your photos, downloads and folders.'
                    : 'Off — PCs only see the Nexus folder. Tap Allow, then turn on Nexus.',
                style: TextStyle(fontSize: 12, color: _files ? online : off),
              ),
            ]),
          ),
          _SecondaryButton(
            label: _files ? 'Settings' : 'Allow',
            onPressed: () => widget.node.askAllFiles(),
          ),
        ]),
      ]),
    );
  }
}

/// "Stay connected": keeps the phone reachable while Nexus is closed (to ring it, send
/// files, see its battery), plus the two Android settings that stop it being closed.
class _StayConnectedBox extends StatefulWidget {
  const _StayConnectedBox({required this.node});
  final NexusNode node;

  @override
  State<_StayConnectedBox> createState() => _StayConnectedBoxState();
}

class _StayConnectedBoxState extends State<_StayConnectedBox> with WidgetsBindingObserver {
  bool _on = false;
  bool _battery = true;
  bool? _autostart;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final on = await widget.node.keepAlive();
    final battery = await widget.node.batteryFree();
    final autostart = await widget.node.autostart();
    if (mounted && (on != _on || battery != _battery || autostart != _autostart)) {
      setState(() {
        _on = on;
        _battery = battery;
        _autostart = autostart;
      });
    }
  }

  Future<void> _toggle(bool on) async {
    setState(() => _on = on);
    await widget.node.setKeepAlive(on);
    if (on && !_battery) await widget.node.askBatteryFree();
  }

  Widget _step(String title, String text, bool done, String button, VoidCallback onPressed) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(children: [
        Icon(done ? Icons.check_circle : Icons.radio_button_unchecked, size: 18, color: done ? online : off),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
            Text(text, style: const TextStyle(fontSize: 12)),
          ]),
        ),
        _SecondaryButton(label: button, onPressed: onPressed),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return _Box(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('STAY CONNECTED', style: TextStyle(color: online, fontSize: 11, letterSpacing: 1.5)),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Reachable when Nexus is closed', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              Text(
                _on
                    ? 'On — your PCs can ring this phone, send it files and see its battery, even with the '
                        'screen off. Nexus rests in the background and uses very little battery.'
                    : 'Off — your PCs can only reach this phone while Nexus is open.',
                style: const TextStyle(fontSize: 12),
              ),
            ]),
          ),
          Switch(value: _on, activeTrackColor: accent, onChanged: _toggle),
        ]),
        if (_on) ...[
          _step(
            'Battery: No restrictions',
            _battery ? 'Done.' : 'Otherwise Android stops Nexus to save battery.',
            _battery,
            _battery ? 'Settings' : 'Allow',
            () => widget.node.askBatteryFree(),
          ),
          _step(
            'Autostart',
            switch (_autostart) {
              true => 'Done.',
              false => 'Turn on Nexus in the Autostart list so it starts again after a restart.',
              null => "Nexus can't check this on your phone. If you turned it on, you're done.",
            },
            _autostart ?? false,
            _autostart == true ? 'Settings' : 'Open',
            () => widget.node.openAutostart(),
          ),
        ],
      ]),
    );
  }
}

/// Shared clipboard: on/off, "Send clipboard now", "Send photos & files", and the last
/// thing that arrived. Android only lets the app in front read the clipboard, so new
/// text or pictures are sent when Nexus is opened (or with the button). Things from
/// other devices arrive any time. "Share → Nexus" in any app sends photos and files too.
class _ClipboardBox extends StatefulWidget {
  const _ClipboardBox({required this.node});
  final NexusNode node;

  @override
  State<_ClipboardBox> createState() => _ClipboardBoxState();
}

class _ClipboardBoxState extends State<_ClipboardBox> with WidgetsBindingObserver {
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.node.onScreen();
    widget.node.checkClipboard();
    widget.node.takeShared();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      widget.node.takeShared();
      widget.node.checkClipboard();
    }
  }

  Future<void> _sendFiles() async {
    final picked = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (picked == null) return;
    final files = [
      for (final f in picked.files)
        if (f.path != null) {'path': f.path, 'name': f.name, 'size': f.size}
    ];
    setState(() => _sending = true);
    await widget.node.sendFiles(files, wait: false);
    if (mounted) setState(() => _sending = false);
  }

  Future<void> _send() async {
    setState(() => _sending = true);
    final n = await widget.node.sendClipboard();
    if (!mounted) return;
    setState(() => _sending = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(n > 0 ? 'Sent to $n device${n == 1 ? '' : 's'}' : 'Nothing was sent — see Activity'),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final node = widget.node;
    final last = node.lastClipText;
    return _Box(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('SHARED CLIPBOARD', style: TextStyle(color: online, fontSize: 11, letterSpacing: 1.5)),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Copy here, paste on your PC', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              Text(
                node.shareClipboard
                    ? 'Text and files copied on your PC land here (pictures in the Gallery, other files in '
                        'Downloads › Nexus). Text or a picture you copy here is sent when you open Nexus. '
                        'To send photos or files, tap Share in any app and pick Nexus.'
                    : 'Off — nothing is sent or received.',
                style: TextStyle(fontSize: 12, color: node.shareClipboard ? white : off),
              ),
            ]),
          ),
          Switch(value: node.shareClipboard, activeTrackColor: accent, onChanged: node.setShareClipboard),
        ]),
        if (node.shareClipboard) ...[
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: _SecondaryButton(
              label: _sending ? 'Sending…' : 'Send clipboard now',
              onPressed: _sending ? null : _send,
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: _SecondaryButton(
              label: 'Send photos & files to PC',
              onPressed: _sending ? null : _sendFiles,
            ),
          ),
          ValueListenableBuilder<String?>(
            valueListenable: node.fileStatus,
            builder: (context, status, _) => status == null
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(children: [
                      const SizedBox(
                          width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: accent)),
                      const SizedBox(width: 8),
                      Expanded(child: Text(status, style: const TextStyle(fontSize: 12))),
                    ]),
                  ),
          ),
        ],
        if (last != null) ...[
          const SizedBox(height: 10),
          Text('Last from ${node.lastClipFrom ?? 'a device'}:', style: const TextStyle(color: off, fontSize: 12)),
          const SizedBox(height: 2),
          Text(last, maxLines: 3, overflow: TextOverflow.ellipsis),
        ],
      ]),
    );
  }
}

/// Shown at the top of the home screen when a newer Nexus is available.
class _UpdateCard extends StatelessWidget {
  const _UpdateCard({required this.updater});

  final Updater updater;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: updater,
      builder: (context, _) {
        final u = updater;
        if (!(u.hasUpdate || u.phase == UpdatePhase.installing)) return const SizedBox.shrink();
        final downloading = u.phase == UpdatePhase.downloading;
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: box2,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: accent),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.system_update, color: online),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Nexus build ${u.newBuild} is available',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                  ),
                ),
                if (!downloading && u.phase != UpdatePhase.installing)
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: accent),
                    onPressed: u.install,
                    child: const Text('Update'),
                  ),
              ]),
              if (downloading) ...[
                const SizedBox(height: 10),
                LinearProgressIndicator(value: u.progress > 0 ? u.progress : null, color: online, backgroundColor: line),
                const SizedBox(height: 4),
                Text('Downloading… ${(u.progress * 100).toStringAsFixed(0)}%', style: const TextStyle(fontSize: 12)),
              ],
              if (u.message != null) ...[
                const SizedBox(height: 6),
                Text(u.message!, style: const TextStyle(fontSize: 12, color: white)),
              ],
            ]),
          ),
        );
      },
    );
  }
}

/// "Nexus build N · Check for updates" at the bottom of the home screen.
class _VersionLine extends StatelessWidget {
  const _VersionLine({required this.updater});

  final Updater updater;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: updater,
      builder: (context, _) {
        final status = switch (updater.phase) {
          UpdatePhase.checking => 'Checking for updates…',
          UpdatePhase.upToDate => 'Up to date',
          UpdatePhase.failed => updater.message ?? 'Could not check',
          UpdatePhase.available || UpdatePhase.downloading => 'Update available',
          UpdatePhase.installing => 'Installing…',
          UpdatePhase.idle => '',
        };
        return Column(children: [
          Text('Nexus build $appBuild${status.isEmpty ? '' : ' · $status'}',
              style: const TextStyle(color: off, fontSize: 12)),
          TextButton(
            onPressed: updater.phase == UpdatePhase.checking ? null : updater.check,
            child: const Text('Check for updates', style: TextStyle(color: online)),
          ),
        ]);
      },
    );
  }
}

/// "Apps and monitoring" for one device: live CPU and memory graphs, disks, uptime,
/// battery and the running apps, with the option to end an app.
class MonitorPage extends StatefulWidget {
  const MonitorPage({super.key, required this.node, required this.peer});

  final NexusNode node;
  final PairedPeer peer;

  @override
  State<MonitorPage> createState() => _MonitorPageState();
}

class _MonitorPageState extends State<MonitorPage> {
  static const _history = 90;
  MonitorLink? _link;
  Timer? _timer;
  Map<String, dynamic>? _snap;
  String? _error;
  String? _notice;
  final _cpu = <double>[];
  final _ram = <double>[];
  String _search = '';
  bool _byCpu = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _connect();
  }

  Future<void> _connect() async {
    try {
      final link = await widget.node.monitorOpen(widget.peer);
      if (!mounted) {
        link.close();
        return;
      }
      _link = link;
      await _refresh();
      _timer = Timer.periodic(const Duration(seconds: 2), (_) => _refresh());
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _refresh() async {
    final link = _link;
    if (link == null || _busy) return;
    _busy = true;
    try {
      final s = await link.snapshot();
      if (!mounted) return;
      setState(() {
        _snap = s;
        _error = null;
        final cpu = (s['cpu'] as num?)?.toDouble();
        if (cpu != null) _cpu.add(cpu);
        final used = (s['ram_used'] as num?)?.toDouble() ?? 0;
        final total = (s['ram_total'] as num?)?.toDouble() ?? 0;
        if (total > 0) _ram.add(used / total * 100);
        while (_cpu.length > _history) {
          _cpu.removeAt(0);
        }
        while (_ram.length > _history) {
          _ram.removeAt(0);
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      _busy = false;
    }
  }

  Future<void> _end(String name) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: box,
        title: const Text('End this app?'),
        content: Text('End $name on ${widget.peer.name}? Anything unsaved in it will be lost.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: accent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('End app'),
          ),
        ],
      ),
    );
    if (ok != true || _link == null) return;
    setState(() => _notice = 'Ending $name…');
    try {
      final r = await _link!.endApp(name);
      final n = (r['count'] as num?)?.toInt() ?? 0;
      if (mounted) setState(() => _notice = 'Ended $name ($n process${n == 1 ? '' : 'es'})');
      await _refresh();
    } catch (e) {
      if (mounted) setState(() => _notice = '$e');
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _link?.close();
    super.dispose();
  }

  static String _uptime(int secs) {
    final d = secs ~/ 86400, h = secs ~/ 3600 % 24, m = secs ~/ 60 % 60;
    if (d > 0) return '$d d $h h';
    if (h > 0) return '$h h $m min';
    return '$m min';
  }

  Widget _card(String title, String value, List<double> hist, Color color) {
    return Expanded(
      child: _Box(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(color: off, fontSize: 12)),
          const SizedBox(height: 2),
          Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          SizedBox(
            height: 44,
            width: double.infinity,
            child: CustomPaint(painter: _Spark(List.of(hist), color, _history)),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = _snap;
    final children = <Widget>[];
    if (_error != null) {
      children.add(Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(_error!, style: const TextStyle(color: bad)),
      ));
    }
    if (s == null) {
      if (_error == null) {
        children.add(const Padding(
          padding: EdgeInsets.all(40),
          child: Center(child: CircularProgressIndicator(color: accent)),
        ));
      }
    } else {
      final cpu = (s['cpu'] as num?)?.toDouble();
      final used = (s['ram_used'] as num?)?.toInt() ?? 0;
      final total = (s['ram_total'] as num?)?.toInt() ?? 0;
      children.add(Row(children: [
        if (cpu != null) _card('CPU', '${cpu.toStringAsFixed(0)}%', _cpu, online),
        if (cpu != null && total > 0) const SizedBox(width: 10),
        if (total > 0) _card('Memory', '${_humanSize(used)} of ${_humanSize(total)}', _ram, ring),
      ]));
      final facts = <String>[
        if (s['uptime'] is num) 'On for ${_uptime((s['uptime'] as num).toInt())}',
        if (s['battery'] is num) 'Battery ${(s['battery'] as num).toStringAsFixed(0)}%',
        if (s['cores'] is num) '${s['cores']} CPU cores',
      ];
      if (facts.isNotEmpty) {
        children.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Text(facts.join(' · '), style: const TextStyle(color: off)),
        ));
      }
      for (final d in (s['disks'] as List? ?? const [])) {
        if (d is! Map) continue;
        final t = (d['total'] as num?)?.toInt() ?? 0;
        final f = (d['free'] as num?)?.toInt() ?? 0;
        if (t <= 0) continue;
        children.add(Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Disk ${d['name']} · ${_humanSize(f)} free of ${_humanSize(t)}', style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 4),
            LinearProgressIndicator(value: 1 - f / t, color: online, backgroundColor: line, minHeight: 6),
          ]),
        ));
      }
      if (s['note'] is String) {
        children.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(s['note'] as String, style: const TextStyle(color: off)),
        ));
      }
      final apps = (s['apps'] as List? ?? const []).whereType<Map>().toList();
      if (apps.isNotEmpty) {
        final canEnd = s['can_end'] == true;
        final needle = _search.toLowerCase();
        final shown = apps.where((a) => needle.isEmpty || '${a['name']}'.toLowerCase().contains(needle)).toList()
          ..sort((a, b) => ((b[_byCpu ? 'cpu' : 'mem'] as num?) ?? 0).compareTo((a[_byCpu ? 'cpu' : 'mem'] as num?) ?? 0));
        children.addAll([
          const SizedBox(height: 8),
          Text('RUNNING APPS (${apps.length})',
              style: const TextStyle(color: online, fontSize: 11, letterSpacing: 1.5, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(
              child: TextField(
                onChanged: (v) => setState(() => _search = v),
                style: const TextStyle(color: white),
                decoration: InputDecoration(
                  isDense: true,
                  prefixIcon: const Icon(Icons.search, color: off),
                  hintText: 'Search apps',
                  hintStyle: const TextStyle(color: off),
                  filled: true,
                  fillColor: box,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                ),
              ),
            ),
            const SizedBox(width: 8),
            ChoiceChip(label: const Text('Memory'), selected: !_byCpu, onSelected: (_) => setState(() => _byCpu = false)),
            const SizedBox(width: 6),
            ChoiceChip(label: const Text('CPU'), selected: _byCpu, onSelected: (_) => setState(() => _byCpu = true)),
          ]),
          if (_notice != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_notice!, style: const TextStyle(color: online)),
            ),
          if (!canEnd)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Ending apps is off — turn on "Allow remote control" in that PC\'s Settings.',
                  style: TextStyle(color: off, fontSize: 12)),
            ),
          const SizedBox(height: 6),
          for (final a in shown)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(color: box, borderRadius: BorderRadius.circular(10)),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(
                      ((a['count'] as num?) ?? 1) > 1 ? '${a['name']}  ×${a['count']}' : '${a['name']}',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      'CPU ${((a['cpu'] as num?) ?? 0).toStringAsFixed(1)}% · ${_humanSize(((a['mem'] as num?) ?? 0).toInt())}',
                      style: const TextStyle(color: off, fontSize: 12),
                    ),
                  ]),
                ),
                if (canEnd && a['protected'] != true)
                  TextButton(
                    onPressed: () => _end('${a['name']}'),
                    child: const Text('End', style: TextStyle(color: bad)),
                  ),
              ]),
            ),
        ]);
      }
    }
    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        foregroundColor: white,
        title: Text('${widget.peer.name} — apps'),
      ),
      body: ListView(padding: const EdgeInsets.all(14), children: children),
    );
  }
}

/// A tiny line graph of recent values (0–100).
class _Spark extends CustomPainter {
  _Spark(this.values, this.color, this.capacity);

  final List<double> values;
  final Color color;
  final int capacity;

  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()..color = const Color(0xFF060A08);
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(4)), bgPaint);
    if (values.length < 2) return;
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = size.width - (values.length - 1 - i) / (capacity - 1) * size.width;
      final y = size.height - 2 - values[i].clamp(0, 100) / 100 * (size.height - 4);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(_Spark old) => true;
}

/* ------------------------------------------------------------ automation */

const _dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _actionTypes = ['lock', 'sleep', 'restart', 'shutdown', 'wake', 'open', 'end_app'];
const _actionLabels = ['Lock', 'Sleep', 'Restart', 'Shut down', 'Wake', 'Open…', 'End app'];

String _two(int n) => n.toString().padLeft(2, '0');

String _daysText(List<int> days) {
  final d = days.where((x) => x >= 0 && x < 7).toSet().toList()..sort();
  final k = d.join(',');
  if (d.isEmpty || k == '0,1,2,3,4,5,6') return 'Every day';
  if (k == '0,1,2,3,4') return 'Weekdays';
  if (k == '5,6') return 'Weekends';
  return d.map((i) => _dayNames[i]).join(', ');
}

/// "Weekdays at 23:00", "After 30 min idle", "When Nexus starts".
String _whenText(Map<String, dynamic> when) {
  switch (when['type']) {
    case 'time':
      final days = (when['days'] as List? ?? const []).whereType<num>().map((e) => e.toInt()).toList();
      return '${_daysText(days)} at ${_two((when['hour'] as num?)?.toInt() ?? 0)}:${_two((when['minute'] as num?)?.toInt() ?? 0)}';
    case 'idle':
      return 'After ${when['minutes']} min with nobody using the PC';
    default:
      return 'When Nexus starts';
  }
}

/// "Put this PC to sleep", "Shut down Gaming PC", "Open https://…".
String _actionText(Map<String, dynamic> rule, String pcName, List<Map<String, dynamic>> devices) {
  final action = (rule['action'] as Map?)?.cast<String, dynamic>() ?? const {};
  final tid = rule['target'] as String?;
  var target = pcName;
  if (tid != null) {
    target = 'a removed device';
    for (final d in devices) {
      if (d['id'] == tid) target = '${d['name']}';
    }
  }
  switch (action['type']) {
    case 'lock':
      return 'Lock $target';
    case 'sleep':
      return 'Put $target to sleep';
    case 'restart':
      return 'Restart $target';
    case 'shutdown':
      return 'Shut down $target';
    case 'wake':
      return 'Wake $target';
    case 'open':
      return 'Open ${action['what']}';
    case 'end_app':
      return 'End ${action['name']}';
    default:
      return '${action['type']}';
  }
}

/// A computer's automations: rules it runs by itself (at a time, when idle, or when
/// Nexus starts). They live on the PC, so they keep working when the phone is away.
class AutomationPage extends StatefulWidget {
  const AutomationPage({super.key, required this.node, required this.peer});

  final NexusNode node;
  final PairedPeer peer;

  @override
  State<AutomationPage> createState() => _AutomationPageState();
}

class _AutomationPageState extends State<AutomationPage> {
  AutoLink? _link;
  List<Map<String, dynamic>> _rules = [];
  List<Map<String, dynamic>> _devices = [];
  bool _canEdit = false;
  bool _loaded = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _connect();
  }

  @override
  void dispose() {
    _link?.close();
    super.dispose();
  }

  Future<void> _connect() async {
    try {
      final link = await widget.node.autoOpen(widget.peer);
      if (!mounted) {
        link.close();
        return;
      }
      _link = link;
      _apply(await link.list());
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  void _apply(Map<String, dynamic> v) {
    if (!mounted) return;
    setState(() {
      _rules = (v['rules'] as List? ?? const []).whereType<Map>().map((m) => m.cast<String, dynamic>()).toList();
      _devices = (v['devices'] as List? ?? const []).whereType<Map>().map((m) => m.cast<String, dynamic>()).toList();
      _canEdit = v['can_edit'] == true;
      _loaded = true;
      _error = null;
    });
  }

  /// Sends a new list to the PC. Returns a problem to show, or null when saved.
  Future<String?> _save(List<Map<String, dynamic>> rules) async {
    final link = _link;
    if (link == null) return 'Not connected';
    try {
      _apply(await link.save(rules));
      return null;
    } catch (e) {
      return '$e';
    }
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _edit(int? index) async {
    final start = index == null ? null : _rules[index];
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => AutomationEditor(
        pcName: widget.peer.name,
        devices: _devices,
        rule: start,
        onSave: (rule) {
          final list = List<Map<String, dynamic>>.of(_rules);
          if (index == null) {
            list.add(rule);
          } else {
            list[index] = rule;
          }
          return _save(list);
        },
      ),
    ));
  }

  Future<void> _toggle(int i, bool on) async {
    final list = _rules.map((r) => Map<String, dynamic>.of(r)).toList();
    list[i]['enabled'] = on;
    final err = await _save(list);
    if (err != null) _say(err);
  }

  Future<void> _delete(int i) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: box,
        title: const Text('Delete this automation?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB4413A)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final list = List<Map<String, dynamic>>.of(_rules)..removeAt(i);
    final err = await _save(list);
    if (err != null) _say(err);
  }

  Future<void> _run(int i) async {
    final link = _link;
    if (link == null) return;
    try {
      await link.run((_rules[i]['id'] as num?)?.toInt() ?? 0);
      _say('Started — see Activity on the PC for the result');
    } catch (e) {
      _say('$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    if (_error != null) {
      children.add(Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(_error!, style: const TextStyle(color: bad)),
      ));
    } else if (!_loaded) {
      children.add(const Padding(
        padding: EdgeInsets.all(40),
        child: Center(child: CircularProgressIndicator(color: accent)),
      ));
    } else {
      children.add(Text(
        'Rules ${widget.peer.name} runs by itself, as long as Nexus is open on it.',
        style: const TextStyle(color: off),
      ));
      if (!_canEdit) {
        children.add(const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text('To change automations, turn on "Allow remote control" in that PC\'s Settings.',
              style: TextStyle(color: bad, fontSize: 13)),
        ));
      }
      children.add(const SizedBox(height: 12));
      if (_rules.isEmpty) {
        children.add(const _Box(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('No automations yet', style: TextStyle(fontWeight: FontWeight.w700)),
            SizedBox(height: 4),
            Text('For example: every weekday at 23:00, put the PC to sleep.', style: TextStyle(color: off)),
          ]),
        ));
      }
      for (var i = 0; i < _rules.length; i++) {
        final r = _rules[i];
        final when = (r['when'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
        final action = _actionText(r, 'this PC', _devices);
        final name = '${r['name'] ?? ''}'.trim();
        children.add(Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _Box(
            padding: const EdgeInsets.fromLTRB(14, 10, 6, 6),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(name.isEmpty ? action : name, style: const TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text('${_whenText(when)} → $action', style: const TextStyle(color: off, fontSize: 12)),
                  ]),
                ),
                Switch(
                  value: r['enabled'] != false,
                  activeColor: online,
                  onChanged: _canEdit ? (on) => _toggle(i, on) : null,
                ),
              ]),
              if (_canEdit)
                Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  TextButton(onPressed: () => _run(i), child: const Text('Run now', style: TextStyle(color: online))),
                  TextButton(onPressed: () => _edit(i), child: const Text('Edit', style: TextStyle(color: white))),
                  TextButton(onPressed: () => _delete(i), child: const Text('Delete', style: TextStyle(color: bad))),
                ]),
            ]),
          ),
        ));
      }
    }
    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(backgroundColor: bg, foregroundColor: white, title: Text('${widget.peer.name} — automation')),
      floatingActionButton: _loaded && _canEdit
          ? FloatingActionButton.extended(
              backgroundColor: accent,
              foregroundColor: white,
              onPressed: () => _edit(null),
              icon: const Icon(Icons.add),
              label: const Text('New automation'),
            )
          : null,
      body: ListView(padding: const EdgeInsets.fromLTRB(14, 14, 14, 90), children: children),
    );
  }
}

/// Creates or changes one automation. Saving sends the whole list to the PC, which
/// checks it; any problem it reports is shown here so nothing typed is lost.
class AutomationEditor extends StatefulWidget {
  const AutomationEditor({
    super.key,
    required this.pcName,
    required this.devices,
    required this.rule,
    required this.onSave,
  });

  final String pcName;
  final List<Map<String, dynamic>> devices;
  final Map<String, dynamic>? rule;
  final Future<String?> Function(Map<String, dynamic> rule) onSave;

  @override
  State<AutomationEditor> createState() => _AutomationEditorState();
}

class _AutomationEditorState extends State<AutomationEditor> {
  final _name = TextEditingController();
  final _idle = TextEditingController(text: '30');
  final _text = TextEditingController();
  String _trigger = 'time';
  TimeOfDay _time = const TimeOfDay(hour: 23, minute: 0);
  final _days = List<bool>.of([true, true, true, true, true, false, false]);
  String _action = 'sleep';
  String? _target;
  bool _enabled = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final r = widget.rule;
    if (r == null) return;
    _name.text = '${r['name'] ?? ''}';
    _enabled = r['enabled'] != false;
    _target = r['target'] as String?;
    final when = (r['when'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
    _trigger = '${when['type'] ?? 'time'}';
    if (_trigger == 'time') {
      _time = TimeOfDay(hour: (when['hour'] as num?)?.toInt() ?? 23, minute: (when['minute'] as num?)?.toInt() ?? 0);
      final days = (when['days'] as List? ?? const []).whereType<num>().map((e) => e.toInt()).toList();
      for (var i = 0; i < 7; i++) {
        _days[i] = days.isEmpty || days.contains(i);
      }
    } else if (_trigger == 'idle') {
      _idle.text = '${when['minutes'] ?? 30}';
    }
    final action = (r['action'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
    _action = '${action['type'] ?? 'sleep'}';
    if (_action == 'open') _text.text = '${action['what'] ?? ''}';
    if (_action == 'end_app') _text.text = '${action['name'] ?? ''}';
  }

  @override
  void dispose() {
    _name.dispose();
    _idle.dispose();
    _text.dispose();
    super.dispose();
  }

  bool get _targets => const ['lock', 'sleep', 'restart', 'shutdown', 'wake'].contains(_action);

  List<Map<String, dynamic>> get _computers =>
      widget.devices.where((d) => d['os'] != 'Android' && d['os'] != 'iOS').toList();

  Future<void> _pickTime() async {
    final t = await showTimePicker(
      context: context,
      initialTime: _time,
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child ?? const SizedBox(),
      ),
    );
    if (t != null) setState(() => _time = t);
  }

  Future<void> _submit() async {
    Map<String, dynamic> when;
    if (_trigger == 'time') {
      final days = [for (var i = 0; i < 7; i++) if (_days[i]) i];
      if (days.isEmpty) {
        setState(() => _error = 'Pick at least one day');
        return;
      }
      when = {'type': 'time', 'hour': _time.hour, 'minute': _time.minute, 'days': days.length == 7 ? <int>[] : days};
    } else if (_trigger == 'idle') {
      final m = int.tryParse(_idle.text.trim());
      if (m == null || m < 1) {
        setState(() => _error = 'Write how many minutes');
        return;
      }
      when = {'type': 'idle', 'minutes': m};
    } else {
      when = {'type': 'startup'};
    }
    final Map<String, dynamic> action = switch (_action) {
      'open' => {'type': 'open', 'what': _text.text.trim()},
      'end_app' => {'type': 'end_app', 'name': _text.text.trim()},
      _ => {'type': _action},
    };
    final rule = <String, dynamic>{
      'id': (widget.rule?['id'] as num?)?.toInt() ?? 0,
      'name': _name.text.trim(),
      'enabled': _enabled,
      'when': when,
      'action': action,
      'target': _targets ? _target : null,
    };
    setState(() {
      _saving = true;
      _error = null;
    });
    final err = await widget.onSave(rule);
    if (!mounted) return;
    if (err == null) {
      Navigator.pop(context);
    } else {
      setState(() {
        _saving = false;
        _error = err;
      });
    }
  }

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 6),
        child: Text(t,
            style: const TextStyle(color: online, fontSize: 11, letterSpacing: 1.5, fontWeight: FontWeight.w700)),
      );

  InputDecoration _field(String hint) => InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: off),
        filled: true,
        fillColor: box,
        isDense: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
      );

  @override
  Widget build(BuildContext context) {
    final computers = _computers;
    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        foregroundColor: white,
        title: Text(widget.rule == null ? 'New automation' : 'Edit automation'),
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(controller: _name, style: const TextStyle(color: white), decoration: _field('Name (optional)')),
        _label('WHEN'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (k, label) in const [('time', 'At a time'), ('idle', 'When nobody uses the PC'), ('startup', 'When Nexus starts')])
            ChoiceChip(label: Text(label), selected: _trigger == k, onSelected: (_) => setState(() => _trigger = k)),
        ]),
        const SizedBox(height: 10),
        if (_trigger == 'time') ...[
          _SecondaryButton(label: 'Time: ${_two(_time.hour)}:${_two(_time.minute)}', onPressed: _pickTime),
          const SizedBox(height: 10),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (var i = 0; i < 7; i++)
              FilterChip(
                label: Text(_dayNames[i]),
                selected: _days[i],
                onSelected: (on) => setState(() => _days[i] = on),
              ),
          ]),
        ],
        if (_trigger == 'idle')
          Row(children: [
            const Text('After '),
            SizedBox(
              width: 80,
              child: TextField(
                controller: _idle,
                keyboardType: TextInputType.number,
                style: const TextStyle(color: white),
                decoration: _field('30'),
              ),
            ),
            const Expanded(child: Text(' minutes without mouse or keyboard')),
          ]),
        if (_trigger == 'startup')
          const Text('Runs once each time Nexus starts on the PC.', style: TextStyle(color: off)),
        _label('DO THIS'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (var i = 0; i < _actionTypes.length; i++)
            ChoiceChip(
              label: Text(_actionLabels[i]),
              selected: _action == _actionTypes[i],
              onSelected: (_) => setState(() {
                _action = _actionTypes[i];
                if (_action == 'wake' && _target == null && computers.isNotEmpty) _target = '${computers.first['id']}';
              }),
            ),
        ]),
        if (_targets) ...[
          _label('ON'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (_action != 'wake')
              ChoiceChip(
                label: Text('${widget.pcName} (this PC)'),
                selected: _target == null,
                onSelected: (_) => setState(() => _target = null),
              ),
            for (final d in computers)
              ChoiceChip(
                label: Text('${d['name']}'),
                selected: _target == d['id'],
                onSelected: (_) => setState(() => _target = '${d['id']}'),
              ),
          ]),
          if (_action == 'wake' && computers.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text('Wake is for other computers paired with this PC.', style: TextStyle(color: off)),
            ),
        ],
        if (_action == 'open' || _action == 'end_app') ...[
          const SizedBox(height: 10),
          TextField(
            controller: _text,
            style: const TextStyle(color: white),
            decoration: _field(_action == 'open'
                ? 'A program, file, folder or web address, e.g. notepad or https://…'
                : 'App name as in Apps and monitoring, e.g. chrome.exe'),
          ),
        ],
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Text(_error!, style: const TextStyle(color: bad)),
          ),
        const SizedBox(height: 20),
        SizedBox(
          height: 48,
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: accent, foregroundColor: white),
            onPressed: _saving ? null : _submit,
            child: Text(_saving ? 'Saving…' : 'Save'),
          ),
        ),
      ]),
    );
  }
}

/* ------------------------------------------------------------ update center */

/// Update center: the Nexus build on every device (update them from here), and
/// Windows Update on every PC that is online.
class UpdateCenterPage extends StatefulWidget {
  const UpdateCenterPage({super.key, required this.node, required this.updater});
  final NexusNode node;
  final Updater updater;

  @override
  State<UpdateCenterPage> createState() => _UpdateCenterPageState();
}

class _UpdateCenterPageState extends State<UpdateCenterPage> {
  NexusNode get node => widget.node;
  final _wu = <String, Map<String, dynamic>>{};
  final _wuError = <String, String>{};
  final _note = <String, String>{};
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    widget.updater.check();
    _refresh();
    _poll = Timer.periodic(const Duration(seconds: 6), (_) => _refresh());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  bool _online(PairedPeer p) {
    final k = node.statusOf(p).kind;
    return k == StatusKind.verified || k == StatusKind.checking;
  }

  List<PairedPeer> get _pcs => node.paired.where((p) => p.controllable && _online(p)).toList();

  Future<void> _refresh() async {
    for (final p in _pcs) {
      try {
        final st = await node.windowsUpdate(p, 'status');
        _wu[p.id] = st;
        _wuError.remove(p.id);
      } catch (e) {
        _wuError[p.id] = '$e';
      }
      if (mounted) setState(() {});
    }
  }

  Future<void> _wuDo(PairedPeer p, String action) async {
    try {
      final st = await node.windowsUpdate(p, action);
      _wu[p.id] = st;
      _wuError.remove(p.id);
    } catch (e) {
      _wuError[p.id] = '$e';
    }
    if (mounted) setState(() {});
  }

  Future<void> _update(List<PairedPeer> list) async {
    for (final p in list) {
      setState(() => _note[p.id] = 'Asking…');
      final msg = await node.updateDevice(p);
      if (mounted) setState(() => _note[p.id] = msg);
    }
  }

  int? get _newest => switch (widget.updater.phase) {
        UpdatePhase.available || UpdatePhase.downloading || UpdatePhase.installing => widget.updater.newBuild,
        UpdatePhase.upToDate => appBuild,
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(backgroundColor: bg, foregroundColor: white, title: const Text('Update center')),
      body: ListenableBuilder(
        listenable: Listenable.merge([node, widget.updater]),
        builder: (context, _) {
          final newest = _newest;
          bool outdated(int? b) => newest != null && (b == null || b < newest);
          final pcs = node.paired.where((p) => _online(p) && p.controllable).toList();
          final oldPcs = pcs.where((p) => outdated(node.statusOf(p).stats?.build)).toList();
          return ListView(padding: const EdgeInsets.all(16), children: [
            const Text('NEXUS ON YOUR DEVICES', style: TextStyle(color: online, fontSize: 12, letterSpacing: 1.4)),
            const SizedBox(height: 4),
            Text(newest == null ? 'Checking which Nexus is the newest…' : 'The newest Nexus is build $newest.'),
            const SizedBox(height: 10),
            _Box(
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${node.myLabel} (this phone)', style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(outdated(appBuild) ? 'build $appBuild · update available' : 'build $appBuild · up to date',
                        style: TextStyle(color: outdated(appBuild) ? ring : online)),
                  ]),
                ),
                if (outdated(appBuild))
                  _SecondaryButton(label: 'Update', onPressed: widget.updater.install),
              ]),
            ),
            if (widget.updater.message != null) ...[
              const SizedBox(height: 4),
              Text(widget.updater.message!, style: const TextStyle(fontSize: 12)),
            ],
            for (final p in node.paired) ...[
              const SizedBox(height: 8),
              _Box(
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                      Builder(builder: (_) {
                        if (!_online(p)) return const Text('offline', style: TextStyle(color: off));
                        final b = node.statusOf(p).stats?.build;
                        final old = outdated(b);
                        return Text(
                          b == null
                              ? 'an older build · update available'
                              : old
                                  ? 'build $b · update available'
                                  : 'build $b · up to date',
                          style: TextStyle(color: old ? ring : online),
                        );
                      }),
                      if (_note[p.id] != null) Text(_note[p.id]!, style: const TextStyle(fontSize: 12)),
                    ]),
                  ),
                  if (_online(p) && p.controllable && outdated(node.statusOf(p).stats?.build))
                    _SecondaryButton(label: 'Update', onPressed: () => _update([p])),
                ]),
              ),
            ],
            if (oldPcs.isNotEmpty) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: accent, minimumSize: const Size(0, 48)),
                  onPressed: () => _update(oldPcs),
                  child: Text('Update all PCs (${oldPcs.length})'),
                ),
              ),
            ],
            const SizedBox(height: 22),
            const Text('WINDOWS UPDATE', style: TextStyle(color: online, fontSize: 12, letterSpacing: 1.4)),
            const SizedBox(height: 6),
            if (pcs.isEmpty) const Text('No PC is online right now.'),
            for (final p in pcs) ...[
              _Box(
                child: Builder(builder: (_) {
                  final st = _wu[p.id];
                  final err = _wuError[p.id];
                  final busy = st != null && '${st['busy'] ?? ''}' != '' && st['busy'] != 'idle';
                  final waiting = (st?['waiting'] as num?)?.toInt();
                  final titles = (st?['titles'] as List?)?.map((e) => '$e').toList() ?? const <String>[];
                  final line = st == null
                      ? (err ?? 'Asking…')
                      : st['busy'] == 'checking'
                          ? 'Checking for updates… (can take a few minutes)'
                          : st['busy'] == 'installing'
                              ? 'Installing updates…'
                              : waiting == null
                                  ? 'Not checked yet — tap Check'
                                  : waiting == 0
                                      ? 'Up to date'
                                      : '$waiting update${waiting == 1 ? '' : 's'} waiting';
                  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(line, style: TextStyle(color: err != null && st == null ? bad : white)),
                    for (final t in titles.take(5)) Text('• $t', style: const TextStyle(fontSize: 12)),
                    if (st?['restart'] == true)
                      const Text('Restart needed to finish installing', style: TextStyle(color: ring)),
                    if ('${st?['note'] ?? ''}'.isNotEmpty) Text('${st!['note']}', style: const TextStyle(fontSize: 12)),
                    if (st != null)
                      Text(
                        st['no_surprise'] == true
                            ? 'No surprise restarts: on — Windows waits until you sign out'
                            : 'No surprise restarts: off',
                        style: const TextStyle(fontSize: 12),
                      ),
                    if (st != null && st['ready'] != true)
                      const Text('To install from here, press Set up in the Update center on that PC once.',
                          style: TextStyle(fontSize: 12)),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(
                        child: _SecondaryButton(label: 'Check', onPressed: busy ? null : () => _wuDo(p, 'check')),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _SecondaryButton(
                          label: 'Install',
                          onPressed: busy || (waiting ?? 0) == 0 ? null : () => _wuDo(p, 'install'),
                        ),
                      ),
                    ]),
                  ]);
                }),
              ),
              const SizedBox(height: 8),
            ],
          ]);
        },
      ),
    );
  }
}

/* ------------------------------------------------------------ find a file */

/// One search over this phone and every online device.
class FindPage extends StatefulWidget {
  const FindPage({super.key, required this.node});
  final NexusNode node;

  @override
  State<FindPage> createState() => _FindPageState();
}

class _FindResult {
  _FindResult(this.device, this.found, this.partial, this.error);
  final PairedPeer? device; // null = this phone
  final List<Map<String, dynamic>> found;
  final bool partial;
  final String? error;
}

class _FindPageState extends State<FindPage> {
  final _q = TextEditingController();
  final _results = <_FindResult>[];
  int _asked = 0;
  String _searched = '';
  int _run = 0;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final q = _q.text.trim();
    if (q.isEmpty) return;
    FocusScope.of(context).unfocus();
    final run = ++_run;
    setState(() {
      _results.clear();
      _searched = q;
      _asked = -1;
    });
    final asked = await widget.node.findEverywhere(q, (d, found, partial, err) {
      if (!mounted || run != _run) return;
      setState(() => _results.add(_FindResult(d, found, partial, err)));
    });
    if (mounted && run == _run) setState(() => _asked = asked);
  }

  static String _size(int b) {
    if (b >= 1 << 30) return '${(b / (1 << 30)).toStringAsFixed(1)} GB';
    if (b >= 1 << 20) return '${(b / (1 << 20)).toStringAsFixed(1)} MB';
    if (b >= 1 << 10) return '${(b / (1 << 10)).toStringAsFixed(0)} KB';
    return '$b B';
  }

  @override
  Widget build(BuildContext context) {
    final done = _asked >= 0 && _results.length >= _asked;
    final total = _results.fold<int>(0, (n, r) => n + r.found.length);
    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(backgroundColor: bg, foregroundColor: white, title: const Text('Find a file')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Row(children: [
          Expanded(
            child: TextField(
              controller: _q,
              autofocus: true,
              style: const TextStyle(color: white),
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _search(),
              decoration: InputDecoration(
                hintText: 'Part of the name, like holiday or .pdf',
                filled: true,
                fillColor: box,
                isDense: true,
                enabledBorder:
                    OutlineInputBorder(borderSide: const BorderSide(color: line), borderRadius: BorderRadius.circular(10)),
                focusedBorder:
                    OutlineInputBorder(borderSide: const BorderSide(color: accent), borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ),
          const SizedBox(width: 8),
          _SecondaryButton(label: 'Search', onPressed: _search),
        ]),
        const SizedBox(height: 6),
        const Text('Searches your PCs and, if allowed, this phone.', style: TextStyle(fontSize: 12)),
        if (_searched.isNotEmpty && !done) ...[
          const SizedBox(height: 12),
          Row(children: [
            const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: accent)),
            const SizedBox(width: 10),
            Text(_asked < 0 ? 'Searching…' : 'Searching… ${_results.length} of $_asked devices answered'),
          ]),
        ],
        if (done && total == 0) ...[
          const SizedBox(height: 12),
          Text(_asked == 0 ? 'No device is online to search.' : 'No file called “$_searched” on your devices.'),
        ],
        for (final r in _results) ...[
          const SizedBox(height: 14),
          Text(r.device?.name ?? '${widget.node.myLabel} (this phone)',
              style: const TextStyle(color: online, fontWeight: FontWeight.w800, fontSize: 15)),
          if (r.error != null) Text(r.error!, style: const TextStyle(color: bad)),
          if (r.error == null && r.found.isEmpty) const Text('Nothing found'),
          for (final h in r.found.take(100))
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: Icon(h['dir'] == true ? Icons.folder : Icons.insert_drive_file, color: white),
              title: Text('${h['name']}', style: const TextStyle(color: white, fontWeight: FontWeight.w600)),
              subtitle: Text(
                h['dir'] == true ? '${h['path']}' : '${h['path']} · ${_size((h['size'] as num?)?.toInt() ?? 0)}',
                style: const TextStyle(color: white, fontSize: 12),
              ),
              trailing: r.device == null ? null : const Icon(Icons.chevron_right, color: white),
              onTap: r.device == null
                  ? null
                  : () {
                      final parts = '${h['path']}'.split('/');
                      if (h['dir'] != true) parts.removeLast();
                      Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => FileBrowserPage(node: widget.node, peer: r.device!, initialPath: parts),
                      ));
                    },
            ),
          if (r.partial || r.found.length > 100)
            const Text('More may exist — type more of the name to narrow it down.', style: TextStyle(fontSize: 12)),
        ],
      ]),
    );
  }
}

/* ------------------------------------------------------------ download on a PC */

/// Paste a link, pick a PC, and that PC downloads it into its Downloads folder.
class DownloadPage extends StatefulWidget {
  const DownloadPage({super.key, required this.node});
  final NexusNode node;

  @override
  State<DownloadPage> createState() => _DownloadPageState();
}

class _DownloadPageState extends State<DownloadPage> {
  NexusNode get node => widget.node;
  final _url = TextEditingController();
  String? _target;
  String? _note;
  final _jobs = <String, List<Map<String, dynamic>>>{};
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _pasteIfLink();
    _refresh();
    _poll = Timer.periodic(const Duration(seconds: 2), (_) => _refresh());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _url.dispose();
    super.dispose();
  }

  List<PairedPeer> get _pcs => node.mainFirst(node.paired.where((p) {
        final k = node.statusOf(p).kind;
        return p.controllable && (k == StatusKind.verified || k == StatusKind.checking);
      }));

  /// A link already on the clipboard is filled in.
  Future<void> _pasteIfLink() async {
    try {
      final t = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim() ?? '';
      if (t.startsWith('http') && !t.contains(' ') && mounted) setState(() => _url.text = t);
    } catch (_) {}
  }

  Future<void> _refresh() async {
    for (final p in _pcs) {
      try {
        final r = await node.ask(p, {'op': 'downloads'});
        _jobs[p.id] = ((r['jobs'] as List?) ?? const []).whereType<Map>().map((m) => m.cast<String, dynamic>()).toList();
      } catch (_) {}
    }
    if (mounted) setState(() {});
  }

  Future<void> _start() async {
    final url = _url.text.trim();
    final pcs = _pcs;
    final pc = pcs.where((p) => p.id == _target).toList();
    if (pc.isEmpty || !url.startsWith('http')) {
      setState(() => _note = pc.isEmpty ? 'Pick a PC first' : 'Paste a link that starts with http');
      return;
    }
    final target = pc.first;
    FocusScope.of(context).unfocus();
    setState(() => _note = 'Asking ${target.name}…');
    try {
      final r = await node.ask(target, {'op': 'download', 'url': url});
      final name = (r['job'] is Map) ? '${(r['job'] as Map)['name']}' : 'the file';
      setState(() {
        _note = '${target.name} is downloading $name';
        _url.clear();
      });
    } catch (e) {
      setState(() => _note = 'Could not start: ${e is NexusError ? e.message : e}');
    }
    _refresh();
  }

  static String _size(num b) {
    if (b >= 1 << 30) return '${(b / (1 << 30)).toStringAsFixed(1)} GB';
    if (b >= 1 << 20) return '${(b / (1 << 20)).toStringAsFixed(1)} MB';
    if (b >= 1 << 10) return '${(b / (1 << 10)).toStringAsFixed(0)} KB';
    return '$b B';
  }

  @override
  Widget build(BuildContext context) {
    final pcs = _pcs;
    if (_target != null && !pcs.any((p) => p.id == _target)) _target = null;
    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(backgroundColor: bg, foregroundColor: white, title: const Text('Download on a PC')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text("Paste a download link, pick the PC, and it downloads into that PC's Downloads folder."),
        const SizedBox(height: 10),
        TextField(
          controller: _url,
          style: const TextStyle(color: white),
          keyboardType: TextInputType.url,
          decoration: InputDecoration(
            hintText: 'https://…',
            filled: true,
            fillColor: box,
            isDense: true,
            suffixIcon: IconButton(
              icon: const Icon(Icons.content_paste, color: white),
              onPressed: () async {
                final t = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim() ?? '';
                if (mounted) setState(() => _url.text = t);
              },
            ),
            enabledBorder:
                OutlineInputBorder(borderSide: const BorderSide(color: line), borderRadius: BorderRadius.circular(10)),
            focusedBorder:
                OutlineInputBorder(borderSide: const BorderSide(color: accent), borderRadius: BorderRadius.circular(10)),
          ),
        ),
        const SizedBox(height: 10),
        if (pcs.isEmpty) const Text('No PC is online right now.', style: TextStyle(color: off)),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final p in pcs)
            ChoiceChip(
              label: Text(node.isMain(p) ? '★ ${p.name}' : p.name),
              selected: _target == p.id,
              selectedColor: accent,
              onSelected: (_) => setState(() => _target = p.id),
            ),
        ]),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: accent, minimumSize: const Size(0, 48)),
            onPressed: pcs.isEmpty ? null : _start,
            child: const Text('Download'),
          ),
        ),
        if (_note != null) ...[const SizedBox(height: 8), Text(_note!, style: const TextStyle(fontSize: 13))],
        const SizedBox(height: 18),
        for (final p in pcs)
          if ((_jobs[p.id] ?? const []).isNotEmpty) ...[
            Text(p.name, style: const TextStyle(color: online, fontWeight: FontWeight.w800, fontSize: 15)),
            const SizedBox(height: 6),
            for (final j in _jobs[p.id]!)
              _Box(
                child: Builder(builder: (_) {
                  final done = (j['done'] as num?) ?? 0, total = (j['total'] as num?) ?? 0;
                  final state = '${j['state']}';
                  final info = switch (state) {
                    'downloading' when total > 0 => '${_size(done)} of ${_size(total)} · ${(done * 100 / total).floor()}%',
                    'downloading' => '${_size(done)} so far',
                    'done' => 'Done · ${_size(done)} · in Downloads',
                    'cancelled' => 'Cancelled',
                    _ => 'Failed: ${j['error'] ?? ''}',
                  };
                  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text('${j['name']}', style: const TextStyle(fontWeight: FontWeight.w700))),
                      if (state == 'downloading')
                        _SecondaryButton(
                          label: 'Stop',
                          onPressed: () async {
                            try {
                              await node.ask(p, {'op': 'dlcancel', 'id': j['id']});
                            } catch (_) {}
                            _refresh();
                          },
                        ),
                    ]),
                    Text(info, style: const TextStyle(fontSize: 12.5)),
                    if (state == 'downloading' && total > 0) ...[
                      const SizedBox(height: 6),
                      LinearProgressIndicator(value: (done / total).toDouble(), color: accent, backgroundColor: line),
                    ],
                  ]);
                }),
              ),
            const SizedBox(height: 12),
          ],
      ]),
    );
  }
}

/* ------------------------------------------------------------ why won't it sleep */

/// What keeps each online PC awake.
class SleepPage extends StatefulWidget {
  const SleepPage({super.key, required this.node});
  final NexusNode node;

  @override
  State<SleepPage> createState() => _SleepPageState();
}

class _SleepPageState extends State<SleepPage> {
  NexusNode get node => widget.node;

  /// Device id → null while checking, a report, or an error text.
  final _results = <String, Object?>{};

  List<PairedPeer> get _pcs => node.mainFirst(node.paired.where((p) {
        final k = node.statusOf(p).kind;
        return p.controllable && (k == StatusKind.verified || k == StatusKind.checking);
      }));

  @override
  void initState() {
    super.initState();
    for (final p in _pcs) {
      _check(p);
    }
  }

  Future<void> _check(PairedPeer p) async {
    setState(() => _results[p.id] = null);
    Object? r;
    try {
      final v = await node.ask(p, {'op': 'sleepwhy'});
      r = v['report'] is Map ? (v['report'] as Map).cast<String, dynamic>() : 'That PC needs Nexus build 50 or newer';
    } catch (e) {
      r = e is NexusError ? e.message : '$e';
    }
    if (mounted) setState(() => _results[p.id] = r);
  }

  /// Tells Windows on that PC to ignore (or stop ignoring) one thing.
  Future<void> _ignore(PairedPeer p, Map x, bool on) async {
    setState(() => _results[p.id] = null);
    Object? r;
    try {
      final v = await node.ask(p, {'op': 'sleepignore', 'kind': x['kind'], 'who': x['who'], 'on': on});
      r = v['report'] is Map ? (v['report'] as Map).cast<String, dynamic>() : 'That PC needs Nexus build 52 or newer';
    } catch (e) {
      r = e is NexusError ? e.message : '$e';
    }
    if (mounted) setState(() => _results[p.id] = r);
  }

  static String _secs(num s) {
    if (s < 90) return '${s.round()} s';
    if (s < 5400) return '${(s / 60).round()} min';
    return '${(s / 3600).toStringAsFixed(1)} h';
  }

  static String _after(Object? a) => a == null ? 'unknown' : (a == 0 ? 'never' : 'after ${_secs(a as num)}');

  @override
  Widget build(BuildContext context) {
    final pcs = _pcs;
    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(backgroundColor: bg, foregroundColor: white, title: const Text("Why won't it sleep?")),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (pcs.isEmpty) const Text('No PC is online right now.', style: TextStyle(color: off)),
        for (final p in pcs)
          _Box(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Text(node.isMain(p) ? '★ ${p.name}' : p.name,
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                ),
                _SecondaryButton(label: 'Check again', onPressed: () => _check(p)),
              ]),
              const SizedBox(height: 6),
              ...switch (_results[p.id]) {
                null => [const Text('Checking…')],
                String e => [Text(e, style: const TextStyle(color: bad))],
                Map<String, dynamic> r => [
                    Text('${r['summary'] ?? ''}',
                        style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: (r['after_ac'] == 0 ||
                                    ((r['reasons'] as List?) ?? const []).any((x) => x is Map && x['keeps'] == 'pc'))
                                ? bad
                                : online)),
                    const SizedBox(height: 4),
                    Text(
                        'Windows sleep: ${_after(r['after_ac'])} plugged in, ${_after(r['after_dc'])} on battery · '
                        'last used ${_secs((r['idle'] as num?) ?? 0)} ago',
                        style: const TextStyle(fontSize: 12.5)),
                    for (final x in ((r['reasons'] as List?) ?? const []).whereType<Map>())
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Row(children: [
                          Expanded(
                            child: Text(
                                '⚠ ${x['who']}${'${x['why'] ?? ''}'.isEmpty ? '' : ' — ${x['why']}'} '
                                '(${x['keeps'] == 'pc' ? 'stops sleep' : 'keeps the screen on'})',
                                style: TextStyle(fontSize: 13, color: x['keeps'] == 'pc' ? bad : white)),
                          ),
                          if (r['can_ignore'] == true && '${x['kind'] ?? ''}'.isNotEmpty)
                            _SecondaryButton(label: 'Ignore', onPressed: () => _ignore(p, x, true)),
                        ]),
                      ),
                    for (final x in ((r['ignored'] as List?) ?? const []).whereType<Map>())
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Row(children: [
                          Expanded(child: Text('Ignored: ${x['who']}', style: const TextStyle(fontSize: 12.5))),
                          _SecondaryButton(label: 'Stop ignoring', onPressed: () => _ignore(p, x, false)),
                        ]),
                      ),
                    if (r['full'] == true && r['can_ignore'] != true)
                      const Text(
                          "To use Ignore, press Set up in \"Why won't it sleep?\" on that PC once more.",
                          style: TextStyle(fontSize: 12, color: off)),
                    if (r['full'] != true)
                      const Text(
                          "To see which programs keep it awake, open Nexus on that PC and press Set up in \"Why won't it sleep?\" once.",
                          style: TextStyle(fontSize: 12, color: off)),
                  ],
                _ => [const Text('?')],
              },
            ]),
          ),
      ]),
    );
  }
}

/* ------------------------------------------------------------------ photos */

/// This phone's photos as a grid: tick some (or "today") and send them to a PC,
/// where they land in Pictures\Nexus\<this phone>.
class PhotosPage extends StatefulWidget {
  const PhotosPage({super.key, required this.node});
  final NexusNode node;

  @override
  State<PhotosPage> createState() => _PhotosPageState();
}

class _PhotosPageState extends State<PhotosPage> {
  NexusNode get node => widget.node;
  List<PhotoItem>? _items;
  String? _error;
  final _picked = <String>{};
  String? _target;
  String? _note;
  bool _sending = false;

  List<PairedPeer> get _pcs => node.mainFirst(node.paired.where((p) {
        final k = node.statusOf(p).kind;
        return p.controllable && (k == StatusKind.verified || k == StatusKind.checking);
      }));

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final items = await node.photos(fresh: true);
      if (mounted) setState(() => _items = items);
    } catch (e) {
      if (mounted) setState(() => _error = e is NexusError ? e.message : '$e');
    }
  }

  void _tickSince(Duration d) {
    final from = DateTime.now().subtract(d).millisecondsSinceEpoch ~/ 1000;
    setState(() {
      for (final p in _items ?? const <PhotoItem>[]) {
        if (p.t >= from) _picked.add(p.path);
      }
    });
  }

  Future<void> _send() async {
    final pc = _pcs.where((p) => p.id == _target).toList();
    if (pc.isEmpty) {
      setState(() => _note = 'Pick a PC first');
      return;
    }
    final target = pc.first;
    final paths = (_items ?? const <PhotoItem>[]).where((p) => _picked.contains(p.path)).map((p) => p.path).toList();
    setState(() => _sending = true);
    var ok = 0, failed = 0;
    for (var i = 0; i < paths.length; i++) {
      if (!mounted) return;
      setState(() => _note = 'Sending ${i + 1} of ${paths.length} to ${target.name}…');
      try {
        await node.fsPut(target, paths[i], photo: true);
        ok++;
      } catch (_) {
        failed++;
      }
    }
    if (!mounted) return;
    setState(() {
      _sending = false;
      _note = 'Sent $ok photo${ok == 1 ? '' : 's'} to ${target.name} (Pictures\\Nexus)${failed > 0 ? ' · $failed failed' : ''}';
      if (failed == 0) _picked.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final pcs = _pcs;
    if (_target != null && !pcs.any((p) => p.id == _target)) _target = null;
    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        foregroundColor: white,
        title: Text(_picked.isEmpty ? 'Photos' : '${_picked.length} ticked'),
        actions: [
          if (_picked.isNotEmpty)
            IconButton(tooltip: 'Clear', icon: const Icon(Icons.close), onPressed: () => setState(_picked.clear)),
        ],
      ),
      body: Column(children: [
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_error!, style: const TextStyle(color: bad)),
              const SizedBox(height: 8),
              Row(children: [
                _SecondaryButton(label: 'Turn on', onPressed: () => node.askAllFiles()),
                const SizedBox(width: 8),
                _SecondaryButton(label: 'Try again', onPressed: _load),
              ]),
            ]),
          ),
        if (items == null && _error == null) const Padding(padding: EdgeInsets.all(24), child: Text('Finding photos…')),
        if (items != null) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: Wrap(spacing: 8, runSpacing: 6, children: [
              _SecondaryButton(label: 'Tick today', onPressed: () => _tickSince(const Duration(days: 1))),
              _SecondaryButton(label: 'Last 7 days', onPressed: () => _tickSince(const Duration(days: 7))),
            ]),
          ),
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4, mainAxisSpacing: 3, crossAxisSpacing: 3),
              itemCount: items.length,
              itemBuilder: (_, i) {
                final p = items[i];
                final on = _picked.contains(p.path);
                return GestureDetector(
                  onTap: () => setState(() => on ? _picked.remove(p.path) : _picked.add(p.path)),
                  child: Stack(fit: StackFit.expand, children: [
                    Image.file(File(p.path), fit: BoxFit.cover, cacheWidth: 256, gaplessPlayback: true,
                        errorBuilder: (_, __, ___) => Container(color: box, child: const Icon(Icons.image, color: off))),
                    if (on) Container(decoration: BoxDecoration(border: Border.all(color: accent, width: 4))),
                    if (on)
                      const Positioned(
                        right: 4,
                        top: 4,
                        child: CircleAvatar(radius: 11, backgroundColor: accent, child: Icon(Icons.check, size: 15, color: white)),
                      ),
                  ]),
                );
              },
            ),
          ),
          if (_picked.isNotEmpty)
            Container(
              color: box,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (pcs.isEmpty) const Text('No PC is online right now.', style: TextStyle(color: off)),
                Wrap(spacing: 8, runSpacing: 6, children: [
                  for (final p in pcs)
                    ChoiceChip(
                      label: Text(node.isMain(p) ? '★ ${p.name}' : p.name),
                      selected: _target == p.id,
                      selectedColor: accent,
                      onSelected: (_) => setState(() => _target = p.id),
                    ),
                ]),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: accent, minimumSize: const Size(0, 48)),
                    onPressed: _sending || pcs.isEmpty ? null : _send,
                    child: Text('Send ${_picked.length} to PC'),
                  ),
                ),
              ]),
            ),
          if (_note != null) Padding(padding: const EdgeInsets.all(8), child: Text(_note!, style: const TextStyle(fontSize: 13))),
        ],
      ]),
    );
  }
}
