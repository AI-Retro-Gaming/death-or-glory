import 'dart:io';
import 'package:flutter/material.dart';
import '../fields.dart';
import '../rows.dart';

const String _gallery = 'https://pub-8f298a83c5c54cf889ff524304f61b83.r2.dev/3d/gallery.html?lang=en';

Widget frame({required String address, Json? land, ValueChanged<String>? onAddress}) => land == null
    ? Nothing('The figures, weapons, spells, buildings and lands of the 3D view are shown in a browser.',
        action: AddButton('Open in the browser', icon: Icons.open_in_browser, onPressed: () => _open('$_gallery#$address')))
    : const Nothing('The 3D view of a map of your own is part of Morgan Studio in the browser. '
        'Save the campaign to a file and open it there.');

void _open(String address) {
  final (program, before) = Platform.isWindows ? ('rundll32', ['url.dll,FileProtocolHandler']) : (Platform.isMacOS ? 'open' : 'xdg-open', const <String>[]);
  Process.run(program, [...before, address]);
}
