<p align="center">
  <img src="../doc/capt_1.png" alt="Interface web du ballon d'eau chaude intelligent" width="100%">
</p>

**🌐 Langue : [English](../README.md) | Français**

# Ballon d'eau chaude intelligent (ESP32 + Ecojoko + Shelly/Ogemray)

> [!CAUTION]
> ## ⚠️ AVERTISSEMENT DE SÉCURITÉ – TENSION SECTEUR (230 V) ET FORTE PUISSANCE
>
> Ce projet pilote un chauffe-eau électrique : **tension secteur 230 V et charge de plusieurs kilowatts** (typiquement 2 à 3 kW, soit 10 à 15 A ou plus). Une erreur peut provoquer **électrocution, incendie ou mort**.
>
> - **Coupez toujours le circuit au disjoncteur et vérifiez l'absence de tension** avant de toucher au câblage, au relais ou au contacteur.
> - **Tout travail côté 230 V doit être réalisé par un électricien qualifié**, ou par une personne qui maîtrise parfaitement ces travaux et y est légalement autorisée dans son pays. Dans le doute, ne le faites pas.
> - Vérifiez que le relais (Shelly / Ogemray) est **dimensionné pour la charge** (courant, service continu, dissipation thermique) et que la **section des câbles, les bornes et les protections** (disjoncteur, différentiel 30 mA) sont adaptées.
> - **Séparez strictement l'électronique basse tension (ESP32, C3, buzzer, câblage) des parties secteur**, dans un boîtier fermé et isolé, sans aucun conducteur sous tension accessible.
> - **Ne retirez et ne contournez jamais les sécurités propres au chauffe-eau** (thermostat, sécurité thermique, soupape de sécurité). Un logiciel ne remplace jamais une sécurité matérielle.
> - Le programme peut tomber en panne (coupure réseau, bug, plantage). Le relais peut rester enclenché ou coupé de façon inattendue : **ne comptez jamais sur ce système comme unique barrière de sécurité.**
> - Ce projet est fourni **en l'état, sans aucune garantie**. Vous le construisez, l'installez et l'utilisez **à vos risques et sous votre seule responsabilité**. L'auteur ne peut être tenu responsable d'aucun dommage, blessure ou perte.

Contrôleur de chauffe-eau électrique piloté par un ESP32, qui optimise le déclenchement de la chauffe en fonction :
- du **surplus solaire** (remonté par l'API interne d'**Ecojoko**),
- des **heures creuses / heures pleines** (tarif Linky),
- et d'une **logique tarifaire** (rentabilité HC vs HP, prévision des besoins).

Le relais de puissance (**Shelly 1PM Gen3**, remplacé depuis par un module **Ogemray 25A** compatible API Shelly) coupe/active le chauffe-eau, le contacteur jour/nuit d'origine restant forcé en position permanente. Un second ESP32-C3 fait office de **chien de garde** externe (watchdog), indépendant du système principal, avec buzzer d'alarme.

> *English version of the firmware and documentation available in [`hot_water_tank_EN/`](../hot_water_tank_EN), and the English README at the [repository root](../README.md).*

---

## Structure du dépôt

```
arduino-hot-water-tank/
├── README.md                                   English README (repository home page)
├── doc/
│   ├── capt_1.png                              Screenshot of the web interface (README banner)
│   ├── box/                                    Photos of the enclosure assembly
│   │   └── animation_montage/                  Assembly animations: videos and 3D page (FR + EN)
│   └── web/                                    Screenshots of the web interface, old interface in ancien_index/
├── stl/                                        3D-printable enclosure parts
│   ├── 1_esp/
│   │   ├── 1_esp.STL                           Single-ESP enclosure (body)
│   │   └── 1_esp_top.STL                       Single-ESP enclosure (top)
│   └── 2_esp/
│       ├── 2_esp.STL                           Dual-ESP enclosure (body)
│       └── 2_esp_top.STL                       Dual-ESP enclosure (top)
│
├── ballon_eau_chaude_fr/                       French version (main)
│   ├── README.md                               French README
│   ├── index/
│   │   ├── index.html                          Web interface source (readable version)
│   │   ├── generer_page.mjs                    Met index.html dans page_web.h
│   │   └── ancien_2026.12.30-1/                Page web précédente
│   ├── installation_usb/                       Dernière installation par câble, avec recopie des données
│   ├── esp32-ballon-ecojoko/                   Main firmware (ESP32)
│   │   ├── esp32-ballon-ecojoko.ino            Arduino program
│   │   ├── page_web.h                          Page web compressée, incluse dans le programme (générée)
│   │   ├── partitions.csv                      Mémoire : 2 emplacements programme + données
│   │   ├── ota_rollback.c                      Retour automatique à l'ancienne version
│   │   └── tests/
│   │       └── index.test.mjs                  Tests for the interface's JS functions
│   ├── C3/
│   │   └── watchdog_c3/
│   │       └── watchdog_c3.ino                 Watchdog firmware (ESP32-C3)
│   ├── Guide_de_demarrage_Ballon_eau_chaude.docx/.pdf   Installation and setup
│   ├── Manuel_utilisation_Ballon.docx/.pdf              Daily use (interface, settings, glossary)
│   ├── Reference_technique_Ballon.docx/.pdf             Internals (Wi-Fi, Ecojoko/Shelly, diagnostics, troubleshooting)
│   └── montage_boitier_esp.docx/.pdf                    Physical enclosure assembly (single or dual ESP)
│
└── hot_water_tank_EN/                          English version
    ├── index/
    │   ├── index.html                          Web interface source (readable version)
    │   ├── generate_page.mjs                   Puts index.html into page_web.h
    │   └── old_2026.12.30-1/                   Previous web page
    ├── usb_install/                            Last installation by cable, with copy of the data
    ├── EN_esp32_ballon_ecojoko/
    │   ├── EN_esp32_ballon_ecojoko.ino
    │   ├── page_web.h, partitions.csv, ota_rollback.c
    │   └── tests/
    │       └── index.test.mjs
    ├── C3/
    │   └── watchdog_c3/
    │       └── watchdog_c3.ino
    ├── ESP_Enclosure_Assembly.docx/.pdf
    ├── Getting_Started_Guide_Hot_Water_Tank.docx/.pdf
    ├── Hot_Water_Tank_Technical_Reference.docx/.pdf
    └── Hot_Water_Tank_User_Manual.docx/.pdf
```

---

## Matériel

| Composant | Rôle |
|---|---|
| ESP32 (dual-core classique) | Carte principale : logique de pilotage, serveur web, API Ecojoko/Shelly |
| ESP32-C3 (SuperMini) | Chien de garde indépendant : surveille l'ESP principal, sonne un buzzer passif en cas de panne prolongée |
| Shelly 1PM Gen3 *(remplacé par un module Ogemray 25A, API RPC compatible Shelly)* | Relais de puissance qui commande le chauffe-eau |
| Contacteur jour/nuit | Forcé en position permanente (circuit « Pilote EDF » coupé) ; le relais fait désormais tout le travail |
| Compteur Linky | Fournit les horaires HC/HP (lus via NTP, pas de câblage direct) |
| Ecojoko | Fournit la production solaire en temps réel (API interne, type intégration *Little Monkey*) |
| Buzzer passif + bouton on/off | Sur le C3, pour l'alarme et son acquittement |

Aucune dépendance à Home Assistant ou à un cloud pour le fonctionnement de base : l'ESP32 parle directement à Ecojoko (HTTPS) et au relais (HTTP local).

---

## Logiciel

- **Firmware** : Arduino C++ (`.ino`), stockage **LittleFS** pour les réglages et l'historique ; interface web incluse dans le programme
- **Interface web** : page unique (`index.html`), servie en gzip, avec onglets Accueil / Historique / Prévision / Réglages / Système
- **Modes de fonctionnement** : `auto` (quota, historique), `manual`, `monitor`, **`full`** (mode recommandé par défaut : chauffe dès que c'est rentable en HP, et systématiquement pendant les heures creuses)
- **Prévision** : estimation du besoin et de la production solaire à partir de l'historique appris (sans sonde de température pour l'instant). Quatre états : désactivée, observation, active, et **auto**, qui bascule seule entre observation et active selon un verdict de rentabilité (« Le plan peut-il piloter seul ? »)
- **Arrêt automatique du relais** : chaque ordre d'allumage porte une minuterie décomptée dans le module (`toggle_after`). Si l'ESP32 tombe en panne, le relais s'ouvre seul : 15 min après en chauffe solaire, 10 min après la fin des heures creuses la nuit. Si le module ne gère pas cette minuterie, le journal d'erreurs le signale après 3 allumages
- **Chauffe solaire stabilisée** : allumage avec 200 W de marge, arrêt après 2 min sous le seuil, 5 min de marche minimum (la protection thermique reste prioritaire)
- **Surveillance des connexions du module Shelly** : chaque nuit, l'échauffement dû au courant est comparé à une référence apprise sur 7 mesures ; une hausse signale une borne du module desserrée ou un contact de relais usé (page Système, sans coupure ni buzzer). Un contacteur séparé et ses bornes ne sont pas surveillés : le capteur est dans le module
- **Fichiers protégés** : écriture vérifiée avant remplacement, copie de secours des réglages (`/config.bak`), fichier abîmé mis de côté en `.bad` au lieu d'être écrasé
- **Chien de garde C3** : liaison GPIO (battement de cœur / alarme) + liaison série pour la mise en silence à distance de l'alarme

---

## Démarrage rapide

> [!WARNING]
> Lisez d'abord l'avertissement de sécurité en haut de cette page. Faites la partie basse tension (flashage, Wi-Fi, interface web) avec le relais **déconnecté du secteur**, et faites réaliser ou vérifier le câblage 230 V par un électricien qualifié.

1. ESP32 neuf : téléverser `esp32-ballon-ecojoko.ino` par câble USB depuis l'IDE Arduino, avec **Outils > Partition Scheme > No OTA (2MB APP/2MB SPIFFS)** (le fichier `partitions.csv` du dossier remplace ce schéma tout seul ; ce choix sert seulement à autoriser la taille du programme). Il n'y a plus de fichiers `data/` à envoyer.
   ESP32 déjà installé avec une version antérieure à 2026.12.26-1 : voir « Mises à jour » ci-dessous, **ne pas téléverser directement depuis l'IDE** (réglages et historique seraient perdus).
2. Flasher `watchdog_c3.ino` sur l'ESP32-C3.
3. Se connecter au point d'accès Wi-Fi émis par l'ESP32 et y renseigner les identifiants du Wi-Fi de la maison.
4. Dans l'interface web : renseigner les identifiants Ecojoko, l'IP du relais, les tarifs et les horaires HC/HP.
5. Laisser le mode `full` (mode par défaut conseillé) ; la prévision peut rester en observation tant qu'elle n'est pas jugée concluante, ou être mise en mode `auto`, qui l'active seule quand elle devient rentable.

Pour le détail complet, voir le **Guide de démarrage** (`Guide_de_demarrage_Ballon_eau_chaude.docx` / `.pdf`).

---

## Mises à jour

**Par le Wi-Fi (cas normal)** : page du ballon > Système > « Mise à jour du programme », choisir le fichier `.bin`, « Installer ». Réglages, mots de passe et historique sont conservés. Le nouveau programme est validé après environ une minute de Wi-Fi stable ; sinon l'ancien revient tout seul (10 minutes au plus). Le `.bin` s'obtient dans l'IDE avec **Croquis > Exporter les binaires compilés** (`esp32-ballon-ecojoko.ino.bin`, pas `merged` ni `bootloader`). La mise à jour n'est acceptée que depuis le réseau de la maison, pas depuis le point d'accès de secours ; comme le reste de la page, elle n'a pas de mot de passe.

**Une seule fois, par câble USB** (depuis une version antérieure à 2026.12.26-1) : la mémoire doit être redécoupée. `installation_usb/installer.bat` copie toute la mémoire de l'ESP32 sur le PC, recopie réglages, mots de passe et historique dans le nouveau découpage, contrôle la copie, puis demande confirmation avant d'écrire. Il attend dans `installation_usb/programme/` les fichiers de compilation `bootloader.bin`, `partitions.bin`, `boot_app0.bin` et `ballon.bin`. La sauvegarde créée dans Documents contient les mots de passe en clair : ne pas la partager.

Après une modification de `index/index.html` : `node index/generer_page.mjs`, puis recompiler. Les réglages ont aussi une copie interne (NVS) qui survit à un effacement des fichiers ; seul « Erase All Flash » efface tout.

---

## Documentation

| Document | Contenu |
|---|---|
| `montage_boitier_esp` | Montage physique du boîtier (mono-ESP ou double ESP avec buzzer/bouton) |
| `doc/box/animation_montage/montage_boitier_*` | Animation du montage : une vidéo par boîtier (mono-ESP ou double ESP) et une page 3D interactive (télécharger le `.html`, puis l'ouvrir dans un navigateur) |
| `Guide_de_demarrage_Ballon_eau_chaude` | Installation et mise en route (réseau de secours, mise à jour du programme et de la page, vérification finale) |
| `Manuel_utilisation_Ballon` | Utilisation au quotidien : découvrir le système, l'interface, les réglages, glossaire |
| `Reference_technique_Ballon` | Fonctionnement interne : séquence de démarrage, Wi-Fi, échanges Ecojoko/Shelly, rôle du chien de garde C3, diagnostic et dépannage |

*(Versions anglaises équivalentes dans `hot_water_tank_EN/` : `ESP_Enclosure_Assembly`, `Getting_Started_Guide_Hot_Water_Tank`, `Hot_Water_Tank_User_Manual`, `Hot_Water_Tank_Technical_Reference`.)*

---

## État actuel

- Résilience réseau (reprise Ecojoko/Shelly après coupure), redémarrage auto si Ecojoko reste en échec
- Historique détaillé + récap mensuel/annuel, export/import (CSV/JSON)
- Suivi « prévu vs réel » du solaire et du besoin (mode shadow)
- Verdict « Le plan peut-il piloter seul ? » (rentabilité de la prévision) et mode Auto qui bascule seul entre observation et actif, avec journal des bascules
- Interface web entièrement remaniée (thème sombre, responsive mobile/PC)
- Chien de garde C3 opérationnel (alarme, plage de silence programmable, mise en silence à distance)

Travaux en cours / pistes : passage éventuel à `ESPAsyncWebServer`, séparation de `index.html` en HTML/CSS/JS, protection thermique avancée du relais.

---

## Avertissement

Ce projet est partagé à titre éducatif et personnel, **sans aucune garantie**. Il implique une tension secteur et une forte puissance ; vous êtes seul responsable de son installation, du respect de la réglementation électrique locale et de son utilisation en sécurité.
