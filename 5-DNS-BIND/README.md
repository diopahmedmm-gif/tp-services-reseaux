# TP : DNS avec BIND9 (cache, zones, Kea, secondaire, TSIG)

DGI / ESP - Année académique 2026-2027 - L3 GLSI - Services Réseaux Avancés

**Ahmed Mouhamed Moustapha Diop** (binôme : Abdoulaye Diémè)

Groupe retenu : **10**, donc domaine `groupe10.lab` et réseau `192.168.10.0/24`.

---

## 1. Énoncé et environnement

Machines demandées : `ns1` (.10, primaire), `ns2` (.11, secondaire), `dhcp` (.5, Kea), `srv-web` (.20, SSH + noVNC), `client1` (DHCP). Les six parties du TP : cache récursif, zone directe, zone inverse, intégration Kea, serveur secondaire, sécurisation.

**Deux machines virtuelles seulement.** Les cinq machines de l'énoncé ont été simulées avec deux VM VirtualBox reliées par un réseau interne (`dhcpnet`), donc plusieurs « machines » partagent une VM :

| Machine du TP | Adresse | Où elle tourne |
|---|---|---|
| `dhcp` (Kea) | 192.168.10.5 | VM Ubuntu 26.04, pont `br-lab` |
| `ns1` (BIND primaire) | 192.168.10.10 | VM Ubuntu 26.04, même pont (2ᵉ adresse) |
| `client1` | 192.168.10.30 (DHCP) | **namespace réseau** `client1` sur la VM Ubuntu, relié au pont par une paire `veth`, MAC `02:00:00:10:00:30` |
| `ns2` (BIND secondaire) | 192.168.10.11 | VM Debian 13, carte interne `enp0s8` |
| `srv-web` (SSH, noVNC) | 192.168.10.20 | VM Debian 13, 2ᵉ adresse de la même carte |

Conséquences à connaître :

- `client1` est un vrai poste du point de vue du réseau (sa propre pile IP, sa MAC, son DHCP, son `resolv.conf`), mais il tourne sur la même VM que `ns1` et `dhcp`. Son trafic passe par le pont.
- `ns1` et `dhcp` partagent une VM : le serveur DHCP répond avec l'identifiant `192.168.10.5`, BIND écoute sur `192.168.10.10`.
- `srv-web` offre le SSH et le noVNC déjà installés lors du TP VNC (service `novnc` sur le port 6080, VNC sur 5902).
- Le namespace `client1` ne survit pas à un redémarrage : `scripts/creer_client1.sh` le recrée (le script a été rejoué tel quel le 15 décembre, après un redémarrage de la VM : il a recréé `client1` et son bail DHCP).

Mise en place du réseau sur Ubuntu : la carte `enp0s8` est devenue port d'un pont `br-lab` qui porte les adresses.

```bash
sudo nmcli con add type bridge ifname br-lab con-name br-lab bridge.stp no \
     ipv4.method manual ipv4.addresses 192.168.10.5/24,192.168.10.10/24 ipv6.method disabled
sudo nmcli con mod dhcpnet ipv4.method disabled ipv4.addresses "" ipv6.method disabled
sudo nmcli con mod dhcpnet connection.master br-lab connection.slave-type bridge
sudo nmcli con up br-lab && sudo nmcli con up dhcpnet
```

Sur Debian, la carte interne reçoit deux adresses fixes :

```bash
sudo nmcli con mod "Wired connection 1" ipv4.method manual \
     ipv4.addresses 192.168.10.11/24,192.168.10.20/24 ipv6.method disabled
sudo nmcli con up "Wired connection 1"
```

Les anciens fichiers de configuration ont été sauvegardés avant modification (`/root/bind.avant-tp-groupe10` sur les deux VM, `kea-dhcp4.conf.avant-groupe10` pour Kea).

> **À propos des captures.** Les images du dossier `captures/` sont de **vraies captures de l'écran de la VM Ubuntu** (`VBoxManage controlvm ... screenshotpng`), recadrées sur la fenêtre du terminal. Les commandes y ont été tapées dans le terminal de la VM, et les résultats sont ceux qu'elles ont produits. Elles ont été **refaites le 15 décembre** : les serials (`20261215xx`), les heures et certaines durées diffèrent donc des sorties du 10 décembre citées dans le texte, le comportement restant le même. Les commandes du poste `client1` sont préfixées par `sudo ip netns exec client1` (elles s'exécutent dans son namespace sur la VM Ubuntu) ; pour ns2, les commandes passent par `ssh ... diopa@192.168.10.11`. Les secrets ne sont jamais affichés (la clé TSIG est masquée par `sed`, le secret passe par une variable shell). Deux captures reproduisent volontairement un état précédent : la figure 7 met `notify-source` en commentaire pour refaire apparaître l'échec du premier essai, et la figure 14 met `version` en commentaire le temps de montrer la version visible.

## 2. Cache récursif sur ns1

BIND9 était déjà installé (`sudo apt install bind9 bind9-utils bind9-dnsutils`). Configuration : récursion et requêtes limitées à une ACL `lan`, avec redirecteurs (fichier `config/ns1/named.conf.options`) :

```
acl "lan" { 127.0.0.1; 192.168.10.0/24; };

options {
    directory "/var/cache/bind";
    listen-on { 127.0.0.1; 192.168.10.10; };
    listen-on-v6 { none; };

    recursion yes;
    allow-recursion { lan; };
    allow-query { lan; };
    allow-query-cache { lan; };
    forwarders { 1.1.1.1; 8.8.8.8; };
    forward only;
    dnssec-validation auto;
    ...
};
```

Le même `dig` lancé deux fois depuis `client1` :

```
--- essai 1
www.wikipedia.org.	6270	IN	CNAME	dyna.wikimedia.org.
;; Query time: 396 msec
;; SERVER: 192.168.10.10#53(192.168.10.10) (UDP)
--- essai 2
www.wikipedia.org.	6270	IN	CNAME	dyna.wikimedia.org.
;; Query time: 1 msec
;; SERVER: 192.168.10.10#53(192.168.10.10) (UDP)
```

![Figure 1](captures/01_cache_dig_deux_fois.png)

*Figure 1 : le même `dig` lancé deux fois depuis client1 (396 ms puis 1 ms).*

**Lecture :** 396 ms la première fois (ns1 interroge les redirecteurs sur Internet), 1 ms la seconde (la réponse vient du cache de ns1). Le cache fait gagner environ un facteur 400 sur cette requête. Sur la capture (figure 1), refaite le 15 décembre avec le réseau des VM en NAT, les durées sont de 1444 ms puis 4 ms : les valeurs changent, le principe reste le même.

## 3. Zone directe `groupe10.lab`

Déclaration (`named.conf.local`) puis fichier `/etc/bind/zones/db.groupe10.lab` (version finale dans `config/ns1/`) :

```
zone "groupe10.lab" {
    type primary;
    file "/etc/bind/zones/db.groupe10.lab";
};
```

```
$TTL 3600
@       IN  SOA ns1.groupe10.lab. admin.groupe10.lab. (
                2026121001  ; serial (AAAAMMJJNN)
                3600        ; refresh
                900         ; retry
                604800      ; expire
                3600 )      ; negative cache TTL

@       IN  NS  ns1.groupe10.lab.
@       IN  NS  ns2.groupe10.lab.
@       IN  MX  10 srv-web.groupe10.lab.
@       IN  TXT "v=spf1 mx -all"

ns1     IN  A   192.168.10.10
ns2     IN  A   192.168.10.11
dhcp    IN  A   192.168.10.5
srv-web IN  A   192.168.10.20
client1 IN  A   192.168.10.30

ssh     IN  CNAME srv-web
novnc   IN  CNAME srv-web
```

Choix : le MX pointe vers `srv-web` (l'énoncé ne définit pas de machine de messagerie, et un MX ne peut pas pointer vers un CNAME). `client1` a un enregistrement A parce que son adresse est **réservée** dans Kea (voir partie 5).

Validation et tests (depuis `client1`) :

```
$ sudo named-checkzone groupe10.lab /etc/bind/zones/db.groupe10.lab
zone groupe10.lab/IN: loaded serial 2026121001
OK

$ dig groupe10.lab SOA +short
ns1.groupe10.lab. admin.groupe10.lab. 2026121001 3600 900 604800 3600
$ dig groupe10.lab NS +short            ->  ns1.groupe10.lab.  ns2.groupe10.lab.
$ dig groupe10.lab MX +short            ->  10 srv-web.groupe10.lab.
$ dig groupe10.lab TXT +short           ->  "v=spf1 mx -all"
$ dig ns1.groupe10.lab A +short         ->  192.168.10.10
$ dig ns2.groupe10.lab A +short         ->  192.168.10.11
$ dig dhcp.groupe10.lab A +short        ->  192.168.10.5
$ dig srv-web.groupe10.lab A +short     ->  192.168.10.20
$ dig client1.groupe10.lab A +short     ->  192.168.10.30
$ dig ssh.groupe10.lab +short           ->  srv-web.groupe10.lab. / 192.168.10.20
$ dig novnc.groupe10.lab +short         ->  srv-web.groupe10.lab. / 192.168.10.20
```

![Figure 2](captures/02_named_checkzone.png)

*Figure 2 : validation des deux zones avec `named-checkzone`.*

![Figure 3](captures/03_dig_zone_directe.png)

*Figure 3 : tests `dig` de la zone directe depuis client1 (SOA, NS, MX, TXT, A, CNAME).*

**Connexion par nom** (depuis `client1`) : SSH vers `ssh.groupe10.lab` (clé temporaire dédiée au test, supprimée ensuite), et noVNC vers `novnc.groupe10.lab` :

```
$ ssh diopa@ssh.groupe10.lab 'echo "connecte a $(hostname) ; adresses : $(hostname -I)"; echo "client vu par le serveur : ${SSH_CLIENT%% *}"'
connecte a dieme ; adresses : 192.168.2.115 192.168.10.11 192.168.10.20 ...
client vu par le serveur : 192.168.10.30

$ curl -sI http://novnc.groupe10.lab:6080/vnc.html
HTTP/1.1 200 OK
Server: WebSockify Python/3.13.5

$ (bannière VNC sur novnc.groupe10.lab:5902)
RFB 003.008
```

![Figure 4](captures/04_ssh_novnc_par_nom.png)

*Figure 4 : connexion SSH par nom, page noVNC servie (HTTP 200) et bannière VNC. Les adresses de `dieme` incluent `10.0.2.15` : ce jour-là, la carte « Internet » des VM était en NAT.*

Le nom `ssh.groupe10.lab` est bien résolu via le CNAME, et le serveur voit la connexion venir de `192.168.10.30` (client1). Pour noVNC, nous avons vérifié que la page est servie (HTTP 200) et que le serveur VNC répond (bannière RFB) : nous n'avons pas ouvert de session graphique dans un navigateur.

## 4. Zone inverse

```
zone "10.168.192.in-addr.arpa" {
    type primary;
    file "/etc/bind/zones/db.192.168.10";
};
```

```
@       IN  NS  ns1.groupe10.lab.
@       IN  NS  ns2.groupe10.lab.
5       IN  PTR dhcp.groupe10.lab.
10      IN  PTR ns1.groupe10.lab.
11      IN  PTR ns2.groupe10.lab.
20      IN  PTR srv-web.groupe10.lab.
```

(avec le même SOA que la zone directe.) Les PTR concernent les **machines fixes** ; `client1`, obtenu par DHCP, n'en a pas.

```
$ sudo named-checkzone 10.168.192.in-addr.arpa /etc/bind/zones/db.192.168.10
zone 10.168.192.in-addr.arpa/IN: loaded serial 2026121001
OK
$ dig -x 192.168.10.5  +short   ->  dhcp.groupe10.lab.
$ dig -x 192.168.10.10 +short   ->  ns1.groupe10.lab.
$ dig -x 192.168.10.11 +short   ->  ns2.groupe10.lab.
$ dig -x 192.168.10.20 +short   ->  srv-web.groupe10.lab.
```

![Figure 5](captures/05_zone_inverse_dig_x.png)

*Figure 5 : résolution inverse (`dig -x`) des machines fixes.*

## 5. Intégration avec Kea

Kea (voir le TP DHCP) écoute maintenant sur le pont `br-lab`. Dans le sous-réseau `192.168.10.0/24`, les options suivantes sont distribuées (fichier `config/kea/kea-dhcp4.conf`) :

```json
"option-data": [
  { "name": "domain-name-servers", "data": "192.168.10.10, 192.168.10.11" },
  { "name": "domain-name",         "data": "groupe10.lab" },
  { "name": "domain-search",       "data": "groupe10.lab" }
],
"reservations": [
  { "hw-address": "02:00:00:10:00:30", "ip-address": "192.168.10.30", "hostname": "client1" }
]
```

L'option `domain-search` (option 119) permet de résoudre les noms courts. La réservation donne toujours `192.168.10.30` à `client1`, ce qui justifie son enregistrement A.

Ce que `client1` a reçu (options du bail, relevées avec `dhcpcd -U`) :

```
ip_address=192.168.10.30
domain_name_servers=192.168.10.10 192.168.10.11
domain_name=groupe10.lab
domain_search=groupe10.lab
dhcp_lease_time=3600
dhcp_server_identifier=192.168.10.5
```

Et son `resolv.conf`, écrit à partir de ces valeurs :

```
search groupe10.lab
nameserver 192.168.10.10
nameserver 192.168.10.11
```

Test du nom court :

```
$ getent hosts srv-web
192.168.10.20   srv-web.groupe10.lab
$ ping -c2 srv-web
PING srv-web.groupe10.lab (192.168.10.20) 56(84) bytes of data.
64 bytes from srv-web.groupe10.lab (192.168.10.20): icmp_seq=1 ttl=64 time=1.91 ms
64 bytes from srv-web.groupe10.lab (192.168.10.20): icmp_seq=2 ttl=64 time=0.635 ms
2 packets transmitted, 2 received, 0% packet loss
```

![Figure 6](captures/06_kea_client1_dns_dhcp.png)

*Figure 6 : options DNS reçues par client1, `resolv.conf`, nom court et `ping srv-web`.*

Le bail est bien enregistré par Kea (API `lease4-get-all`) : `192.168.10.30`, MAC `02:00:00:10:00:30`, nom d'hôte `client1`.

**Deux points pratiques.**

- Le client DHCP habituel `dhclient` est confiné par AppArmor (il ne peut pas écrire ses fichiers de bail ni lancer un script personnalisé) et son script de configuration DNS dépend de `systemd-resolved`, absent du namespace. Nous avons donc utilisé `dhcpcd`, qui obtient l'adresse et les options normalement, et le `resolv.conf` du namespace (`/etc/netns/client1/resolv.conf`) a été écrit **à la main avec les valeurs reçues par DHCP**. Il n'a donc pas été écrit automatiquement par le client.
- Au démarrage de la VM, Kea échouait parfois parce que MariaDB n'était pas encore prête. Un fichier `kea-dhcp4-server.service.d/mariadb.conf` (`After=` et `Requires=mariadb.service`) règle l'ordre de démarrage. Le 15 décembre, la VM Ubuntu a redémarré : Kea, MariaDB, BIND et `ufw` étaient actifs sans intervention.

## 6. Serveur secondaire ns2

**ns1** autorise le transfert vers ns2 et le prévient des modifications (`named.conf.local`, par zone) :

```
notify yes;
also-notify { 192.168.10.11; };
allow-transfer { 192.168.10.11; };
```

**ns2** (Debian, `config/ns2/`) est secondaire, sans récursion :

```
zone "groupe10.lab" {
    type secondary;
    primaries { 192.168.10.10; };
    file "/var/cache/bind/db.groupe10.lab";
};
```

Après démarrage, ns2 a récupéré les deux zones tout seul :

```
zone groupe10.lab/IN: transferred serial 2026121001
Transfer completed: 1 messages, 13 records, 337 bytes
zone 10.168.192.in-addr.arpa/IN: transferred serial 2026121001
Transfer completed: 1 messages, 8 records, 258 bytes
```

### Propagation d'une modification

Sur ns1 : ajout de `test IN A 192.168.10.99` et serial `2026121001` → `2026121002`, puis `rndc reload`. **Problème rencontré** : ns2 n'a pas suivi. Son journal indique :

```
zone groupe10.lab/IN: refused notify from non-primary: 192.168.10.5#44559
```

![Figure 7](captures/07_propagation_notify.png)

*Figure 7 : `notify-source` mis en commentaire pour reproduire l'échec : le notify part, ns2 le refuse (`refused notify from non-primary: 192.168.10.5`) et reste à l'ancien serial.*

Explication : ns1 possède deux adresses sur le pont (.5 et .10) et envoyait ses notifications depuis **.5**, alors que ns2 n'accepte que le primaire **.10**. Correction dans les options de ns1 :

```
notify-source 192.168.10.10;
transfer-source 192.168.10.10;
```

Après `rndc reconfig` et `rndc notify groupe10.lab`, ns2 a bien reçu l'enregistrement (serial `2026121002`, `test.groupe10.lab` = `192.168.10.99`) :

```
zone groupe10.lab/IN: notify from 192.168.10.10#40676: serial 2026121002
zone groupe10.lab/IN: transferred serial 2026121002
Transfer status: success
```

Ensuite, suppression de l'enregistrement `test` et serial `2026121003` : propagation automatique en moins de 4 secondes.

```
192.168.10.10 : serial 2026121003 ; test.groupe10.lab -> []
192.168.10.11 : serial 2026121003 ; test.groupe10.lab -> []
```

![Figure 8](captures/08_propagation_apres_correction.png)

*Figure 8 : `notify-source` remis : ns2 accepte le notify et transfère la zone (avec la clé TSIG, déjà en place à ce stade du TP) ; après suppression du test et nouveau serial, ns1 et ns2 sont synchronisés.*

### Tentative d'AXFR depuis le client

```
$ dig @192.168.10.10 groupe10.lab AXFR
; Transfer failed.
```

Journal de ns1 : `client 192.168.10.30#49380 (groupe10.lab): zone transfer 'groupe10.lab/AXFR/IN' denied`. Seul ns2 (192.168.10.11) est autorisé.

![Figure 9](captures/09_axfr_refuse_depuis_client.png)

*Figure 9 : AXFR depuis client1 refusé par ns1 (journal : `denied`).*

### Arrêt de ns1

```
$ sudo systemctl stop named        # sur ns1
$ dig @192.168.10.10 srv-web.groupe10.lab +time=2 +tries=1
;; no servers could be reached
$ dig @192.168.10.11 srv-web.groupe10.lab +short
192.168.10.20
$ getent hosts srv-web              # depuis client1, resolv.conf = ns1 puis ns2
192.168.10.20   srv-web.groupe10.lab        (real 0m0,008s)
$ ping -c1 ssh.groupe10.lab         -> 64 bytes from 192.168.10.20 ...
$ dig @192.168.10.11 -x 192.168.10.20 +short
srv-web.groupe10.lab.
```

![Figure 10](captures/10_ns1_arrete_resolution_ns2.png)

*Figure 10 : ns1 arrêté : la résolution passe par ns2.*

La résolution continue grâce à ns2 (zone directe, alias CNAME et zone inverse). Le basculement est ici quasi instantané car ns1, arrêté, répond « port inaccessible » : la bibliothèque passe tout de suite au serveur suivant. Si ns1 était coupé du réseau sans répondre, le client attendrait un délai (5 s par défaut) avant d'essayer ns2. ns1 a été relancé après le test.

## 7. Sécurisation

### 7.1 Transfert protégé par clé TSIG

Génération de la clé sur ns1 et copie sur ns2 (droits `root:bind 640`) :

```bash
sudo tsig-keygen -a hmac-sha256 transfer-key | sudo tee /etc/bind/transfer.key
sudo chown root:bind /etc/bind/transfer.key && sudo chmod 640 /etc/bind/transfer.key
```

Le **secret n'est pas publié** : `config/transfer.key.exemple` montre le format.

![Figure 11](captures/11_tsig_cle.png)

*Figure 11 : génération d'une clé (`demo-key`, pour montrer la commande), clé `transfer-key` réellement utilisée et droits du fichier ; le secret est masqué par `sed`.*

Sur ns1, le transfert est limité à ceux qui possèdent la clé :

```
include "/etc/bind/transfer.key";

zone "groupe10.lab" {
    ...
    allow-transfer { key transfer-key; };
};
```

Sur ns2, la clé est déclarée et utilisée pour joindre ns1 :

```
include "/etc/bind/transfer.key";

server 192.168.10.10 { keys { transfer-key; }; };

zone "groupe10.lab" {
    type secondary;
    primaries { 192.168.10.10 key transfer-key; };
    file "/var/cache/bind/db.groupe10.lab";
};
```

Résultats :

```
# sans clé, depuis client1
; Transfer failed.
zone transfer 'groupe10.lab/AXFR/IN' denied

# avec la clé (dig -y hmac-sha256:transfer-key:<secret>)
groupe10.lab.  3600 IN SOA ns1.groupe10.lab. admin.groupe10.lab. 2026121004 3600 900 604800 3600
...  (13 enregistrements : NS, MX, TXT, A, CNAME)
;; XFR size: 13 records (messages 1, bytes 450)
journal : transfer of 'groupe10.lab/IN': AXFR started: TSIG transfer-key (serial 2026121004)
```

![Figure 12](captures/12_tsig_axfr_sans_et_avec_cle.png)

*Figure 12 : AXFR sans clé (refusé) puis avec la clé TSIG (accepté, 13 enregistrements).*

Mise à jour du secondaire avec la clé (serial `2026121004`, journal de ns2) :

```
zone groupe10.lab/IN: notify from 192.168.10.10#53633: serial 2026121004
transfer of 'groupe10.lab/IN' from 192.168.10.10#53: connected using 192.168.10.10#53 TSIG transfer-key
zone groupe10.lab/IN: transferred serial 2026121004: TSIG 'transfer-key'
```

![Figure 13](captures/13_tsig_secondaire_mise_a_jour.png)

*Figure 13 : après un nouveau serial (2026121503 sur la capture), ns2 reçoit le notify et met sa zone à jour avec la clé TSIG.*

Ainsi, le transfert légitime (ns2) fonctionne avec la clé, le transfert sans clé est refusé. Nous avons dû passer la clé à `dig` avec `-y` : l'option `-k` fichier a répondu « permission denied » sur la lecture du fichier, cause non élucidée. Détail : le client dispose donc ici de la clé (c'est le principe : la clé fait office de mot de passe de transfert).

### 7.2 Masquer la version de BIND

Ajout dans les options de ns1 et ns2 : `version "none";`

```
# avant                                    # après
192.168.10.10 : "9.20.24-1ubuntu0.5-Ubuntu"   192.168.10.10 : "none"
192.168.10.11 : "9.20.30-1~deb13u1-Debian"    192.168.10.11 : "none"
```

(requête `dig @serveur version.bind CH TXT +short`.)

![Figure 14](captures/14_version_masquee.png)

*Figure 14 : version de ns1 visible quand `version` est en commentaire, puis `"none"` une fois la directive remise ; ns2 renvoie `"none"`.*

### 7.3 Filtrage du port 53 (TCP et UDP) avec `ufw`

Règle : le LAN (`192.168.10.0/24`) peut interroger le port 53, tout le reste est refusé **et journalisé**. Même configuration sur ns1 et ns2 :

```bash
sudo ufw default allow incoming        # le reste (SSH, noVNC...) n'est pas touché
sudo ufw allow from 192.168.10.0/24 to any port 53 proto udp
sudo ufw allow from 192.168.10.0/24 to any port 53 proto tcp
sudo ufw deny log from any to any port 53 proto udp
sudo ufw deny log from any to any port 53 proto tcp
sudo ufw logging low
sudo ufw --force enable
```

```
[ 1] 53/udp   ALLOW IN    192.168.10.0/24
[ 2] 53/tcp   ALLOW IN    192.168.10.0/24
[ 3] 53/udp   DENY IN     Anywhere (log)
[ 4] 53/tcp   DENY IN     Anywhere (log)
```

(plus les deux lignes IPv6 `DENY`). Le choix `default allow incoming` est volontaire : le TP demande de filtrer le port 53, pas de tout fermer, et cela évite de couper SSH ou noVNC sur des VM partagées. Pour revenir en arrière : `sudo ufw disable`.

![Figure 15](captures/15_ufw_regles_ns1_ns2.png)

*Figure 15 : règles `ufw` sur ns1 et ns2.*

Vérifications :

- **Autorisé** : depuis `client1` (LAN), `dig @192.168.10.10` et `@192.168.10.11` répondent, en UDP et en TCP, et `ping srv-web` fonctionne (le pont n'est pas filtré).
- **Bloqué** : depuis le PC (réseau `192.168.2.0/24`), le test TCP vers `192.168.2.119:53` et `192.168.2.115:53` échoue, et `nslookup` expire. Journal du noyau (`journalctl -k`) :

```
--- ns1
  5 SRC=192.168.2.112 DST=192.168.2.119 PROTO=TCP DPT=53
  5 SRC=192.168.2.112 DST=192.168.2.119 PROTO=UDP DPT=53
--- ns2
  5 SRC=192.168.2.112 DST=192.168.2.115 PROTO=TCP DPT=53
  5 SRC=192.168.2.112 DST=192.168.2.115 PROTO=UDP DPT=53
```

Le 15 décembre, le PC n'était plus sur le même réseau que les VM (Wi-Fi différent, VM en NAT). Le test a donc été rejoué avec une **source simulée hors du LAN** : `client1` reçoit une adresse supplémentaire `192.168.99.2` et envoie ses requêtes avec `dig -b 192.168.99.2` vers ns1 et ns2 (figures 17 et 18). L'adresse est retirée ensuite.

![Figure 16](captures/16_ufw_lan_toujours_autorise.png)

*Figure 16 : depuis le LAN (client1), UDP, TCP et ping fonctionnent toujours.*

![Figure 17](captures/17_ufw_blocage_hors_lan.png)

*Figure 17 : avec une source hors du LAN (192.168.99.2), UDP et TCP vers le port 53 de ns1 et de ns2 expirent ; la source du LAN (192.168.10.30) est toujours servie.*

![Figure 18](captures/18_ufw_journal_blocages.png)

*Figure 18 : journal du noyau : paquets `UFW BLOCK` venant de 192.168.99.2 vers le port 53 de ns1 (UDP et TCP) et de ns2 (UDP).*

Limites : lors du test du 10 décembre depuis le PC, BIND n'écoutait de toute façon pas sur ces adresses (`listen-on`), donc il montrait que le pare-feu bloque et journalise, pas qu'il protège un service ouvert. Dans le rejeu des figures 17 et 18, la cible est l'adresse où BIND écoute (`192.168.10.10`) : la requête n'aboutit pas à cause du pare-feu. La source hors LAN reste toutefois **simulée** depuis `client1`, ce n'est pas une vraie machine d'un autre réseau.

### 7.4 Analyse des journaux

Activation du journal des requêtes (`rndc querylog on`), puis lecture avec `journalctl -u named` :

```
requêtes enregistrées : 7
      2 192.168.10.30 srv-web.groupe10.lab A
      1 192.168.10.30 www.wikipedia.org A
      1 192.168.10.30 ssh.groupe10.lab A
      1 192.168.10.30 ns2.groupe10.lab A
      1 192.168.10.30 inconnu.groupe10.lab A
      1 192.168.10.30 groupe10.lab AXFR
```

![Figure 19](captures/19_journal_requetes_bind.png)

*Figure 19 : journal des requêtes de BIND et classement des requêtes.*

Événements de sécurité repérés dans le journal de ns1 (depuis le début des tests) :

```
refus de transfert : 5   (client 192.168.10.30, zone groupe10.lab : zone transfer ... denied)
AXFR avec clé TSIG : 1 (client 192.168.10.30, clé transfer-key)
transferts terminés avec la clé : 2 (un pour ns2 = 192.168.10.11, un pour client1)
notify refusés (ns2, avant la correction de notify-source) : 3
```

![Figure 20](captures/20_journal_evenements_securite.png)

*Figure 20 : événements de sécurité relevés dans les journaux (transferts refusés, transferts signés, notify refusés).*

Commandes utiles : `grep 'query:'` pour les requêtes, `grep 'denied'` pour les transferts refusés, `grep 'TSIG'` pour les échanges signés, `grep 'refused notify'` pour les notifications non autorisées, `journalctl -k | grep 'UFW BLOCK'` pour le pare-feu. Le journal des requêtes a ensuite été désactivé (`rndc querylog off`) : il est volumineux et révèle ce que les utilisateurs consultent.

## 8. Limites et remarques

- **Machines simulées** : voir le tableau du paragraphe 1 (deux VM, `client1` dans un namespace). Le namespace est à recréer après un redémarrage.
- **Redémarrage** : la VM Ubuntu a redémarré le 15 décembre ; BIND, Kea, MariaDB et le pare-feu sont revenus seuls (seul le namespace `client1` ne persiste pas : il a été recréé avec le script). La VM Debian a été rallumée le même jour : BIND, SSH, noVNC, VNC et le pare-feu étaient actifs.
- **Résolution du client** : `resolv.conf` de `client1` écrit à la main avec les valeurs reçues par DHCP (voir 5).
- **noVNC** : page et serveur vérifiés par HTTP et bannière RFB, pas de session graphique ouverte.
- **Pare-feu** : seul le port 53 est filtré (voir 7.3).
- **Captures** : vraies captures de l'écran de la VM Ubuntu, refaites le 15 décembre (voir la note avant la partie 2) ; elles ne montrent pas le PC Windows, et `client1` y est un namespace, pas une machine séparée.
- **Débits** : un seul client simulé, quelques requêtes ; les durées de requête (396 ms puis 1 ms) sont indicatives.

## 9. Fichiers du dossier

- `config/ns1/` : `named.conf.options`, `named.conf.local`, `db.groupe10.lab` (serial 2026121503), `db.192.168.10`
- `config/ns2/` : `named.conf.options`, `named.conf.local`
- `config/kea/kea-dhcp4.conf` (mot de passe de la base remplacé par `<mot_de_passe_base_kea>`)
- `config/transfer.key.exemple` (format de la clé TSIG, secret non publié)
- `captures/` : 20 captures de l'écran de la VM Ubuntu, numérotées dans l'ordre du rapport
- `Rapport_TP_DNS_BIND9_Diop_Dieme.pdf` (et `.docx`) : version condensée du rapport (11 pages, 13 captures sur 20 ; les captures larges sont en annexe, en paysage). Ce README garde les 20 captures et tous les détails.
- `scripts/creer_client1.sh` : recrée le poste `client1`
- `TP_DNS_BIND9_etapes.pdf` : fiche d'étapes d'un TP DNS précédent (zone `glsi.local`), avec commandes copiables
