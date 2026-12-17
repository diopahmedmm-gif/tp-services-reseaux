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
- **Sur les vraies VM (17 décembre)**, avec la VM Debian comme client et la VM Ubuntu comme serveur : 39 OK, 1 ÉCHEC, 1 ATTENTION, 2 IGNORÉS. Les services testés étaient les vrais : BIND (ns1, ns2, clé TSIG), Kea, SSH, Apache, MariaDB, TigerVNC et noVNC, et le serveur RDP de VirtualBox (activé quelques minutes seulement).
  Le tunnel SSH vers VNC donne 6 OK sur 6 quand la VM Debian est prise comme serveur.
- **Un vrai constat** : le test SSH-11 échoue, car MariaDB écoute sur `0.0.0.0` sur le serveur (`bind-address` dans `/etc/mysql/mariadb.conf.d/50-server.cnf`), alors que le rapport du TP SSH écrit qu'elle n'écoute que sur `127.0.0.1`. Correction : `bind-address = 127.0.0.1` puis `sudo systemctl restart mariadb`.
- Pannes provoquées sur un laboratoire de test Docker (ns2 arrêté, compte SSH inexistant, aucun serveur RDP) : bien détectées, code de sortie 1. Trois défauts du script ont été trouvés et corrigés pendant les essais (laboratoire et vraies VM).

**Limites.** Aucune machine Ubuntu cliente n'était disponible : c'est la VM Debian qui a joué le client. Non vérifiés : la requête SQL SSH-10b (il faut `DB_USER` et `DB_PASS`), DNS-17 avec un client réglé par le DHCP du lab, le passage de `sudo` avec saisie du mot de passe, et les tests marqués « manuel » dans le PDF (pare-feu `ufw`, journaux, réservation par adresse MAC, cycle DORA, sessions graphiques), qui ne sont pas automatisés.
