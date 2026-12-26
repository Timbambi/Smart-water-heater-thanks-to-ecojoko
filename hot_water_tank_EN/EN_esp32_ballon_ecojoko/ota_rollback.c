/* The Arduino core validates a program received over Wi-Fi as soon as it starts. We postpone that validation:
   it is done by otaService() (.ino) once the Wi-Fi and the web page really work. Without validation, the
   bootloader puts the previous program back by itself. */
#include <stdbool.h>
bool verifyRollbackLater(void) { return true; }
