import 'package:flutter/widgets.dart';

typedef GatheringRecipeChecklistBuilder =
    Widget Function(
      BuildContext context,
      bool Function(String item) hasMappedSpot,
      ValueChanged<String> showSpot,
      VoidCallback close,
      ValueChanged<GatheringRecipeLocations> showLocations,
    );

class GatheringRecipePoint {
  const GatheringRecipePoint({
    required this.id,
    required this.x,
    required this.z,
    required this.label,
    this.caption = '',
  });
  final String id, label, caption;
  final double x, z;
}

/// Read-only source coordinates, not a curated rotation or spawn guarantee.
class GatheringRecipeLocations {
  const GatheringRecipeLocations({
    required this.item,
    required this.points,
    required this.sourceNote,
  });
  final String item, sourceNote;
  final List<GatheringRecipePoint> points;
}

typedef GatheringGuideReturn = ({String label, VoidCallback action});
typedef GatheringMaterialRequest = ({
  String name,
  bool fromResourceMap,
  GatheringGuideReturn? returnTo,
});

/// Retained navigation request; does not touch session or inventory records.
class GatheringRecipeChecklistController extends ChangeNotifier {
  bool pending = false;
  GatheringMaterialRequest? _material;

  GatheringMaterialRequest? takeMaterial() {
    final request = _material;
    _material = null;
    return request;
  }

  void openMaterial(
    String name, {
    bool fromResourceMap = false,
    GatheringGuideReturn? returnTo,
  }) {
    if (name.trim().isEmpty) return;
    pending = false;
    _material = (
      name: name.trim(),
      fromResourceMap: fromResourceMap,
      returnTo: returnTo,
    );
    notifyListeners();
  }

  void open() {
    _material = null;
    pending = true;
    notifyListeners();
  }
}
