// Separate AI Thinker ESP32-CAM project. Local bench self-test by default.
// No network without Camera.local.h generated privately on the host.
#include "Camera.h"
void setup() { cam::begin(); }
void loop() { cam::run(); }
