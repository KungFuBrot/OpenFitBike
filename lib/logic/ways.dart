import '../models.dart';

/// Reads what OpenStreetMap knows about a way. Tags come as BRouter writes
/// them: `highway=path surface=ground`.

const _lanes = {
  'lane',
  'track',
  'opposite_lane',
  'opposite_track',
  'share_busway',
};
const _sides = {'cycleway', 'cycleway:left', 'cycleway:right', 'cycleway:both'};

/// Ways that cars hardly use.
const _apart = {
  'highway=path',
  'highway=footway',
  'highway=track',
  'highway=pedestrian',
  'highway=service',
  'highway=bridleway',
};

/// Whether OpenStreetMap way tags describe a way meant for bikes: a cycle path
/// or lane, a bicycle street, or a path signposted for cycling.
bool isCycleway(String wayTags) =>
    wayTags.contains('bicycle=designated') ||
    isOwnCycleway(wayTags) ||
    _besideRoad(wayTags, _lanes);

/// Whether bikes have a way apart from the cars, or a bicycle street. A
/// painted lane is not enough.
bool isOwnCycleway(String wayTags) {
  final tags = wayTags.split(' ').toSet();
  return tags.contains('highway=cycleway') ||
      tags.contains('bicycle_road=yes') ||
      tags.contains('cyclestreet=yes') ||
      tags.contains('bicycle=designated') && tags.any(_apart.contains) ||
      _besideRoad(wayTags, const {'track', 'opposite_track'});
}

bool _besideRoad(String wayTags, Set<String> values) =>
    wayTags.split(' ').any((tag) {
      final at = tag.indexOf('=');
      return at > 0 &&
          _sides.contains(tag.substring(0, at)) &&
          values.contains(tag.substring(at + 1));
    });

const _mainRoads = {
  'highway=trunk',
  'highway=trunk_link',
  'highway=primary',
  'highway=primary_link',
  'highway=secondary',
  'highway=secondary_link',
  'highway=tertiary',
  'highway=tertiary_link',
};

/// Whether the way is a main road without a path or lane for bikes.
bool isBusyRoad(String wayTags) =>
    wayTags.split(' ').any(_mainRoads.contains) && !isCycleway(wayTags);

/// Whether the way is a trail or another way away from cars.
bool isFootpath(String wayTags) {
  const paths = {
    'highway=path',
    'highway=track',
    'highway=footway',
    'highway=bridleway',
    'highway=steps',
    'highway=pedestrian',
  };
  return wayTags.split(' ').any(paths.contains);
}

/// Whether the way is a main road where walkers have no way of their own.
bool isRoadWithoutSidewalk(String wayTags) {
  const beside = {
    'sidewalk=both',
    'sidewalk=left',
    'sidewalk=right',
    'sidewalk=yes',
    'foot=use_sidepath',
    'foot=designated',
  };
  final tags = wayTags.split(' ');
  return tags.any(_mainRoads.contains) && !tags.any(beside.contains);
}

/// How hard a path is on the scale of the Swiss Alpine Club, 1 to 6. 0 when
/// OpenStreetMap does not tell.
int sacGrade(String wayTags) {
  const grades = [
    'hiking',
    'mountain_hiking',
    'demanding_mountain_hiking',
    'alpine_hiking',
    'demanding_alpine_hiking',
    'difficult_alpine_hiking',
  ];
  for (final tag in wayTags.split(' ')) {
    if (tag.startsWith('sac_scale=')) {
      return grades.indexOf(tag.substring('sac_scale='.length)) + 1;
    }
  }
  return 0;
}

WayKind wayKind(String wayTags, Sport sport) => switch (sport) {
  Sport.hiking when isFootpath(wayTags) => WayKind.own,
  Sport.hiking when isRoadWithoutSidewalk(wayTags) => WayKind.busy,
  Sport.hiking => WayKind.quiet,
  Sport.cycling when isOwnCycleway(wayTags) => WayKind.own,
  Sport.cycling when isCycleway(wayTags) => WayKind.lane,
  Sport.cycling when isBusyRoad(wayTags) => WayKind.busy,
  Sport.cycling when isFootpath(wayTags) => WayKind.nature,
  Sport.cycling => WayKind.quiet,
};

GroundKind groundKind(String wayTags) {
  String? value(String key) => wayTags
      .split(' ')
      .where((t) => t.startsWith('$key='))
      .map((t) => t.substring(key.length + 1))
      .firstOrNull;
  return switch (value('surface')) {
    'asphalt' ||
    'concrete' ||
    'paved' ||
    'paving_stones' ||
    'metal' ||
    'wood' => GroundKind.smooth,
    'sett' || 'cobblestone' => switch (value('smoothness')) {
      'excellent' || 'very_good' || 'good' => GroundKind.smooth,
      _ => GroundKind.cobbles,
    },
    'compacted' || 'fine_gravel' => GroundKind.fine,
    null => switch (value('tracktype')) {
      'grade1' => GroundKind.smooth,
      'grade2' => GroundKind.fine,
      'grade3' || 'grade4' || 'grade5' => GroundKind.rough,
      _ => GroundKind.unknown,
    },
    _ => GroundKind.rough,
  };
}

/// Splits a route into stretches of the same kind. [rows] hold the end of each
/// piece of the way as (longitude, latitude) in millionths of a degree, its
/// length in metres and its tags. [points] are the points of the route in the
/// same unit.
List<WaySection> waySections(
  List<(int, int)> points,
  List<(int, int, int, String)> rows,
  Sport sport,
) {
  final result = <WaySection>[];
  var from = 0;
  for (final (lon, lat, metres, tags) in rows) {
    final to = points.indexOf((lon, lat), from);
    // Unknown place: its metres would end up on the wrong stretch.
    if (to < 0) return const [];
    final way = wayKind(tags, sport);
    final ground = groundKind(tags);
    final last = result.lastOrNull;
    if (last != null && last.way == way && last.ground == ground) {
      result.last = WaySection(
        last.from,
        to,
        way: way,
        ground: ground,
        metres: last.metres + metres,
      );
    } else if (to > from || metres > 0) {
      result.add(
        WaySection(from, to, way: way, ground: ground, metres: metres),
      );
    }
    from = to;
  }
  return result;
}
