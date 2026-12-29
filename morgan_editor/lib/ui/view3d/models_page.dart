import 'package:flutter/material.dart';
import '../../models/view_land.dart';
import '../fields.dart';
import '../mission/mission_state.dart';
import '../shell/documents.dart';
import 'gallery_frame.dart';

/// The document with everything the 3D view of the game can show.
class ModelsState extends DocState {
  /// The kind and the name of what is shown, as the gallery has it in its address.
  String address = 'figure/ol0';

  void show(String what) {
    address = what;
    refresh();
  }
}

class ModelsBody extends StatelessWidget {
  final ModelsState state;
  const ModelsBody(this.state, {super.key});

  @override
  Widget build(BuildContext context) => GalleryFrame(address: state.address, onAddress: (address) => state.address = address);
}

/// The map of a mission in 3D, as it is now.
class MissionIn3D extends StatelessWidget {
  final MissionState state;
  const MissionIn3D(this.state, {super.key});

  @override
  Widget build(BuildContext context) => GalleryFrame(land: context.project.viewLand(state.mission, state.onMap));
}

/// Leads from a figure or spell to its 3D form.
class In3D extends StatelessWidget {
  /// What the gallery calls it, null for a picture the campaign has added: it has no 3D form.
  final String? address;
  In3D.figure(PictureId figure, {super.key}) : address = figure.original == null ? null : 'figure/${figure.look}';
  const In3D.spell(int id, {super.key}) : address = 'spell/$id';

  @override
  Widget build(BuildContext context) {
    final w = context.workspace;
    final shown = address;
    if (shown == null) return const SizedBox();
    return IconAction(Icons.view_in_ar, 'Show in 3D', () {
      w.open(DocRef.models);
      w.models.show(shown);
    }, size: 15);
  }
}
