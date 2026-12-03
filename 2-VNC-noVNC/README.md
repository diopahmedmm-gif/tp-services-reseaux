# TP : Configuration et utilisation de VNC et noVNC

DGI / ESP - Année académique 2026-2027 - L3 GLSI - Services Réseaux Avancés - Enseignant : Dr GUEYE

**Ahmed Mouhamed Moustapha Diop** et **Abdoulaye Diémè** (travail en binôme)

---

## 1. Objectif et environnement

Ce TP met en place une prise de contrôle à distance d'une machine Linux : un serveur **VNC** (TigerVNC) avec le bureau XFCE, sécurisé par un **tunnel SSH**, puis un accès depuis un simple navigateur web grâce à **noVNC**.

| Élément | Valeur |
|---|---|
| Serveur | Machine virtuelle VirtualBox, Debian 13 « trixie » (nom d'hôte `dieme`) |
| Adresse IP du serveur | 192.168.2.115 (réseau en pont, Wi-Fi) |
| Client | PC Windows 11 (192.168.2.102), navigateur Chrome et client SSH |
| Logiciels | TigerVNC 1.15.0, XFCE 4.20.1, noVNC (dépôt GitHub), websockify (paquet Debian) |

## 2. Partie 1 : installation et configuration du serveur VNC

### Installation

Mise à jour du système, puis installation de TigerVNC, de XFCE (aucun bureau léger n'était installé ; la machine utilise GNOME) et de git. Toutes les installations sont regroupées dans le script `setup_vnc_novnc.sh` livré avec ce rapport. Il exécute les commandes du TP :


```bash
sudo apt update && sudo apt upgrade -y
sudo apt install tigervnc-standalone-server -y
sudo apt install xfce4 xfce4-goodies -y
```

![Figure 1 : Debian 13 : versions installées (TigerVNC 1.15.0, XFCE 4.20.1) et dossier noVNC](images/v1_install.png)

*Figure 1 : Debian 13 : versions installées (TigerVNC 1.15.0, XFCE 4.20.1) et dossier noVNC*

### Initialisation, mot de passe et fichier xstartup

Le mot de passe VNC est enregistré (obscurci) dans `~/.vnc/passwd`, avec les droits 600. Le fichier `xstartup` indique le bureau à lancer, et `config` fixe la résolution et l'écoute sur le réseau (`localhost=no`, nécessaire pour la connexion directe de la partie 2).

![Figure 2 : Fichiers xstartup et config, mot de passe en droits 600](images/v2_config.png)

*Figure 2 : Fichiers xstartup et config, mot de passe en droits 600*

**Deux écarts par rapport à l'énoncé, imposés par cette machine :**

- **Affichage :2 au lieu de :1.** L'affichage `:1` est déjà utilisé par la session graphique GNOME de Debian. Le serveur VNC écoute donc sur le port 5902 (5900 + numéro d'affichage). Le script choisit automatiquement le premier affichage libre.
- **`exec startxfce4` au lieu de `startxfce4 &`.** Avec le `&`, le script `xstartup` se termine aussitôt et TigerVNC arrête la session (message « cleanly exited too early »). XFCE doit être le processus principal du script.

### Démarrage automatique

Pour que le serveur démarre seul au boot (vérification demandée à la fin du TP noVNC), il tourne comme service systemd (`vncserver@2.service`) sous le compte `diopa`.

![Figure 3 : Services activés au démarrage, actifs, et ports d'écoute 5902 (VNC) et 6080 (noVNC)](images/v3_services.png)

*Figure 3 : Services activés au démarrage, actifs, et ports d'écoute 5902 (VNC) et 6080 (noVNC)*

## 3. Partie 2 : connexion depuis un client

Un client VNC (TigerVNC Viewer, RealVNC, Remmina) se connecte à `192.168.2.115:2` (ou `:5902`) avec le mot de passe VNC. Le bureau XFCE du serveur apparaît. La figure suivante montre ce bureau, capturé sur l'affichage :2 du serveur (panneau en haut, lanceurs en bas, icônes Répertoire personnel, Système de fichiers et Corbeille).

![Figure 4 : Bureau XFCE servi par le serveur VNC (affichage :2)](images/v7_xfce.png)

*Figure 4 : Bureau XFCE servi par le serveur VNC (affichage :2)*

**Limite :** le protocole VNC seul n'est pas chiffré (seul le mot de passe est protégé par un défi DES, faible). D'où la partie suivante.

## 4. Partie 3 : sécurisation par un tunnel SSH

Le tunnel redirige un port local du client vers le port VNC du serveur, à l'intérieur d'une connexion SSH chiffrée. Sous Windows, nous avons utilisé le port local 15902 (le port 5902 est libre aussi) :


```bash
ssh -N -L 15902:localhost:5902 diopa@192.168.2.115
```

![Figure 5 : Tunnel SSH ouvert : le port 15902 écoute sur le client (127.0.0.1 et ::1)](images/v4_tunnel.png)

*Figure 5 : Tunnel SSH ouvert : le port 15902 écoute sur le client (127.0.0.1 et ::1)*

Le client VNC se connecte alors à `localhost:15902`. Nous avons vérifié que le serveur VNC répond à travers le tunnel : en ouvrant une connexion TCP sur `127.0.0.1:15902`, on reçoit la bannière du protocole **`RFB 003.008`** envoyée par TigerVNC.

**Vérification du chiffrement.** Côté serveur, le journal SSH enregistre les connexions authentifiées (par clé) venant du client ; le trafic VNC, lui, n'apparaît plus qu'à l'intérieur de ce canal SSH. Il suffit ensuite de fermer le port 5902 au pare-feu du serveur pour n'autoriser que le tunnel.

![Figure 6 : Journal sshd : connexions acceptées depuis le client (192.168.2.102)](images/v5_logs.png)

*Figure 6 : Journal sshd : connexions acceptées depuis le client (192.168.2.102)*

## 5. TP noVNC : accès par navigateur web

### Installation

noVNC est cloné dans `/opt/noVNC` (`git clone https://github.com/novnc/noVNC.git`). **websockify** est installé par le paquet Debian `python3-websockify` : sur Debian 13, `pip3 install websockify` est refusé (environnement Python « géré de l'extérieur », PEP 668), le paquet apt est la solution propre.

### Lancement


```bash
cd /opt/noVNC
./utils/novnc_proxy --vnc localhost:5902 --listen 6080
```

Le script `novnc_proxy` lance websockify, qui sert les fichiers web de noVNC sur le port 6080 et relaie les WebSockets du navigateur vers le port TCP du serveur VNC. Il est aussi installé comme service systemd (`novnc.service`), donc démarré automatiquement. Le port 5902 remplace le 5901 de l'énoncé, pour la raison vue en 2.

### Accès depuis le navigateur

Depuis Chrome sur le PC Windows : `http://192.168.2.115:6080/vnc.html`, clic sur « Connect », saisie du mot de passe VNC. Le bureau XFCE s'affiche dans l'onglet, dont le titre devient « dieme:2 (diopa) - noVNC ».

![Figure 7 : noVNC dans Chrome : le bureau XFCE du serveur dans un onglet](images/v6_novnc.png)

*Figure 7 : noVNC dans Chrome : le bureau XFCE du serveur dans un onglet*

Chrome affiche « Non sécurisé » : la page est servie en HTTP. noVNC avertit aussi « Running without HTTPS is not recommended ». Avec le tunnel SSH `ssh -L 6080:localhost:6080 diopa@192.168.2.115`, on ouvre `http://localhost:6080/vnc.html` : le trafic est alors chiffré par SSH et le navigateur considère `localhost` comme un contexte sûr.

### Stabilité du service

Les deux services sont configurés pour démarrer au boot (`systemctl is-enabled` renvoie `enabled`, figure 3). Nous n'avons pas redémarré la machine virtuelle pendant le TP : la vérification d'un vrai redémarrage reste à faire avec `sudo reboot`, puis un nouvel accès à `http://192.168.2.115:6080/vnc.html`.

## 6. Questions de réflexion

### Quelle est l'utilité de websockify ?

Un navigateur ne sait pas ouvrir de connexion TCP brute, il ne parle que HTTP et WebSocket. Or un serveur VNC parle le protocole RFB sur TCP. **websockify** fait le pont : il accepte une connexion WebSocket du navigateur et la transforme en flux TCP vers le serveur VNC, et inversement. noVNC (du JavaScript) implémente le client RFB dans la page web et s'appuie sur ce pont.

### Différences entre noVNC et un client VNC standard

|  | noVNC | Client VNC natif |
|---|---|---|
| Installation | Aucune côté client : un navigateur suffit | Logiciel à installer |
| Plateformes | Tout appareil avec un navigateur (PC, tablette, téléphone) | Dépend du client disponible |
| Architecture | Navigateur, websockify, serveur VNC | Client, serveur VNC |
| Performances | Un peu plus faibles (JavaScript, relais) | Meilleures, encodages plus riches |
| Fonctions | Presse-papiers et plein écran de base | Transfert de fichiers, multi-écrans (selon le client) |

### Avantages et inconvénients de noVNC

- **Avantages :** accès depuis n'importe quel navigateur sans rien installer, pratique en dépannage ou dans une salle de TP, déploiement simple (un service côté serveur), derrière un seul port (6080).
- **Inconvénients :** performances inférieures, dépendance à un composant de plus (websockify) à maintenir, HTTP non chiffré par défaut (à compléter par HTTPS ou par un tunnel SSH), et un mot de passe VNC à 8 caractères maximum, faible face à une attaque.

## 7. Fichiers livrés et conclusion

`setup_vnc_novnc.sh` : script qui installe et configure tout ce TP sur une Debian existante (voir `LISEZMOI.md`). Les figures de ce rapport viennent de la machine réelle.

Le TP est réalisé : serveur TigerVNC avec XFCE (affichage :2), tunnel SSH vérifié, noVNC accessible depuis Chrome et lancé comme service. Les écarts avec l'énoncé (affichage, `exec startxfce4`, websockify par apt) sont expliqués plus haut.
