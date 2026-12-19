import 'dart:ui';

const ink = Color(0xff101d2c),
    panel = Color(0xff192a3c),
    muted = Color(0xff8fa7b9),
    mint = Color(0xff88efd0),
    white = Color(0xffeef6f7),
    line = Color(0xff304254);

Color qiColor(int count) => count == 0
    ? mint
    : count == 1
    ? const Color(0xffff997e)
    : const Color(0xffb29dff);
