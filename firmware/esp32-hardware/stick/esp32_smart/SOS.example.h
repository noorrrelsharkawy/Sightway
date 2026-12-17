// Copy to SOS.local.h privately. Use a new bot and consented test chat IDs.
// Active only with the explicit stick_sos build. Never distribute a configured binary.
#pragma once
namespace setup_sos {
static const char ssid[]="", pass[]="", token[]="";
static const char* const chats[]={""}; // 1 to 3 distinct IDs
}
