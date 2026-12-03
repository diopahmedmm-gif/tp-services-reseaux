# TP : Configuration et utilisation de Remote Desktop Protocol (RDP)

DGI / ESP - Année académique 2026-2027 - L3 GLSI - Services Réseaux Avancés - Enseignant : Dr GUEYE

**Ahmed Mouhamed Moustapha Diop** et **Abdoulaye Diémè** (travail en binôme)

---

## 1. Objectif et environnement

Le TP présente le protocole **RDP** (Remote Desktop Protocol, port TCP 3389) : activer un serveur RDP, s'y connecter depuis un client Windows puis Linux, et enfin exposer une machine virtuelle VirtualBox en RDP.

| Élément | Valeur |
|---|---|
| PC physique | Windows 11 **Home**, adresse IP 192.168.2.102 (Wi-Fi) |
| Machine virtuelle serveur | Ubuntu 26.04 sous VirtualBox 7.2.22 (IP 192.168.2.119) |
| Client Windows | Connexion Bureau à distance (`mstsc.exe`) |
| Client Linux | Machine virtuelle Debian 13 : Remmina 1.4.39 et FreeRDP 3.15.0 |

## 2. Partie 1 : activer le Bureau à distance sur un serveur Windows

L'énoncé impose une édition Windows **Pro, Enterprise ou Éducation** : l'édition Home ne peut pas faire office de serveur RDP (elle ne sait qu'être cliente). Nous avons vérifié l'édition de notre PC.

![Figure 1 : Windows 11 Home (identifiant d'édition « Core ») : pas de serveur RDP possible](images/r1_home.png)

*Figure 1 : Windows 11 Home (identifiant d'édition « Core ») : pas de serveur RDP possible*

**Conséquence :** les étapes 1 à 4 de la partie 1 (Paramètres > Système > Bureau à distance, utilisateurs autorisés) ne sont pas réalisables sur notre machine, l'option « Activer le Bureau à distance » n'existant pas en Home. Nous ne les avons donc pas exécutées. Voici ce que le TP demande, pour mémoire :

- **Activer le Bureau à distance** dans Paramètres > Système > Bureau à distance, puis noter l'adresse IP ou le nom du PC.
- **Utilisateurs autorisés :** par défaut, seuls les administrateurs peuvent se connecter ; les autres comptes se déclarent par « Sélectionner les utilisateurs pouvant utiliser le Bureau à distance ».
- **Pare-feu :** les règles « Bureau à distance (TCP-In) » et « (UDP-In) » doivent être activées (port 3389).

Pour tester RDP sans Windows Pro, nous avons utilisé comme serveur la machine virtuelle via la fonction RDP de VirtualBox (partie 4), qui est précisément un serveur RDP.

## 3. Partie 2 : connexion depuis un client Windows

Le client est l'outil Connexion Bureau à distance, lancé par `mstsc` (ou en tapant « Remote Desktop » dans la recherche). On saisit l'adresse du serveur, ici celle du PC physique qui héberge la VM, avec le port 3389.

![Figure 2 : Port 3389 ouvert sur le PC (processus VirtualBox) et lancement du client mstsc](images/r3_mstsc.png)

*Figure 2 : Port 3389 ouvert sur le PC (processus VirtualBox) et lancement du client mstsc*

Au premier lancement, le client affiche « L'identité de l'ordinateur distant ne peut pas être vérifiée » : le certificat est auto-signé, au nom de la machine virtuelle (« Ubuntu 26.04 ») et non de l'adresse IP. Dans un vrai déploiement, on installerait un certificat émis par une autorité de confiance ; ici, pour ce test local, nous avons accepté une seule fois (sans cocher « Ne plus me demander »).

### Options de connexion (Afficher les options)

- **Affichage :** résolution et profondeur de couleur de la session.
- **Ressources locales :** son, presse-papiers et lecteurs locaux, utiles pour transférer des fichiers.
- **Expérience :** qualité de la connexion selon la bande passante.

### Prise de contrôle

![Figure 3 : Session RDP vers la VM Ubuntu : écran de connexion d'Ubuntu dans la fenêtre mstsc (192.168.2.102)](images/r4_rdp.png)

*Figure 3 : Session RDP vers la VM Ubuntu : écran de connexion d'Ubuntu dans la fenêtre mstsc (192.168.2.102)*

La session s'ouvre dans une fenêtre mstsc (barre de connexion en haut avec l'adresse du serveur) : on y voit l'écran de connexion d'Ubuntu avec la liste des comptes de la machine.

## 4. Partie 3 : connexion depuis un client Linux

Sur la Debian, nous avons installé les deux clients cités dans le TP : **Remmina** avec son module RDP, et **FreeRDP** (le moteur sur lequel Remmina s'appuie) :


```bash
sudo apt update
sudo apt install remmina remmina-plugin-rdp freerdp3-x11
```

Dans Remmina, la nouvelle connexion se règle ainsi : protocole « RDP - Remote Desktop Protocol », serveur `192.168.2.102:3389`, nom d'utilisateur et mot de passe, puis « Enregistrer et se connecter ». Pour tester le client Linux en ligne de commande, nous avons lancé FreeRDP contre le serveur RDP de VirtualBox.

![Figure 4 : Debian : versions de Remmina et FreeRDP, et test de connexion avec xfreerdp3](images/r5_linux.png)

*Figure 4 : Debian : versions de Remmina et FreeRDP, et test de connexion avec xfreerdp3*

**Résultat à lire avec prudence :** la poignée de main RDP avec le serveur aboutit (échange de la configuration puis de la licence), mais ce test « authentification seule » se termine par un code de sortie 1 et nous n'avons pas ouvert une session graphique complète depuis Linux. Le client Linux joint donc bien le serveur ; la session complète est à confirmer dans l'interface de Remmina.

## 5. Partie 4 : RDP sous VirtualBox

VirtualBox sait servir l'écran d'une machine virtuelle en RDP (serveur VRDE). Cette fonction demande l'**Extension Pack** d'Oracle, absent de notre installation. Nous l'avons donc installé : téléchargement de la version 7.2.22 (même version que VirtualBox), vérification de son empreinte **SHA-256** contre celle publiée par Oracle, puis installation avec acceptation de la licence PUEL (usage personnel et éducatif).


```bash
VBoxManage extpack install --replace --accept-license=<empreinte> Oracle_VirtualBox_Extension_Pack-7.2.22.vbox-extpack
VBoxManage controlvm "Ubuntu 26.04" vrde on
```

Dans l'interface, c'est la rubrique Affichage > Bureau à distance (Activer le serveur, port 3389) ; la commande `controlvm ... vrde on` l'active sur une VM déjà démarrée.

![Figure 5 : Extension Pack installé et utilisable ; RDP activé sur la VM (port 3389, authentification « null »)](images/r2_vbox.png)

*Figure 5 : Extension Pack installé et utilisable ; RDP activé sur la VM (port 3389, authentification « null »)*

Pour se connecter, il suffit de connaître l'adresse IP de la **machine physique** (192.168.2.102) : le serveur RDP est celui de VirtualBox, non celui de la VM. Le test avec mstsc (figures 2 et 3) a réussi.

**Sécurité :** l'authentification est à « null » (`vrdeauthtype="null"`) : n'importe qui sur le réseau local pouvait voir et piloter l'écran de la VM. Après les tests nous avons désactivé le RDP (`vrde off`). Pour un usage durable, il faut une authentification externe (`--vrde-auth-type external`) ou limiter l'accès par le pare-feu.

## 6. Conclusion

Réalisé : installation de l'Extension Pack, activation du RDP de VirtualBox, connexion avec le client Windows (mstsc) et test de FreeRDP depuis Debian. **Non réalisé** : la configuration d'un serveur RDP Windows (parties 1 à 3 côté Windows), car l'édition Home ne le permet pas ; elle demande un PC Windows Pro, Enterprise ou Éducation.
