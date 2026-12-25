import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../language.dart';
import '../logic/surroundings.dart';
import '../services/tour_guide.dart';
import 'ride_screen.dart';

/// Opens a page in the browser of the phone.
Future<void> openPage(BuildContext context, Uri url) async {
  var opened = false;
  try {
    opened = await launchUrl(url, mode: LaunchMode.externalApplication);
  } on Exception {
    opened = false;
  }
  if (!opened && context.mounted) {
    showProblem(
      context,
      tr(
        'Die Seite lässt sich nicht öffnen: ${url.host}',
        'The page cannot be opened: ${url.host}',
      ),
    );
  }
}

/// A picture from Wikimedia Commons, cut to the room it gets.
class PhotoView extends StatelessWidget {
  const PhotoView(this.photo, {super.key, this.width, this.height});
  final Photo photo;
  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: width,
      height: height,
      color: scheme.surfaceContainerHighest,
      child: Image.network(
        '${photo.small}',
        headers: TourGuide.headers,
        fit: BoxFit.cover,
        semanticLabel: photo.caption,
        frameBuilder: (_, child, frame, isAtOnce) => isAtOnce
            ? child
            : AnimatedOpacity(
                opacity: frame == null ? 0 : 1,
                duration: const Duration(milliseconds: 200),
                child: child,
              ),
        errorBuilder: (_, _, _) => Center(
          child: Icon(
            Icons.image_not_supported_outlined,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// Shows [photos] in full, with author and licence.
class PhotoScreen extends StatefulWidget {
  const PhotoScreen(this.photos, {super.key, this.first = 0});
  final List<Photo> photos;
  final int first;

  @override
  State<PhotoScreen> createState() => _PhotoScreenState();
}

class _PhotoScreenState extends State<PhotoScreen> {
  late int _index = widget.first;
  late final _pages = PageController(initialPage: widget.first);

  /// While a picture is enlarged, the finger moves it and not the pages.
  final _zoom = TransformationController();
  bool _isEnlarged = false;

  @override
  void initState() {
    super.initState();
    _zoom.addListener(() {
      final isEnlarged = _zoom.value.getMaxScaleOnAxis() > 1.01;
      if (isEnlarged != _isEnlarged) setState(() => _isEnlarged = isEnlarged);
    });
  }

  @override
  void dispose() {
    _pages.dispose();
    _zoom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final photo = widget.photos[_index];
    // Pictures look best on black, also in the light theme.
    return Theme(
      data: ThemeData.dark(),
      child: Builder(
        builder: (context) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            title: widget.photos.length < 2
                ? null
                : Text(
                    tr(
                      '${_index + 1} von ${widget.photos.length}',
                      '${_index + 1} of ${widget.photos.length}',
                    ),
                  ),
          ),
          body: SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: PageView.builder(
                    controller: _pages,
                    physics: _isEnlarged
                        ? const NeverScrollableScrollPhysics()
                        : null,
                    itemCount: widget.photos.length,
                    onPageChanged: (i) {
                      _zoom.value = Matrix4.identity();
                      setState(() => _index = i);
                    },
                    itemBuilder: (_, i) => i == _index
                        ? InteractiveViewer(
                            transformationController: _zoom,
                            maxScale: 5,
                            child: _picture(widget.photos[i]),
                          )
                        : _picture(widget.photos[i]),
                  ),
                ),
                _about(context, photo),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The small picture is there at once and stays until the large one has come.
  Widget _picture(Photo photo) => Stack(
    fit: StackFit.expand,
    children: [
      for (final url in [
        photo.small,
        if (photo.large != photo.small) photo.large,
      ])
        Image.network(
          '$url',
          headers: TourGuide.headers,
          fit: BoxFit.contain,
          excludeFromSemantics: url != photo.small,
          semanticLabel: url == photo.small ? photo.caption : null,
          errorBuilder: (_, _, _) => url == photo.small
              ? Center(
                  child: Text(
                    tr(
                      'Das Bild ist nicht erreichbar.',
                      'The picture cannot be loaded.',
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
    ],
  );

  Widget _about(BuildContext context, Photo photo) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          photo.caption,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 4),
        Text(
          tr('Foto: ${photo.author}', 'Photo: ${photo.author}'),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        Wrap(
          alignment: WrapAlignment.end,
          children: [
            if (photo.licenceUrl case final url?)
              TextButton(
                onPressed: () => openPage(context, url),
                child: Text(photo.licence),
              )
            else
              TextButton(onPressed: null, child: Text(photo.licence)),
            TextButton(
              onPressed: () => openPage(context, photo.page),
              child: const Text('Wikimedia Commons'),
            ),
          ],
        ),
      ],
    ),
  );
}
