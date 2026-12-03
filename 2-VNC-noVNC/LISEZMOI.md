# TP VNC / noVNC - installation automatique (Debian)

Ce dossier contient le script `setup_vnc_novnc.sh` : il installe et configure sur une **Debian deja installee**
tout ce qui est demande dans le TP VNC et noVNC (TigerVNC, bureau XFCE, noVNC + websockify, demarrage automatique).
Teste sur **Debian 13 (trixie)**.

## Utilisation

1. Copier `setup_vnc_novnc.sh` dans la machine Debian (cle USB, dossier partage VirtualBox, `scp`...).
2. Dans un terminal Debian, dans le dossier du script :

   ```bash
   sudo bash setup_vnc_novnc.sh
   ```

3. Le script demande le **mot de passe VNC** (6 caracteres minimum ; seuls les 8 premiers comptent), puis installe tout.
   Prevoir 10 a 30 minutes (mise a jour complete + XFCE). Il peut etre relance sans danger.

Autre compte que celui qui lance `sudo` : `sudo TARGET_USER=nom bash setup_vnc_novnc.sh`.
Mot de passe sans question : `sudo VNC_PASS='motdepasse' bash setup_vnc_novnc.sh`.

## Ce qu'il fait

| Etape | Resultat |
|---|---|
| Paquets | `tigervnc-standalone-server`, `xfce4`, `xfce4-goodies`, `git`, `python3-websockify`, `openssh-server` |
| VNC | mot de passe dans `~/.vnc/passwd`, `xstartup` (lance XFCE), `config` |
| Affichage | premier affichage libre (`:1` si possible, sinon `:2`... : GNOME occupe souvent `:1`) |
| noVNC | clone de `github.com/novnc/noVNC` dans `/opt/noVNC`, port 6080 |
| Services | `vncserver@N.service` et `novnc.service`, actives au demarrage |

A la fin, le script affiche les adresses a utiliser. Par exemple, pour l'affichage `:2` :

- Client VNC : `IP_DE_LA_MACHINE:2` (port 5902)
- Navigateur : `http://IP_DE_LA_MACHINE:6080/vnc.html`
- Tunnel SSH : `ssh -L 5902:localhost:5902 utilisateur@IP` puis VNC sur `localhost:5902`

## Differences avec l'enonce du TP (voir le rapport)

- `exec startxfce4` dans `xstartup` au lieu de `startxfce4 &` : avec le `&`, la session s'arrete aussitot.
- Affichage automatique (`:2`) quand `:1` est pris par la session graphique.
- `websockify` installe par `apt` (le `pip3 install` est refuse sur Debian 13).

## Depannage

```bash
systemctl status vncserver@2 novnc
journalctl -u vncserver@2 -u novnc -n 30 --no-pager
ss -ltn | grep -E ':(5902|6080)'
```

Remplacer `2` par le numero d'affichage indique par le script.

## Rapports

- `RAPPORT_TP_VNC_noVNC.md`
- `RAPPORT_TP_RDP.md`
