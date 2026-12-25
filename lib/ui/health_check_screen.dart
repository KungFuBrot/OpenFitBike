import 'package:material_ui/material_ui.dart';

import '../controllers/health_check.dart';
import '../language.dart';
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
      SnackBar(
        content: Text(
          tr(
            'Health Connect ließ sich nicht öffnen.',
            'Health Connect could not be opened.',
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final findings = _findings;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Werte prüfen', 'Check values'))),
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
                          child: Text(tr('Zugriff erlauben', 'Allow access')),
                        ),
                      OutlinedButton(
                        onPressed: _openHealthConnect,
                        child: Text(
                          tr('Health Connect öffnen', 'Open Health Connect'),
                        ),
                      ),
                      TextButton(
                        onPressed: _checking ? null : _check,
                        child: Text(
                          _checking
                              ? tr('Prüft …', 'Checking …')
                              : tr('Neu prüfen', 'Check again'),
                        ),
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

  static List<String> get _steps => [
    tr(
      'Google Health öffnen und links oben auf „Verbindungen“ tippen, '
          'dann „Partner-Apps“.',
      'Open Google Health, tap “Connections” at the top left, then '
          '“Partner apps”.',
    ),
    tr(
      'Unter „Verbindungen hinzufügen“ bei „Gesundheits-Apps '
          'synchronisieren“ auf „Einrichten“ tippen.',
      'Under “Add connections”, tap “Sync your favorite health apps”, '
          'then “Set up”.',
    ),
    tr(
      'Das Schreiben in Health Connect erlauben. Lesen muss Google Health '
          'dafür nichts.',
      'Allow writing to Health Connect. Google Health does not need '
          'to read anything for this.',
    ),
    tr(
      'Danach unter „Health Connect verwalten“ rechts oben auf '
          '„Synchronisieren“ tippen und hier neu prüfen.',
      'Then tap “Sync” at the top right under “Manage Health '
          'Connect”, and check again here.',
    ),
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
                    tr(
                      'So kommen die Werte in die App',
                      'How the values get into the app',
                    ),
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    tr(
                      'Über Bluetooth kommt nur der Puls. Schlaf und alles '
                          'andere muss die App deines Trackers an Health Connect '
                          'weitergeben. Das schaltest du dort einmal ein, meist in '
                          'den Einstellungen unter „Health Connect“.',
                      'Over Bluetooth only the heart rate comes in. Sleep and '
                          'everything else has to be passed on to Health Connect by the '
                          'app of your tracker. You switch that on there once, mostly in '
                          'its settings under “Health Connect”.',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    tr(
                      'In Google Health (Fitbit) geht es so:',
                      'In Google Health (Fitbit) it works like this:',
                    ),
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
              : [
                  Text(
                    tr(
                      'Neue Werte kommen, sobald sich dein Tracker mit seiner '
                          'App synchronisiert hat.',
                      'New values come in as soon as your tracker has synced with its app.',
                    ),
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
            tr('Wer darf deine Werte lesen?', 'Who may read your values?'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(
            tr(
              'Health Connect speichert sie nur auf diesem Handy und gibt sie '
                  'nur Apps, denen du es einzeln erlaubt hast. In Health Connect '
                  'zeigt „App-Berechtigungen“ alle Apps mit Zugriff. Dort kannst du '
                  'ihn jeder anderen App entziehen, dann liest nur OpenHikeAndBike mit.\n\n'
                  'OpenHikeAndBike liest nur und schickt keine Gesundheitsdaten ins '
                  'Internet.',
              'Health Connect keeps them only on this phone and gives them '
                  'only to apps that you have allowed one by one. In Health '
                  'Connect, “App permissions” shows all apps with access. There '
                  'you can take it away from every other app, and then only '
                  'OpenHikeAndBike can read them.\n\nOpenHikeAndBike only reads '
                  'and sends no health data to the internet.',
            ),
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
        tr(
          'Zuletzt ${formatAge(DateTime.now().difference(sample!.end ?? sample.time))}, '
              'von ${finding.origin!.text}',
          'Last '
              '${formatAge(DateTime.now().difference(sample.end ?? sample.time))}, '
              'from ${finding.origin!.text}',
        ),
      ),
      HealthState.empty => (
        Icons.remove_circle_outline,
        scheme.outline,
        finding.sharedByGoogle
            ? tr(
                'Erlaubt, aber in Health Connect liegt nichts',
                'Allowed, but there is nothing in Health Connect',
              )
            : tr(
                'Erlaubt, aber in Health Connect liegt nichts. Google Health '
                    'zum Beispiel gibt diesen Wert nicht weiter.',
                'Allowed, but there is nothing in Health Connect. Google '
                    'Health, for example, does not pass this value on.',
              ),
      ),
      HealthState.notAllowed => (
        Icons.lock_outline,
        scheme.error,
        tr(
          'Die App darf diesen Wert nicht lesen',
          'The app may not read this value',
        ),
      ),
      HealthState.failed => (
        Icons.error_outline,
        scheme.error,
        tr(
          'Lesen fehlgeschlagen: ${finding.problem}',
          'Reading failed: ${finding.problem}',
        ),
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
