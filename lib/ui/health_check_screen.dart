import 'package:material_ui/material_ui.dart';

import '../controllers/health_check.dart';
import '../services.dart';
import 'format.dart';

Future<void> openHealthCheck(BuildContext context) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => const HealthCheckScreen()));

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
                  const SizedBox(height: 12),
                  const _Privacy(),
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
    'Das Schreiben in Health Connect erlauben. Lesen muss Google Health '
        'dafür nichts.',
    'Danach unter „Health Connect verwalten“ rechts oben auf '
        '„Synchronisieren“ tippen und hier neu prüfen.',
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final missing = !trackerShares(findings);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: missing
              ? [
                  Text(
                    'So kommen die Werte in die App',
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Über Bluetooth kommt nur der Puls. Schlaf und alles '
                    'andere muss die App deines Trackers an Health Connect '
                    'weitergeben. Das schaltest du dort einmal ein, meist in '
                    'den Einstellungen unter „Health Connect“.',
                  ),
                  const SizedBox(height: 8),
                  const Text('In Google Health (Fitbit) geht es so:'),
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
                    'Neue Werte kommen, sobald sich dein Tracker mit seiner '
                    'App synchronisiert hat.',
                  ),
                ],
        ),
      ),
    );
  }
}

/// Who else can see the values.
class _Privacy extends StatelessWidget {
  const _Privacy();

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Wer darf deine Werte lesen?',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          const Text(
            'Health Connect speichert sie nur auf diesem Handy und gibt sie '
            'nur Apps, denen du es einzeln erlaubt hast. In Health Connect '
            'zeigt „App-Berechtigungen“ alle Apps mit Zugriff. Dort kannst du '
            'ihn jeder anderen App entziehen, dann liest nur OpenHikeAndBike mit.\n\n'
            'OpenHikeAndBike liest nur und schickt keine Gesundheitsdaten ins '
            'Internet.',
          ),
        ],
      ),
    ),
  );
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
            'von ${finding.origin!.text}',
      ),
      HealthState.empty => (
        Icons.remove_circle_outline,
        scheme.outline,
        finding.sharedByGoogle
            ? 'Erlaubt, aber in Health Connect liegt nichts'
            : 'Erlaubt, aber in Health Connect liegt nichts. Google Health '
                  'zum Beispiel gibt diesen Wert nicht weiter.',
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
