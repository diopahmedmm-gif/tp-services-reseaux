# TP : Serveur DHCP Kea (réservation par MAC, DORA, backend MySQL, API REST)

DGI / ESP - Année académique 2026-2027 - L3 GLSI - Services Réseaux Avancés - Enseignant : Dr GUEYE

**Ahmed Mouhamed Moustapha Diop** et **Abdoulaye Diémè** (travail en binôme)

---

## 1. Énoncé

1. Installer `kea-dhcp4-server` et configurer un subnet avec pool d'adresses et une réservation par adresse MAC.
2. Valider la syntaxe (`kea-dhcp4 -t`) puis redémarrer le service.
3. Depuis un poste client, provoquer une demande d'adresse et observer le cycle DORA avec Wireshark (filtre `bootp`).
4. Vérifier que le poste dont le MAC est réservé reçoit systématiquement l'adresse fixée.
5. Basculer le backend vers MySQL (`kea-admin db-init`) et interroger les baux actifs via l'API REST (`lease4-get-all`).

## 2. Environnement

| Élément | Valeur |
|---|---|
| Serveur DHCP | VM Ubuntu 26.04.1 LTS (VirtualBox), Kea 3.0.3, MariaDB 11.8.6 |
| Client DHCP | VM Debian 13 (hôte `dieme`) |
| Réseau du TP | Réseau interne VirtualBox `dhcpnet` (carte 2 des deux VM), isolé du réseau de la maison |
| Interface serveur | `enp0s8`, IP fixe `192.168.10.1/24` |
| Interface client | `enp0s8`, MAC `08:00:27:15:7d:cc` |
| Outil de capture | `tshark` 4.6.4 (version en ligne de commande de Wireshark) sur le serveur |

**Pourquoi un réseau interne.** Le réseau local réel a déjà un serveur DHCP (la box). Un second serveur DHCP sur ce réseau perturberait les autres appareils. Nous avons donc ajouté à chaque VM une carte réseau 2 en « réseau interne » (`dhcpnet`) : seul le client de test y est connecté. Les cartes en pont d'origine n'ont pas été modifiées.

```bash
VBoxManage modifyvm "Ubuntu 26.04" --nic2 intnet --intnet2 dhcpnet --nicpromisc2 allow-all
VBoxManage modifyvm "Debian 13"    --nic2 intnet --intnet2 dhcpnet --nicpromisc2 allow-all
```

Sur le serveur, l'interface reçoit son adresse fixe (NetworkManager) :

```bash
sudo nmcli con mod "Connexion filaire 1" connection.id dhcpnet \
  ipv4.method manual ipv4.addresses 192.168.10.1/24 ipv6.method disabled
sudo nmcli con up dhcpnet
```

## 3. Étape 1 : installation, subnet, pool et réservation

```bash
sudo apt install kea-dhcp4-server kea-admin kea-ctrl-agent mariadb-server tshark
```

Fichier `/etc/kea/kea-dhcp4.conf` (backend `memfile` pour cette étape ; fichier complet dans `config/kea-dhcp4_etape1_memfile.conf`) :

```json
{
  "Dhcp4": {
    "interfaces-config": { "interfaces": [ "enp0s8" ] },
    "control-socket": { "socket-type": "unix", "socket-name": "/run/kea/kea4-ctrl-socket" },
    "lease-database": { "type": "memfile", "persist": true, "name": "/var/lib/kea/kea-leases4.csv" },
    "valid-lifetime": 3600, "renew-timer": 900, "rebind-timer": 1800,
    "authoritative": true,
    "subnet4": [
      {
        "id": 1,
        "subnet": "192.168.10.0/24",
        "pools": [ { "pool": "192.168.10.100 - 192.168.10.200" } ],
        "option-data": [
          { "name": "routers", "data": "192.168.10.1" },
          { "name": "domain-name-servers", "data": "1.1.1.1, 8.8.8.8" },
          { "name": "domain-name", "data": "glsi.local" }
        ],
        "reservations": [
          { "hw-address": "08:00:27:15:7d:cc", "ip-address": "192.168.10.50", "hostname": "poste-reserve" }
        ]
      }
    ]
  }
}
```

- **Subnet** `192.168.10.0/24`, **pool** `192.168.10.100` à `192.168.10.200`.
- **Réservation** : le MAC `08:00:27:15:7d:cc` reçoit toujours `192.168.10.50`. Cette adresse est **hors du pool**, ce qui est la pratique recommandée : une adresse réservée en dehors du pool ne peut jamais être donnée à un autre poste.

## 4. Étape 2 : validation de la syntaxe et redémarrage

```bash
sudo chown root:_kea /etc/kea/kea-dhcp4.conf && sudo chmod 640 /etc/kea/kea-dhcp4.conf
sudo -u _kea kea-dhcp4 -t /etc/kea/kea-dhcp4.conf      # code de retour 0 = configuration valide
sudo systemctl restart kea-dhcp4-server
systemctl is-active kea-dhcp4-server                   # active
sudo ss -lunp | grep ':67 '
```

Résultat : `test rc=0`, service `active`, et Kea écoute sur `192.168.10.1:67` (UDP) :

```
UNCONN 0 0 192.168.10.1:67 0.0.0.0:* users:(("kea-dhcp4",pid=8635,fd=14))
```

**Remarque.** Le test doit se lancer avec `sudo -u _kea` : `/etc/kea` n'est lisible que par le groupe `_kea`, et un test lancé en `root` répond « Unable to open file ».

## 5. Étape 3 : cycle DORA observé (filtre `bootp`)

Capture sur le serveur, pendant que le client redemande une adresse :

```bash
sudo tshark -i enp0s8 -f "udp port 67 or udp port 68" -w dora.pcap
sudo tshark -r dora.pcap -Y bootp
```

Côté client, la demande est provoquée en déconnectant puis reconnectant l'interface :

```bash
sudo nmcli dev disconnect enp0s8
sudo nmcli con up "Wired connection 1" ifname enp0s8
```

Capture obtenue avec le backend MySQL (fichier `captures/dora_mysql.pcap`, à ouvrir dans Wireshark avec le filtre `bootp`) :

| N° | Temps (s) | Source | Destination | Type DHCP | Adresse proposée (yiaddr) |
|---|---|---|---|---|---|
| 1 | 0,000 | 0.0.0.0 | 255.255.255.255 | 3 Request | 0.0.0.0 |
| 2 | 0,006 | 192.168.10.1 | 255.255.255.255 | 6 NAK | 0.0.0.0 |
| 3 | 0,008 | 0.0.0.0 | 255.255.255.255 | **1 Discover** | 0.0.0.0 |
| 4 | 0,012 | 192.168.10.1 | 192.168.10.50 | **2 Offer** | **192.168.10.50** |
| 5 | 0,013 | 0.0.0.0 | 255.255.255.255 | **3 Request** | 0.0.0.0 |
| 6 | 0,033 | 192.168.10.1 | 192.168.10.50 | **5 ACK** | **192.168.10.50** |

- Les paquets 3 à 6 forment le cycle **DORA** : **D**iscover, **O**ffer, **R**equest, **A**cknowledge.
- Les paquets 1 et 2 s'expliquent ainsi : le client, qui se souvenait de son ancienne adresse, la redemande directement (Request). Le serveur, dont la base venait d'être changée et ne contenait plus ce bail, répond NAK. Le client repart alors de zéro avec un Discover. Ce comportement est normal.

Contenu de l'Offer (paquet 4), relevé avec `tshark -V` :

```
Message type: Boot Reply (2)
Your (client) IP address: 192.168.10.50
Client MAC address: 08:00:27:15:7d:cc
Option (1)  Subnet Mask: 255.255.255.0
Option (3)  Router: 192.168.10.1
Option (6)  Domain Name Server: 1.1.1.1, 8.8.8.8
Option (12) Host Name: poste-reserve
Option (15) Domain Name: glsi.local
Option (51) IP Address Lease Time: 1 hour (3600)
Option (54) DHCP Server Identifier: 192.168.10.1
Option (58) Renewal Time Value: 15 minutes (900)
Option (59) Rebinding Time Value: 30 minutes (1800)
```

On retrouve les paramètres de la configuration : masque, passerelle, DNS, domaine, durées de bail (3600 s), T1 = 900 s et T2 = 1800 s.

**Limite.** Nous avons utilisé `tshark`, le moteur en ligne de commande de Wireshark, car les VM tournent sans interface graphique. Les fichiers `.pcap` s'ouvrent dans Wireshark avec le même filtre `bootp`.

## 6. Étape 4 : la réservation est systématiquement respectée

Le client a été reconnecté trois fois de suite (capture `captures/dora_reservation_et_pool.pcap`) :

```
reserve-cycle 1 : enp0s8  UP  192.168.10.50/24
reserve-cycle 2 : enp0s8  UP  192.168.10.50/24
reserve-cycle 3 : enp0s8  UP  192.168.10.50/24
```

Les paquets correspondants montrent trois fois le même échange (Request puis ACK pour `192.168.10.50`) :

```
1   0.000  0.0.0.0       -> 255.255.255.255  3 Request  08:00:27:15:7d:cc
2   0.001  192.168.10.1  -> 192.168.10.50    5 ACK      yiaddr 192.168.10.50
3   7.377  0.0.0.0       -> 255.255.255.255  3 Request  08:00:27:15:7d:cc
4   7.377  192.168.10.1  -> 192.168.10.50    5 ACK      yiaddr 192.168.10.50
5  14.765  0.0.0.0       -> 255.255.255.255  3 Request  08:00:27:15:7d:cc
6  14.766  192.168.10.1  -> 192.168.10.50    5 ACK      yiaddr 192.168.10.50
```

**Contre-épreuve avec un MAC non réservé.** Nous avons changé temporairement l'adresse MAC de l'interface du client en `08:00:27:aa:bb:cc`. Le serveur lui propose des adresses **du pool** et jamais `192.168.10.50` :

```
9   24.19  Discover  08:00:27:aa:bb:cc
10  24.19  Offer     192.168.10.100
11  27.03  Discover  08:00:27:aa:bb:cc
12  27.03  Offer     192.168.10.101
...
```

**Limite à connaître.** Pour ce MAC non réservé, le client NetworkManager n'a pas terminé la configuration (message « la configuration IP n'a pas pu être réservée ») : il n'a pas envoyé de Request après les Offer, et le serveur a donc proposé une nouvelle adresse du pool à chaque Discover (.100, .101, .102...). La preuve porte sur les **offres** du serveur, pas sur un bail complet. La cause n'est pas élucidée (le client NetworkManager n'a pas donné suite aux Offer, alors que le MAC réservé obtient son bail normalement). L'adresse MAC d'origine a ensuite été rétablie : `08:00:27:15:7d:cc`, de nouveau `192.168.10.50` (paquets 25 et 26 de la capture).

## 7. Étape 5 : backend MySQL et API REST

### 7.1 Base de données

La base `kea` et son utilisateur existent (voir les commandes ci-dessous) ; le schéma est créé par `kea-admin db-init` :

```bash
sudo mysql
```

```sql
CREATE DATABASE kea;
CREATE USER 'kea'@'localhost' IDENTIFIED BY 'passe123';
GRANT ALL ON kea.* TO 'kea'@'localhost';
FLUSH PRIVILEGES;
```

```bash
sudo kea-admin db-init mysql -u kea -p passe123 -n kea
sudo kea-admin db-version mysql -u kea -p passe123 -n kea      # 30.0
```

(`passe123` est un mot de passe de laboratoire : à ne pas réutiliser en production.)

### 7.2 Configuration de Kea (fichier `config/kea-dhcp4_etape5_mysql.conf`)

Différences avec l'étape 1 :

```json
"hooks-libraries": [
  { "library": "/usr/lib/x86_64-linux-gnu/kea/hooks/libdhcp_mysql.so" },
  { "library": "/usr/lib/x86_64-linux-gnu/kea/hooks/libdhcp_lease_cmds.so" }
],
"lease-database": {
  "type": "mysql", "name": "kea", "user": "kea", "password": "passe123",
  "host": "127.0.0.1", "port": 3306
},
```

Trois points propres à Kea 3.0 sur Ubuntu :

- Le backend MySQL est un **module** (`libdhcp_mysql.so`) à déclarer dans `hooks-libraries`, sans quoi : `unknown database type: mysql`.
- `libdhcp_lease_cmds.so` fournit les commandes `lease4-get-all` et autres commandes de gestion des baux.
- `"host": "127.0.0.1"` et non `localhost` : avec `localhost`, le client MySQL passe par le socket Unix `/run/mysqld/mysqld.sock`, que le profil AppArmor de `kea-dhcp4` refuse (erreur 13). La connexion TCP fonctionne.

### 7.3 API REST (Kea Control Agent)

L'agent `kea-ctrl-agent` écoute sur `127.0.0.1:8000` et relaie les commandes au socket de `kea-dhcp4`. Il exige un utilisateur et un mot de passe ; le fichier du mot de passe doit être non vide, sinon le service est ignoré (`ConditionFileNotEmpty`) :

```bash
printf "%s" "<mot_de_passe_api>" | sudo tee /etc/kea/kea-api-password >/dev/null
sudo chown root:_kea /etc/kea/kea-api-password && sudo chmod 640 /etc/kea/kea-api-password
sudo systemctl restart kea-dhcp4-server kea-ctrl-agent
```

Interrogation des baux actifs :

```bash
curl -s -X POST -H "Content-Type: application/json" -u kea-api:<mot_de_passe_api> \
  -d '{"command":"lease4-get-all","service":["dhcp4"]}' http://127.0.0.1:8000/ | jq .
```

Résultat (après le cycle DORA du paragraphe 5) :

```json
[
  {
    "arguments": {
      "leases": [
        {
          "client-id": "01:08:00:27:15:7d:cc",
          "hostname": "poste-reserve",
          "hw-address": "08:00:27:15:7d:cc",
          "ip-address": "192.168.10.50",
          "state": 0,
          "subnet-id": 1,
          "valid-lft": 3600
        }
      ]
    },
    "result": 0,
    "text": "1 IPv4 lease(s) found."
  }
]
```

Avant le premier échange avec le client, la même commande répondait `"result": 3, "text": "0 IPv4 lease(s) found."` : le code 3 signifie « aucun résultat », pas une erreur. Sans identifiants, le serveur répond `HTTP 400` (authentification exigée).

Le bail est bien stocké **dans MariaDB** (vérification par SQL) :

```bash
sudo mysql kea -e "SELECT INET_NTOA(address) AS ip, HEX(hwaddr) AS mac, hostname, state, expire FROM lease4;"
```

```
ip              mac           hostname        state  expire
192.168.10.50   080027157DCC  poste-reserve   0      2026-12-03 14:32:29
```

## 8. Conclusion

Les cinq étapes sont réalisées sur les deux VM : subnet, pool et réservation par MAC ; configuration validée par `kea-dhcp4 -t` ; cycle DORA capturé (Discover, Offer, Request, ACK) ; réservation `192.168.10.50` obtenue à chaque reconnexion ; passage au backend MySQL et baux lus par l'API REST (`lease4-get-all`). Points à retenir : le MAC non réservé n'a été vérifié qu'au niveau des offres du serveur ; la capture a été faite avec `tshark` (Wireshark sans interface graphique) ; le mot de passe de la base (`passe123`) est un mot de passe de laboratoire.

## 9. Fichiers du dépôt

- `config/kea-dhcp4_etape1_memfile.conf` : configuration de l'étape 1.
- `config/kea-dhcp4_etape5_mysql.conf` : configuration finale (MySQL + lease_cmds).
- `captures/dora_reservation_et_pool.pcap` : réservation (3 cycles) et MAC non réservé.
- `captures/dora_mysql.pcap` : cycle DORA complet avec le backend MySQL.
