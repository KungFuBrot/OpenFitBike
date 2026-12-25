import 'dart:async';

import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../language.dart';
import '../models.dart';
import '../services.dart';
import '../services/routing.dart';

/// Result of the search. A null [place] stands for the extra entry
/// ([PlaceSearch.extraLabel]).
class PickedPlace {
  const PickedPlace(this.place) : onMap = false;

  /// The user wants to point at it on the map instead.
  const PickedPlace.onMap() : place = null, onMap = true;
  final Place? place;
  final bool onMap;
}

class PlaceSearch extends StatefulWidget {
  const PlaceSearch({
    super.key,
    required this.title,
    this.extraIcon,
    this.extraLabel,
    this.near,
  });
  final String title;

  /// An entry above the results, such as the current position.
  final IconData? extraIcon;
  final String? extraLabel;
  final LatLng? near;

  @override
  State<PlaceSearch> createState() => _PlaceSearchState();
}

class _PlaceSearchState extends State<PlaceSearch> {
  Timer? _delay;
  int _request = 0;
  List<Place>? _places;
  String? _problem;

  @override
  void dispose() {
    _delay?.cancel();
    super.dispose();
  }

  void _onText(String text) {
    _delay?.cancel();
    if (text.trim().length < 3) return;
    // Waits for a pause in typing, to keep the load on the service low.
    _delay = Timer(
      const Duration(milliseconds: 500),
      () => _search(text.trim()),
    );
  }

  Future<void> _search(String text) async {
    final request = ++_request;
    List<Place>? places;
    String? problem;
    try {
      places = await Services.of(context).routing
          .search(text, near: widget.near);
      if (places.isEmpty) problem = tr('Nichts gefunden.', 'Nothing found.');
    } on RoutingException catch (e) {
      problem = e.message;
    }
    if (!mounted || request != _request) return;
    setState(() {
      _places = places;
      _problem = problem;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: TextField(
        autofocus: true,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: tr(
            '${widget.title}: Ort oder Adresse',
            '${widget.title}: place or address',
          ),
          border: InputBorder.none,
        ),
        onChanged: _onText,
        onSubmitted: (text) {
          _delay?.cancel();
          if (text.trim().isNotEmpty) _search(text.trim());
        },
      ),
    ),
    body: ListView(
      children: [
        ListTile(
          leading: const Icon(Icons.touch_app_outlined),
          title: Text(tr('Auf der Karte wählen', 'Choose on the map')),
          onTap: () => Navigator.pop(context, const PickedPlace.onMap()),
        ),
        if (widget.extraLabel case final label?)
          ListTile(
            leading: Icon(widget.extraIcon),
            title: Text(label),
            onTap: () => Navigator.pop(context, const PickedPlace(null)),
          ),
        if (_problem case final problem?)
          Padding(padding: const EdgeInsets.all(16), child: Text(problem)),
        for (final place in _places ?? const <Place>[])
          ListTile(
            leading: const Icon(Icons.place_outlined),
            title: Text(place.name),
            subtitle: place.detail.isEmpty ? null : Text(place.detail),
            onTap: () => Navigator.pop(context, PickedPlace(place)),
          ),
      ],
    ),
  );
}
