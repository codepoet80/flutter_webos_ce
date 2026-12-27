// Puts a picture on the screen turned: the shaders and corners the programs and
// the launcher both draw with.
#pragma once

// p is a corner of the screen (0 to 1, y up), q where that corner reads the
// picture, size the screen's, angle what is left of an animated turn.
#define TURNED_VERTEX_SHADER \
  "attribute vec2 p; attribute vec2 q; uniform vec2 size; uniform float angle; varying vec2 t;" \
  "void main() { t = q; float c = cos(angle), s = sin(angle); vec2 v = (p - 0.5) * size;" \
  "float fit = min(1.0, min(size.x / (size.x * abs(c) + size.y * abs(s)), size.y / (size.x * abs(s) + size.y * abs(c))));" \
  "v = fit * vec2(c * v.x - s * v.y, s * v.x + c * v.y); gl_Position = vec4(v / size * 2.0, 0.0, 1.0); }"

static const float screen_corners[] = {0, 0, 1, 0, 0, 1, 1, 1};

// For each turn, where those corners read a picture whose first row is its
// bottom, as OpenGL draws one. A picture stored top row first reads 1 - y.
static const float picture_corners[4][8] = {
    {0, 0, 1, 0, 0, 1, 1, 1},
    {0, 1, 0, 0, 1, 1, 1, 0},
    {1, 1, 0, 1, 1, 0, 0, 0},
    {1, 0, 1, 1, 0, 0, 0, 1},
};
