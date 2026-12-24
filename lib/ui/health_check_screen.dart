import 'package:material_ui/material_ui.dart';

import '../controllers/health_check.dart';
import '../services.dart';
import 'format.dart';

/// Shows for each kind of health data whether it arrives, and what to do when
/// it does not.
class HealthCheckScreen extends StatefulWidget {
  const HealthCheckScreen({super.key});

  @override
  State<HealthCheckScreen> createState() => _HealthCheckScreenState();
}

class _HealthCheckScreenState extends State<HealthCheckScreen>
    with WidgetsBindingObserver {
  late final _services = Services.of(context);
  List<HealthFinding>? _findings;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Back from Google Health or the settings: something may have changed.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    if (_checking || !mounted) return;
    setState(() => _checking = true);
    // Reads the permissions anew, and brings the live page up to date.
    await _services.live.refresh();
    await _services.sleep.load(force: true);
    final findings = await checkHealth(_services.health);
    if (!mounted) return;
    setState(() {
      _findings = findings;
      _checking = false;
    });
  }

  Future<void> _allow() async {
    await _services.live.requestAccess();
    await _check();
  }

  Future<void> _openHealthConnect() async {
    final messenger = ScaffoldMessenger.of(context);
    if (await _services.phone.openHealthConnect()) return;
    messenger.showSnackBar(
      const SnackBar(content: Text('Health Connect ließ sich nicht öffnen.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final findings = _findings;
    return Scaffold(
      appBar: AppBar(title: const Text('Werte prüfen')),
      body: findings == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _check,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _Advice(findings),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      if (findings.any(
                        (f) => f.state == HealthState.notAllowed,
                      ))
                        FilledButton(
                          onPressed: _checking ? null : _allow,
                          child: const Text('Zugriff erlauben'),
                        ),
                      OutlinedButton(
                        onPressed: _openHealthConnect,
                        child: const Text('Health Connect öffnen'),
                      ),
                      TextButton(
                        onPressed: _checking ? null : _check,
                        child: Text(_checking ? 'Prüft …' : 'Neu prüfen'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  for (final f in findings) _Finding(f),
                ],
              ),
            ),
    );
  }
}

class _Advice extends StatelessWidget {
  const _Advice(this.findings);
  final List<HealthFinding> findings;

  static const _steps = [
    'Google Health öffnen und links oben auf „Verbindungen“ tippen, '
        'dann „Partner-Apps“.',
    'Unter „Verbindungen hinzufügen“ bei „Gesundheits-Apps '
        'synchronisieren“ auf „Einrichten“ tippen.',
    'Alles erlauben, auch das Schreiben und den Zugriff im Hintergrund.',
    'Danach unter „Health Connect verwalten“ rechts oben auf '
        '„Synchronisieren“ tippen und hier neu prüfen.',
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final missing = !googleShares(findings);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: missing
              ? [
                  Text(
                    'So gibt Google Health die Werte weiter',
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Über Bluetooth sendet der Fitbit Air nur den Puls. '
                    'Schlaf und alles andere legt Google Health in Health '
                    'Connect ab. Das muss dort einmal eingerichtet sein:',
                  ),
                  for (final (i, step) in _steps.indexed)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(width: 24, child: Text('${i + 1}.')),
                          Expanded(child: Text(step)),
                        ],
                      ),
                    ),
                ]
              : const [
                  Text(
                    'Neue Werte kommen, sobald Google Health das Armband '
                    'synchronisiert hat.',
                  ),
                ],
        ),
      ),
    );
  }
}

class _Finding extends StatelessWidget {
  const _Finding(this.finding);
  final HealthFinding finding;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sample = finding.sample;
    final (icon, color, text) = switch (finding.state) {
      HealthState.found => (
        Icons.check_circle,
        scheme.primary,
        'Zuletzt ${formatAge(DateTime.now().difference(sample!.end ?? sample.time))}, '
            'aus ${sample.source}',
      ),
      HealthState.empty => (
        Icons.remove_circle_outline,
        scheme.outline,
        finding.sharedByGoogle
            ? 'Erlaubt, aber in Health Connect liegt nichts'
            : 'Nichts da. Google Health gibt diesen Wert laut Google nicht '
                  'weiter.',
      ),
      HealthState.notAllowed => (
        Icons.lock_outline,
        scheme.error,
        'Die App darf diesen Wert nicht lesen',
      ),
      HealthState.failed => (
        Icons.error_outline,
        scheme.error,
        'Lesen fehlgeschlagen: ${finding.problem}',
      ),
    };
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: color),
      title: Text(finding.label),
      subtitle: Text(text, maxLines: 4, overflow: TextOverflow.ellipsis),
    );
  }
}
