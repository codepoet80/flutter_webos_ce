import 'package:test/test.dart';

import 'c_program.dart';

void main() {
  Future<String> run(String body) => runC(
    '#include <stdio.h>\n#include "layout.h"\nint main(void) {\n$body\nreturn 0; }\n',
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
  printf("%d ", turn_to_use(0, 3, 0, 0));       // Anything allowed.
  printf("%d ", turn_to_use(1, 3, 0, 0));       // Portrait only.
  printf("%d ", turn_to_use(1, 0, 0, 1));       // Portrait only, on a wide screen.
  printf("%d ", turn_to_use(2 | 8, 0, 1, 0));   // Either landscape, held upright: stays.
  printf("%d", turn_to_use(2 | 8, 1, 3, 0));    // and follows a flip.''');
    expect(out, '3 0 1 1 1');
  });

  test('a touch lands where the turned picture shows it', () async {
    final out = await run('''
  for (int turn = 0; turn < 4; turn++) {
    double m[6], x, y;
    turn_point(turn, 100, 200, 10, 30, &x, &y);
    turn_matrix(turn, 100, 200, m);
    // The matrix takes the view's point back to the screen's.
    printf("%g,%g>%g,%g ", x, y, m[0]*x + m[1]*y + m[2], m[3]*x + m[4]*y + m[5]);
  }''');
    expect(out, '10,30>10,30 170,10>10,30 90,170>10,30 30,90>10,30 ');
  });
}
