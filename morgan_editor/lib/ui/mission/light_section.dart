import 'package:flutter/material.dart';
import '../fields.dart';
import '../rows.dart';
import 'mission_state.dart';

/// Light and weather over the map of a mission, as the 3D view shows them.
class LightSection extends StatelessWidget {
  final Rec mission;
  const LightSection(this.mission, {super.key});

  @override
  Widget build(BuildContext context) {
    final light = mission.child('light');
    return Section('Light and weather', help: 'In "Modern (3D)". Caves and dungeons have neither sun nor weather: only haze and mood count there', children: [
      ChoiceBox(light, 'time', 'Time of day', kTimesOfDay, none: 'As usual', help: 'As usual: noon in a desert, afternoon elsewhere'),
      ChoiceBox(light, 'sun', 'Light from the', kSunSides, none: 'Usual side', help: 'Side of the sky where the sun stands, or the moons by night. As usual: east until noon, west after it'),
      ChoiceBox(light, 'weather', 'Weather', kWeathers, none: 'As usual', rebuild: true, help: 'As usual: falling ash beside a volcano, a clear sky elsewhere'),
      if (light['weather'] case final weather when weather != null && weather != 'clear')
        ChoiceBox(light, 'strength', 'Strength', kStrengths, fallback: 2, help: 'How heavy the weather is'),
      NumberBox(light, 'haze', 'Haze', max: 100, help: '0: only that of the weather. 100: what is far away is hidden'),
      ChoiceBox(light, 'mood', 'Mood', kMoods, fallback: 'plain', help: 'Colours and brightness of the whole picture'),
    ]);
  }
}

/// The right side of the 3D view: what is changed there is seen at once.
class LightInspector extends StatelessWidget {
  final MissionState state;
  const LightInspector(this.state, {super.key});

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InspectorHead(context.project.missionLabel(state.mission), detail: 'In "Modern (3D)"'),
        Expanded(child: InspectorBody(children: [LightSection(state.rec)])),
      ]);
}
