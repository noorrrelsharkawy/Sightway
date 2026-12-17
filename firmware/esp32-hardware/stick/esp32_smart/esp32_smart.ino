// Sightway stage 3 bench. Remote SOS requires explicit stick_sos build and local provisioning.
// For Arduino IDE open this sketch with the other files in this folder.
#include "Board.h"

void setup() { board::begin(); }
void loop()  { board::tick(); }
