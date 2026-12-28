import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/app_localizations.dart';
import '../design/hicons.dart';
import '../design/tokens.dart';
import '../services/embedded_tunnel_connector.dart';
import '../services/tsnet_auto.dart';
import '../services/tailnet_acl.dart';
import '../services/tsnet_ffi.dart';
import '../theme/app_theme.dart';
import '../widgets/hermes_app_bar.dart';
import '../widgets/hermes_ui.dart';

/// Management surface for the app's embedded node. It does not create a
/// system VPN and does not rewrite saved connections.
class TsnetProbeScreen extends StatefulWidget {
  const TsnetProbeScreen({super.key});

  @override
  State<TsnetProbeScreen> createState() => _TsnetProbeScreenState();
}

class _TsnetProbeScreenState extends State<TsnetProbeScreen> {
  final _authKey = TextEditingController();
  final _controlUrl = TextEditingController();
  final _hostname = TextEditingController(text: 'hermes-app');
  final _targetHost = TextEditingController();
  final _targetPort = TextEditingController(text: '9119');

  TsnetStatus _status = const TsnetStatus();
  String? _message;
  bool _busy = false;
  Timer? _statusTimer;

  TsnetAutoService get _auto => TsnetAutoService.instance;

  @override
  void initState() {
    super.initState();
    _loadSaved();
    _statusTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!mounted) return;
      _refresh();
    });
  }

  @override
  void dispose() {
    _statusTimer?.cancel();
    _authKey.dispose();
    _controlUrl.dispose();
    _hostname.dispose();
    _targetHost.dispose();
    _targetPort.dispose();
    super.dispose();
  }

  Future<void> _loadSaved() async {
    _controlUrl.text = _auto.controlUrl;
    _hostname.text = _auto.hostname;
    _targetHost.text = _auto.targetHost;
    _targetPort.text = '${_auto.targetPort}';
    await _refresh();
    if (!mounted) return;
    final s = Strings.of(context);
    setState(() {
      _message = _auto.enabled
          ? s.tsnAutoOnWithPhase(_phaseLabel(s, _status.phase))
          : s.tsnNotStarted;
    });
  }

  Future<void> _refresh() async {
    await _auto.refresh();
    if (!mounted) return;
    setState(() => _status = _auto.status);
  }

  void _selectPeer(TsnetPeer peer) {
    if (!peer.canConnect) return;
    final s = Strings.of(context);
    setState(() {
      _targetHost.text = peer.ipv4;
      _message = s.tsnSelectedPeer(peer.displayName, peer.ipv4);
    });
  }

  Widget _label(String text) => HermesSectionHeader(text);

  Future<void> _copyAclTemplate() async {
    final s = Strings.of(context);
    await Clipboard.setData(
      ClipboardData(text: tailnetAclTemplate(targetHost: _targetHost.text)),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(s.tsnAclCopied)),
    );
  }

  String _errorSummary(String text) {
    final cut = text.indexOf(' | logs=');
    return cut > 0 ? text.substring(0, cut) : text;
  }

  Future<void> _start() async {
    final s = Strings.of(context);
    final key = _authKey.text.trim().isEmpty
        ? _auto.authKey
        : _authKey.text.trim();
    final port = int.tryParse(_targetPort.text.trim());
    final target = parseEmbeddedTarget(
      _targetHost.text,
      fallbackPort: port ?? 9119,
    );
    if (key.isEmpty || target == null) {
      setState(() => _message = s.tsnNeedFields);
      return;
    }
    setState(() {
      _busy = true;
      _message = s.tsnJoining;
    });
    try {
      await _auto.configure(
        authKey: key,
        controlUrl: _controlUrl.text,
        hostname: _hostname.text,
        targetHost: target.host,
        targetPort: target.port,
        enabled: true,
      );
      await EmbeddedTunnelConnector.current?.updateActiveTarget(target);
      await _refresh();
      if (!mounted) return;
      setState(() {
        _message = _status.isRunning
            ? s.tsnJoinedSignIn
            : s.tsnStartFailed(_errorSummary(_status.lastError));
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _message = s.tsnStartError('$e'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _startNode() async {
    final s = Strings.of(context);
    final key = _authKey.text.trim().isEmpty
        ? _auto.authKey
        : _authKey.text.trim();
    if (key.isEmpty) {
      setState(() => _message = s.tsnEnterKeyFirst);
      return;
    }
    setState(() {
      _busy = true;
      _message = s.tsnJoining;
    });
    try {
      await _auto.configure(
        authKey: key,
        controlUrl: _controlUrl.text,
        hostname: _hostname.text,
        targetHost: '',
        targetPort: 0,
        enabled: true,
      );
      await _refresh();
      if (!mounted) return;
      setState(() {
        _message = _status.nodeReady
            ? s.tsnJoinedPickTarget
            : s.tsnStartFailed(_errorSummary(_status.lastError));
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _message = s.tsnStartError('$e'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stop() async {
    final s = Strings.of(context);
    setState(() {
      _busy = true;
      _message = s.tsnStopping;
    });
    try {
      await _auto.stop(disableAuto: true);
      await _refresh();
      if (!mounted) return;
      setState(() => _message = s.tsnStopped);
    } catch (e) {
      if (!mounted) return;
      setState(() => _message = s.tsnStopError('$e'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setAuto(bool value) async {
    final s = Strings.of(context);
    if (!value) {
      await _stop();
      return;
    }
    final key = _authKey.text.trim().isEmpty
        ? _auto.authKey
        : _authKey.text.trim();
    if (key.isEmpty) {
      setState(() => _message = s.tsnKeyBeforeAuto);
      return;
    }
    await _start();
  }

  Future<void> _testHttp() async {
    final s = Strings.of(context);
    if (_status.localPort <= 0) {
      setState(() => _message = s.tsnNodeNotStarted);
      return;
    }
    final client = HttpClient();
    try {
      final req = await client
          .getUrl(Uri.parse('http://127.0.0.1:${_status.localPort}/login'))
          .timeout(const Duration(seconds: 15));
      final res = await req.close().timeout(const Duration(seconds: 15));
      await res.drain<void>();
      if (!mounted) return;
      setState(() => _message = s.tsnTestReturned(res.statusCode));
    } catch (e) {
      if (!mounted) return;
      setState(() => _message = s.tsnTestFailed('$e'));
    } finally {
      client.close(force: true);
    }
  }

  String _phaseLabel(Strings s, String phase) => switch (phase) {
    'running' => s.tsnPhaseRunning,
    'starting' => s.tsnPhaseStarting,
    'stopped' => s.tsnPhaseStopped,
    'error' => s.tsnPhaseError,
    _ => phase.isEmpty ? s.tsnPhaseStopped : phase,
  };

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final theme = Theme.of(context);
    final colors = theme.hermes;
    final peers =
        _status.peers
            .where(
              (peer) => peer.canConnect && peer.online && !peer.isLegacyProbe,
            )
            .toList()
          ..sort((a, b) {
            if (a.online != b.online) return a.online ? -1 : 1;
            return a.displayName.toLowerCase().compareTo(
              b.displayName.toLowerCase(),
            );
          });
    return Scaffold(
      backgroundColor: colors.background,
      appBar: HermesAppBar(title: Text(s.cnxTabEmbedded)),
      body: ListView(
        padding: HermesPaneScale.page,
        children: [
          Text(
            s.cnxEmbeddedBody,
            style: HermesType.support.copyWith(color: colors.textSecondary),
          ),
          _label(s.tsnSectionNetworkService),
          _field(_controlUrl, s.embControlUrl),
          _field(
            _authKey,
            _auto.hasAuthKey ? s.tsnKeySaved : s.embConnectionKey,
            obscure: true,
          ),
          _field(_hostname, s.embNodeName),
          _label(s.tsnSectionHermesTarget),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _field(_targetHost, s.embHermesAddress)),
              const SizedBox(width: HermesSpace.x2),
              SizedBox(width: 96, child: _field(_targetPort, s.embPort)),
            ],
          ),
          _label(s.tsnSectionTargetsNetwork),
          if (peers.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                HermesSpace.x1,
                0,
                HermesSpace.x1,
                HermesSpace.x2,
              ),
              child: Text(
                _status.isRunning
                    ? s.tsnNoTargetsHint
                    : s.tsnTargetsAfterJoin,
                style: HermesType.support.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            )
          else
            HermesGroup(
              children: [
                for (final peer in peers)
                  HermesNavRow(
                    key: ValueKey('tsnet-peer-${peer.id}'),
                    icon: HIcons.computer_outlined,
                    title: peer.displayName,
                    subtitle: [
                      peer.ipv4,
                      if (peer.os.isNotEmpty) peer.os,
                      peer.online ? s.embOnline : s.embOffline,
                    ].join(' · '),
                    value: _targetHost.text.trim() == peer.ipv4
                        ? s.tsnSelected
                        : null,
                    onTap: () => _selectPeer(peer),
                  ),
              ],
            ),
          _label(s.tsnSectionStatus),
          HermesGroup(
            children: [
              HermesNavRow(
                icon: HIcons.router_outlined,
                title: _status.tailnetName.isEmpty
                    ? s.cnxTabEmbedded
                    : _status.tailnetName,
                subtitle: _status.selfIPs.isEmpty
                    ? s.tsnNotJoinedYet
                    : s.tsnThisDeviceIps(_status.selfIPs.join(', ')),
                value: _phaseLabel(s, _status.phase),
                onTap: _refresh,
              ),
              HermesNavRow(
                icon: HIcons.alt_route,
                title: s.tsnCurrentRoute,
                subtitle: _status.targetHost.isEmpty
                    ? s.tsnNoTargetSet
                    : s.tsnTargetHostPort(_status.targetHost, _status.targetPort),
                value: _status.isRunning && _status.proxyMode == 'tsnet'
                    ? s.tsnAppNode
                    : s.tsnNotConnected,
                onTap: () {},
              ),
              if (_status.localPort > 0)
                HermesNavRow(
                  icon: HIcons.settings_ethernet_rounded,
                  title: s.tsnLocalEntrance,
                  subtitle: s.tsnLocalEntranceSub,
                  value: s.tsnReady,
                  onTap: () {},
                ),
            ],
          ),
          _label(s.tsnSectionAcl),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              HermesSpace.x1,
              0,
              HermesSpace.x1,
              HermesSpace.x2,
            ),
            child: Text(
              s.tsnAclBody,
              style: HermesType.support.copyWith(color: colors.textSecondary),
            ),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(HermesSpace.x3),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(HermesRadius.control),
              border: Border.all(color: colors.divider),
            ),
            child: SelectableText(
              tailnetAclTemplate(targetHost: _targetHost.text),
              style: HermesType.support.copyWith(
                fontFamily: HermesType.monoFamily,
                fontSize: HermesType.sectionSize,
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: _copyAclTemplate,
              child: Text(s.tsnAclCopy),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              HermesSpace.x1,
              HermesSpace.x2,
              HermesSpace.x1,
              0,
            ),
            child: HermesSwitchTile(
              controlKey: const ValueKey('tsnet-probe-autostart'),
              title: s.tsnAutoStartWithApp,
              subtitle: s.tsnAutoStartSub,
              value: _auto.enabled,
              onChanged: _busy ? null : _setAuto,
            ),
          ),
          const SizedBox(height: HermesSpace.x3),
          Wrap(
            spacing: HermesSpace.x2,
            runSpacing: HermesSpace.x2,
            children: [
              FilledButton(
                onPressed: _busy ? null : _start,
                child: Text(s.tsnSaveAndForward),
              ),
              OutlinedButton(
                onPressed: _busy ? null : _startNode,
                child: Text(s.tsnJoinOnly),
              ),
              OutlinedButton(
                onPressed: _busy ? null : _stop,
                child: Text(s.tsnStop),
              ),
              OutlinedButton(
                onPressed: _busy ? null : _refresh,
                child: Text(s.tsnRefreshTargets),
              ),
              OutlinedButton(
                onPressed: _busy ? null : _testHttp,
                child: Text(s.tsnTestConnection),
              ),
            ],
          ),
          const SizedBox(height: HermesSpace.x3),
          Text(_message ?? s.tsnNotStarted, style: HermesType.text),
        ],
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    bool obscure = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: HermesSpace.gap),
      child: HermesField(
        controller: controller,
        label: label,
        obscure: obscure,
        autocorrect: false,
        enableSuggestions: false,
      ),
    );
  }
}
