import 'package:flutter/widgets.dart';
import '../../models/studio_project.dart';
import 'gallery_frame_web.dart' if (dart.library.io) 'gallery_frame_io.dart' as impl;

/// The gallery of the 3D view (morgan_3d/gallery.html) as a part of the window. In the browser it is the page 3d/ beside
/// the editor; a desktop build has no page inside its window and opens the one on the web.
class GalleryFrame extends StatelessWidget {
  /// What it shows, "figure/ol3", unless there is a [land].
  final String address;

  /// A land of the campaign (models/view_land.dart), and nothing else.
  final Json? land;

  /// Somebody has chosen something else in the gallery.
  final ValueChanged<String>? onAddress;
  const GalleryFrame({super.key, this.address = '', this.land, this.onAddress});

  @override
  Widget build(BuildContext context) => impl.frame(address: address, land: land, onAddress: onAddress);
}
