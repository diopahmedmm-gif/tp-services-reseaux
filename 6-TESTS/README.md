# 6. Plan de tests, explication des fichiers et script client

Ce dossier réunit trois choses pour les cinq services (SSH, VNC / noVNC, RDP, DHCP Kea, DNS BIND9) :

| Fichier | Contenu |
|---|---|
| [Plan_de_tests_services.pdf](Plan_de_tests_services.pdf) | la liste de **tous les tests** de chaque service, avec pour chacun la machine où le taper (**S** serveur, **C** client, **PC** Windows), le déroulé d'une séance (« qui tape quoi, dans quel ordre ») et le code du script en annexe |
| [Explication_des_fichiers.pdf](Explication_des_fichiers.pdf) | l'**explication de chaque fichier** de chaque service : fichiers du dépôt, configurations ligne par ligne, fichiers du système créés pendant les TP |
| [tests_client_ubuntu.sh](tests_client_ubuntu.sh) | le **script** à installer sur la machine cliente Ubuntu d'Abdoulaye ; la machine d'Ahmed joue le rôle de serveur |

## Le script en deux commandes

Sur la machine **cliente** (celle d'Abdoulaye), dans le dossier du script :

```bash
chmod +x tests_client_ubuntu.sh
./tests_client_ubuntu.sh --aide                       # toutes les options
./tests_client_ubuntu.sh -s IP_DU_SERVEUR -u COMPTE   # tous les groupes de tests
```

Options utiles : `-t ssh,dns` (choisir les groupes parmi `ssh,vnc,rdp,dns,dhcp`), `-k FICHIER` (clé SSH), `--rdp-hote IP` (le PC Windows),
`--installer` (installe les outils manquants avec `apt`). Les secrets ne se donnent **jamais** en option : la clé TSIG passe par `TSIG_KEY_FILE=fichier`
(ou `TSIG_SECRET`), le mot de passe SQL par `DB_USER` et `DB_PASS`.

Le script ne modifie rien sur le serveur, n'écrit aucun secret dans son journal (`~/tests_services_DATE.log`) et rend le code de sortie 1 s'il y a au moins un échec.
Les tests DNS et DHCP exigent que le client soit sur le réseau du laboratoire (192.168.10.0/24) ; le PDF explique les trois situations possibles.

## Ce qui a été vérifié

- Syntaxe (`bash -n`), fichier en ASCII avec fins de ligne Unix.
- Exécution complète (43 tests, 0 échec) sur un **laboratoire de test** de quatre conteneurs Docker Ubuntu 24.04 qui reproduit ns1, ns2, Kea et un client, avec
  les fichiers BIND et Kea de ce dépôt et de vrais `sshd`, Apache, MariaDB, websockify et xrdp.
- Cas d'échec provoqués (ns2 arrêté, compte SSH inexistant, aucun serveur RDP) : bien détectés, code de sortie 1.

**Limites.** Le script n'a pas été exécuté sur les vraies machines virtuelles de ces TP. Le serveur VNC du laboratoire de test est simulé (bannière RFB), et le sondage RDP
a été vérifié contre `xrdp`, pas contre le serveur RDP de VirtualBox. Les tests marqués « manuel » dans le PDF (pare-feu `ufw`, journaux, réservation par adresse MAC,
cycle DORA, sessions graphiques) ne sont pas automatisés.
