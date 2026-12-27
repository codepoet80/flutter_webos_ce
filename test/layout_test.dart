import 'package:test/test.dart';

import 'c_program.dart';

void main() {
  Future<String> run(String body) => runC(
    '#include <stdio.h>\n#include "layout.h"\n#include "turned_quad.h"\n#include "spin.h"\nint main(void) {\n$body\nreturn 0; }\n',
    ['native/host/layout.c'],
    'native/host',
  );

  test('the interface is sized by the screen\'s density', () async {
    // Narrow screens are 360 wide; a TouchPad is one to one; a dense screen
    // grows with its dots, but never to less than 360 wide.
    final out = await run(
      '''
  int screens[][3] = {{480,800,260},{320,480,180},{1024,768,132},{1080,2400,400},{720,1280,480},{1280,800,0}};
  for (int i = 0; i < 6; i++)
    printf("%.3f ", pixel_ratio(screens[i][0], screens[i][1], screens[i][2]));''',
    );
    expect(out, '1.333 0.889 1.000 2.500 2.000 1.000 ');
  });

  test('each orientation is a turn of the screen', () async {
    final out = await run(
      '''
  for (int wide = 0; wide < 2; wide++)
    for (int i = 0; i < 4; i++) printf("%d", turn_for_orientation(i, wide));''',
    );
    // portraitUp, landscapeLeft, portraitDown, landscapeRight.
    expect(out, '03211032');
  });

  test('the app follows how it is held, as far as it allows', () async {
    final out = await run('''
  printf("%d ", turn_to_use(0, 3, 0, 0, 0));       // Anything allowed.
  printf("%d ", turn_to_use(1, 3, 0, 0, 0));       // Portrait only.
  printf("%d ", turn_to_use(1, 0, 0, 1, 0));       // Portrait only, on a wide screen.
  printf("%d ", turn_to_use(2 | 8, 0, 1, 0, 0));   // Either landscape, held upright: stays.
  printf("%d", turn_to_use(2 | 8, 1, 3, 0, 0));    // and follows a flip.''');
    expect(out, '3 0 1 1 1');
  });

  // webOS's keyboard does not turn with the app.
  test('the app stands as the keyboard does while it shows', () async {
    final out = await run(
      '''
  printf("%d ", turn_to_use(0, 3, 3, 0, 1));      // Held sideways: upright.
  printf("%d ", turn_to_use(0, 1, 0, 1, 1));      // On a wide screen too.
  printf("%d", turn_to_use(2 | 8, 1, 3, 0, 1));   // Landscape only: as it is.''',
    );
    expect(out, '0 0 3');
  });

  test('a touch lands where the turned picture shows it', () async {
    final out = await run('''
  for (int turn = 0; turn < 4; turn++) {
    double x, y;
    turn_point(turn, 100, 200, 10, 30, &x, &y);
    printf("%g,%g ", x, y);
  }''');
    expect(out, '10,30 170,10 90,170 30,90 ');
  });

  test('a turn starts where the picture was and ends where it goes', () async {
    final out = await run(
      '''
  int turns[][2] = {{0,1},{1,0},{0,3},{3,0},{0,2}};
  for (int i = 0; i < 5; i++)
    printf("%g/%g/%g ", spin_degrees(turns[i][0], turns[i][1], 0),
           spin_degrees(turns[i][0], turns[i][1], 0.5), spin_degrees(turns[i][0], turns[i][1], 1));''',
    );
    // The short way round; either way for upside down.
    expect(out, '-90/-45/0 90/45/0 90/45/0 -90/-45/0 -180/-90/0 ');
  });

  test('the picture is drawn where touches are read from', () async {
    final out = await run('''
  int width = 100, height = 200;
  for (int turn = 0; turn < 4; turn++)
    for (int i = 0; i < 4; i++) {
      // A corner of the screen, and the point of the picture a touch there means.
      double x, y;
      int across = turn & 1 ? height : width, down = turn & 1 ? width : height;
      turn_point(turn, width, height, screen_corners[2 * i] * width, (1 - screen_corners[2 * i + 1]) * height, &x, &y);
      if (x / across != picture_corners[turn][2 * i] || 1 - y / down != picture_corners[turn][2 * i + 1])
        printf("turn %d corner %d; ", turn, i);
    }
  printf("done");''');
    expect(out, 'done');
  });
}
