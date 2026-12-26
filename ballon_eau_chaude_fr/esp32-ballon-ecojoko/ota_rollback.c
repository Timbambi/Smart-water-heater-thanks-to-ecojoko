/* Le coeur Arduino valide d'office un programme recu par le Wi-Fi des son demarrage. On repousse cette validation :
   elle est faite par otaService() (.ino) quand le Wi-Fi et la page web marchent vraiment. Sans validation, le
   chargeur de demarrage remet tout seul l'ancien programme. */
#include <stdbool.h>
bool verifyRollbackLater(void) { return true; }
