import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moksh_player/services/stats.dart';
import 'package:moksh_player/ui/wrapped.dart';

WrappedData sample() {
  final items = [
    for (var k = 0; k < 6; k++) WrappedItem('A very long song title number $k that goes on and on', 'Some Artist $k', 600000 - k * 1000, 40 - k),
  ];
  return WrappedData(
    totalMs: 123456789,
    plays: 1234,
    songs: 321,
    artists: 87,
    days: 140,
    topSongs: items,
    topArtists: items,
    topAlbums: items,
    byHour: {for (var h = 0; h < 24; h++) h: h == 23 ? 50 : h},
  );
}

void main() {
  for (final size in [const Size(360, 640), const Size(412, 915)]) {
    testWidgets('story slides render without overflow at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: StoryScreen(data: sample(), label: '2026')));
      for (var k = 0; k < 8; k++) {
        await tester.pump(const Duration(milliseconds: 1600));
        expect(tester.takeException(), isNull);
        await tester.tapAt(Offset(size.width - 20, size.height / 2));
        await tester.pump(const Duration(milliseconds: 400));
      }
    });
  }

  testWidgets('stats banner renders', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Padding(padding: const EdgeInsets.all(16), child: StatsBanner(onTap: () {})))));
    expect(find.text('Stats'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('play story card renders inside a list', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ListView(children: [PlayStoryCard(label: '2026', onTap: () {})]))));
    expect(find.text('Play your story'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
