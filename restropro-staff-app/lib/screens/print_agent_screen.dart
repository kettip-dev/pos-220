import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/print_agent.dart';
import '../l10n/l10n.dart';
import '../widgets/app_icon.dart';
import '../widgets/common.dart';

/// ⋮ → Print agent: turn this tablet into the restaurant's print agent.
class PrintAgentScreen extends StatefulWidget {
  const PrintAgentScreen({super.key});

  @override
  State<PrintAgentScreen> createState() => _PrintAgentScreenState();
}

class _PrintAgentScreenState extends State<PrintAgentScreen> {
  static const _soft = Color(0xFFF1F5F9);
  static const _ink = Color(0xFF0F172A);
  static const _slate = Color(0xFF64748B);
  static const _green = Color(0xFF44A13D);

  final agent = PrintAgent.instance;
  final _token = TextEditingController();
  final _ip = TextEditingController();
  bool _scanning = false;
  bool _editToken = false;

  @override
  void initState() {
    super.initState();
    _editToken = (agent.token ?? '').isEmpty;
  }

  @override
  void dispose() {
    _token.dispose();
    _ip.dispose();
    super.dispose();
  }

  Future<void> _saveToken() async {
    final t = _token.text.trim();
    if (!t.startsWith('rpa_')) {
      showMessage(context, tr('An agent token starts with rpa_'), error: true);
      return;
    }
    await agent.configure(token: t, on: true);
    _token.clear();
    setState(() => _editToken = false);
  }

  Future<void> _scan() async {
    setState(() => _scanning = true);
    try {
      await agent.scanNetwork();
    } catch (e) {
      if (mounted) showMessage(context, '$e', error: true);
    }
    if (mounted) setState(() => _scanning = false);
  }

  Future<void> _try(Future<void> Function() f, String ok) async {
    try {
      await f();
      if (mounted) showMessage(context, tr(ok));
    } catch (e) {
      if (mounted) showMessage(context, '$e', error: true);
    }
  }

  Widget _block({required List<Widget> children, EdgeInsets? padding}) =>
      Container(
        padding: padding ?? const EdgeInsets.all(16),
        decoration: BoxDecoration(
            color: Colors.white, borderRadius: BorderRadius.circular(14)),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );

  Widget _title(String s, {Widget? trailing}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(children: [
          Expanded(
            child: Text(tr(s),
                style: const TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w800, color: _ink)),
          ),
          if (trailing != null) trailing,
        ]),
      );

  InputDecoration _input(String hint) => InputDecoration(
        hintText: hint,
        filled: true,
        fillColor: _soft,
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none),
      );

  (Color, String) _statusInfo(String s) => switch (s) {
        'connected' => (_green, 'Connected · printing'),
        'connecting' => (const Color(0xFFF59E0B), 'Connecting…'),
        'rejected' => (Colors.red, 'Token rejected'),
        'error' => (Colors.red, 'Cannot reach the server'),
        _ => (_slate, 'Off'),
      };

  Widget _printerRow(String address, {int? ms}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
                color: _soft, borderRadius: BorderRadius.circular(10)),
            child: const AppIcon(Icons.print_outlined, color: _ink, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(address,
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, color: _ink)),
              if (ms != null)
                Text('$ms ms',
                    style: const TextStyle(fontSize: 12, color: _slate)),
            ]),
          ),
          TextButton(
            onPressed: () =>
                _try(() => agent.openDrawer(address), 'Drawer opened'),
            child: Text(tr('Drawer')),
          ),
          const SizedBox(width: 4),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFDCF2D8),
                foregroundColor: const Color(0xFF2E7D32)),
            onPressed: () =>
                _try(() => agent.testPrint(address), 'Test page sent'),
            child: Text(tr('Test print'),
                style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _soft,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        scrolledUnderElevation: 0,
        title: Text(tr('Print agent'),
            style: const TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: AnimatedBuilder(
        animation: Listenable.merge(
            [agent.status, agent.lastError, agent.jobs, agent.found]),
        builder: (context, _) {
          final (color, label) = _statusInfo(agent.status.value);
          final hasToken = (agent.token ?? '').isNotEmpty;
          return ListView(
            padding: const EdgeInsets.all(12),
            children: [
              _block(children: [
                Row(children: [
                  Container(
                    width: 48,
                    height: 48,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12)),
                    child: AppIcon(Icons.print_outlined, color: color),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(tr('Use this tablet as print agent'),
                              style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                  color: _ink)),
                          const SizedBox(height: 2),
                          Row(children: [
                            Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                    color: color, shape: BoxShape.circle)),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(tr(label),
                                  style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: color)),
                            ),
                          ]),
                        ]),
                  ),
                  Switch(
                    value: agent.enabled,
                    activeTrackColor: _green,
                    onChanged: hasToken
                        ? (v) async {
                            await agent.configure(on: v);
                            setState(() {});
                          }
                        : null,
                  ),
                ]),
                if (agent.lastError.value != null &&
                    agent.status.value != 'connected') ...[
                  const SizedBox(height: 10),
                  Text(agent.lastError.value!,
                      style: const TextStyle(color: Colors.red, fontSize: 13)),
                ],
                if (agent.enabled) ...[
                  const SizedBox(height: 14),
                  Row(children: [
                    _stat(tr('Printed'), '${agent.printed}', _green),
                    const SizedBox(width: 8),
                    _stat(tr('Failed'), '${agent.failed}',
                        agent.failed > 0 ? Colors.red : _slate),
                  ]),
                ],
              ]),
              const SizedBox(height: 10),
              _block(children: [
                _title('Agent token',
                    trailing: hasToken && !_editToken
                        ? TextButton(
                            onPressed: () => setState(() => _editToken = true),
                            child: Text(tr('Change')))
                        : null),
                if (hasToken && !_editToken)
                  Text('${tr('Saved')} ${agent.tokenHint}',
                      style: const TextStyle(color: _slate))
                else ...[
                  Row(children: [
                    Expanded(
                      child: TextField(
                        controller: _token,
                        obscureText: true,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: _input('rpa_…'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: tr('Paste'),
                      style: IconButton.styleFrom(
                          backgroundColor: _soft,
                          minimumSize: const Size(48, 48)),
                      onPressed: () async {
                        final d = await Clipboard.getData('text/plain');
                        if (d?.text != null) _token.text = d!.text!.trim();
                      },
                      icon: const AppIcon(Icons.content_paste, color: _ink),
                    ),
                  ]),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 48,
                    child: FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: _green),
                      onPressed: _saveToken,
                      child: Text(tr('Save and connect'),
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Text(
                    tr('On the web POS open Settings → Thermal Printers → Print Agents, tap Add Agent and copy the token. Use a separate agent for this tablet; one token works on one device at a time.'),
                    style: const TextStyle(fontSize: 12, color: _slate)),
              ]),
              const SizedBox(height: 10),
              _block(children: [
                _title(
                  'Printers on this Wi-Fi',
                  trailing: _scanning
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : TextButton.icon(
                          onPressed: _scan,
                          icon: const AppIcon(Icons.refresh, size: 18),
                          label: Text(tr('Scan'))),
                ),
                if (agent.found.value.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                        _scanning
                            ? tr('Looking for printers…')
                            : tr('No network printers found yet. Tap Scan.'),
                        style: const TextStyle(color: _slate)),
                  ),
                for (final p in agent.found.value)
                  _printerRow('${p['address']}', ms: p['ms'] as int?),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _ip,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: _input('192.168.1.200:9100'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    height: 48,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                          backgroundColor: _soft, foregroundColor: _ink),
                      onPressed: () {
                        final a = _ip.text.trim();
                        if (a.isNotEmpty) {
                          _try(() => agent.testPrint(a), 'Test page sent');
                        }
                      },
                      child: Text(tr('Test print'),
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
                ]),
              ]),
              if (agent.jobs.value.isNotEmpty) ...[
                const SizedBox(height: 10),
                _block(children: [
                  _title('Recent print jobs'),
                  for (final j in agent.jobs.value)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 5),
                              child: Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                      color: j.ok ? _green : Colors.red,
                                      shape: BoxShape.circle)),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('${j.label} → ${j.printer}',
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                            color: _ink)),
                                    if (j.error != null)
                                      Text(j.error!,
                                          style: const TextStyle(
                                              fontSize: 12, color: Colors.red)),
                                  ]),
                            ),
                            Text(
                                '${j.at.hour.toString().padLeft(2, '0')}:${j.at.minute.toString().padLeft(2, '0')}',
                                style: const TextStyle(
                                    fontSize: 12, color: _slate)),
                          ]),
                    ),
                ]),
              ],
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                    tr('Keep the tablet charging and on the same Wi-Fi as the printers. It keeps printing with the screen off. If it is offline, jobs wait on the server for up to 15 minutes.'),
                    style: const TextStyle(fontSize: 12, color: _slate)),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _stat(String label, String value, Color c) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
              color: _soft, borderRadius: BorderRadius.circular(12)),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(fontSize: 12, color: _slate)),
            Text(value,
                style: TextStyle(
                    fontSize: 22, fontWeight: FontWeight.w900, color: c)),
          ]),
        ),
      );
}
