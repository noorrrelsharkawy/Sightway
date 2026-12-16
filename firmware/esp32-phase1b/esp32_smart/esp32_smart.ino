// Sightway 4e9e3d8, stage 1B bench test only. No Wi-Fi, Telegram or remote SOS.
// For Arduino IDE open this sketch with the other files in this folder.
#include "Board.h"

void setup() { board::begin(); }
void loop()  { board::tick(); }
