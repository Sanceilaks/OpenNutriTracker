import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/lan_sync/domain/lan_sync_const.dart';
import 'package:opennutritracker/features/lan_sync/domain/lan_sync_coordinator.dart';
import 'package:opennutritracker/features/lan_sync/domain/usecase/push_lan_sync_usecase.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Settings → LAN sync: opt into pushing diary snapshots to a user-run
/// HTTP sink on the local network (homelab / Grafana).
///
/// Nothing leaves the device until the switch is on. Discovery only runs
/// while enabled, and only against the phone's private IPv4 subnet (or a
/// host the user typed).
class LanSyncScreen extends StatefulWidget {
  const LanSyncScreen({super.key});

  @override
  State<LanSyncScreen> createState() => _LanSyncScreenState();
}

class _LanSyncScreenState extends State<LanSyncScreen> {
  final _log = Logger('LanSyncScreen');
  final _hostController = TextEditingController();
  final _portController = TextEditingController();
  final _lookbackController = TextEditingController();

  bool _loading = true;
  bool _busy = false;
  bool _enabled = false;
  String? _lastHost;
  DateTime? _lastSuccessAt;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _hostController.dispose();
    _portController.dispose();
    _lookbackController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final config = await locator<GetConfigUsecase>().getConfig();
    if (!mounted) return;
    setState(() {
      _enabled = config.lanSyncEnabled;
      _hostController.text = config.lanSyncHost ?? '';
      _portController.text = '${config.effectiveLanSyncPort}';
      _lookbackController.text = '${config.effectiveLanSyncLookbackDays}';
      _lastHost = config.lanSyncLastHost;
      _lastSuccessAt = config.lanSyncLastSuccessAt;
      _loading = false;
    });
  }

  Future<void> _onEnabledChanged(bool enabled) async {
    setState(() => _enabled = enabled);
    await locator<SettingsBloc>().setLanSyncEnabled(enabled);
    if (enabled) {
      locator<LanSyncCoordinator>().startPeriodic();
      await _persistFields();
      await _syncNow();
    } else {
      locator<LanSyncCoordinator>().stop();
    }
  }

  Future<void> _persistFields() async {
    final port = int.tryParse(_portController.text.trim());
    final lookback = int.tryParse(_lookbackController.text.trim());
    final host = _hostController.text.trim();
    final bloc = locator<SettingsBloc>();
    await bloc.setLanSyncPort(
      (port == null || port < 1 || port > 65535)
          ? null
          : port == LanSyncConst.defaultPort
          ? null
          : port,
    );
    await bloc.setLanSyncHost(host.isEmpty ? null : host);
    await bloc.setLanSyncLookbackDays(
      (lookback == null || lookback < 1 || lookback > 3650)
          ? null
          : lookback == LanSyncConst.defaultLookbackDays
          ? null
          : lookback,
    );
  }

  Future<void> _syncNow() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _persistFields();
      final result = await locator<PushLanSyncUsecase>().push(force: true);
      if (!mounted) return;
      await _load();
      _showMessage(_messageFor(result));
    } catch (error, stackTrace) {
      _log.warning('Manual LAN sync failed', error, stackTrace);
      if (mounted) {
        _showMessage(S.of(context).lanSyncPushFailedLabel);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _messageFor(LanSyncPushResult result) {
    final s = S.of(context);
    return switch (result) {
      LanSyncPushResult.disabled => s.lanSyncDisabledLabel,
      LanSyncPushResult.noSinkFound => s.lanSyncNoSinkLabel,
      LanSyncPushResult.pushFailed => s.lanSyncPushFailedLabel,
      LanSyncPushResult.success => s.lanSyncSuccessLabel,
    };
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  String _formatLastSync(BuildContext context, DateTime at) {
    final localeTag = Localizations.localeOf(context).toLanguageTag();
    return DateFormat.yMMMd(localeTag).add_Hm().format(at);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final textTheme = Theme.of(context).textTheme;
    final canEdit = _enabled && !_busy;

    return Scaffold(
      appBar: AppBar(title: Text(s.lanSyncTitle)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Dimens.spacing16,
                    Dimens.spacing12,
                    Dimens.spacing16,
                    Dimens.spacing8,
                  ),
                  child: Text(s.lanSyncIntroLabel, style: textTheme.bodyMedium),
                ),
                Semantics(
                  identifier: 'lan-sync-enabled',
                  child: SwitchListTile(
                    secondary: const Icon(Icons.wifi_tethering_rounded),
                    title: Text(s.lanSyncEnableLabel),
                    subtitle: Text(s.lanSyncEnableSubtitle),
                    value: _enabled,
                    onChanged: _busy ? null : _onEnabledChanged,
                  ),
                ),
                // Helper copy sits under each field as plain body text, not
                // InputDecoration.helperText — long helpers collide with the
                // next field's floating label in a tight ListView.
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Dimens.spacing16,
                    Dimens.spacing8,
                    Dimens.spacing16,
                    0,
                  ),
                  child: Semantics(
                    identifier: 'lan-sync-host',
                    child: TextField(
                      controller: _hostController,
                      enabled: canEdit,
                      decoration: InputDecoration(
                        labelText: s.lanSyncHostLabel,
                        hintText: s.lanSyncHostHint,
                      ),
                      keyboardType: TextInputType.url,
                      textInputAction: TextInputAction.next,
                      onEditingComplete: _persistFields,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Dimens.spacing16,
                    Dimens.spacing4,
                    Dimens.spacing16,
                    Dimens.spacing8,
                  ),
                  child: Text(s.lanSyncHostHelper, style: textTheme.bodySmall),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Dimens.spacing16,
                  ),
                  child: Semantics(
                    identifier: 'lan-sync-port',
                    child: TextField(
                      controller: _portController,
                      enabled: canEdit,
                      decoration: InputDecoration(
                        labelText: s.lanSyncPortLabel,
                        hintText: '${LanSyncConst.defaultPort}',
                      ),
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      textInputAction: TextInputAction.next,
                      onEditingComplete: _persistFields,
                    ),
                  ),
                ),
                const SizedBox(height: Dimens.spacing12),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Dimens.spacing16,
                  ),
                  child: Semantics(
                    identifier: 'lan-sync-lookback',
                    child: TextField(
                      controller: _lookbackController,
                      enabled: canEdit,
                      decoration: InputDecoration(
                        labelText: s.lanSyncLookbackLabel,
                        hintText: '${LanSyncConst.defaultLookbackDays}',
                      ),
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      textInputAction: TextInputAction.done,
                      onEditingComplete: _persistFields,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Dimens.spacing16,
                    Dimens.spacing4,
                    Dimens.spacing16,
                    Dimens.spacing8,
                  ),
                  child: Text(
                    s.lanSyncLookbackHelper,
                    style: textTheme.bodySmall,
                  ),
                ),
                Semantics(
                  identifier: 'lan-sync-now',
                  child: ListTile(
                    leading: _busy
                        ? const SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.cloud_upload_outlined),
                    title: Text(s.lanSyncNowLabel),
                    subtitle: Text(
                      _lastSuccessAt == null
                          ? s.lanSyncNeverSyncedLabel
                          : s.lanSyncLastSyncLabel(
                              _formatLastSync(context, _lastSuccessAt!),
                              _lastHost ?? '—',
                            ),
                    ),
                    enabled: canEdit,
                    onTap: _syncNow,
                  ),
                ),
              ],
            ),
    );
  }
}
