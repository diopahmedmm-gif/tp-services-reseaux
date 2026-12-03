#!/bin/bash
# setup_vnc_novnc.sh - TP Services Reseaux Avances (L3 GLSI, Dr GUEYE) :
# installe et configure TigerVNC + XFCE + noVNC sur une Debian existante (teste sur Debian 13).
#
# Utilisation :   sudo bash setup_vnc_novnc.sh
# (le script configure le compte qui a lance sudo ; autre compte :
#    sudo TARGET_USER=nom bash setup_vnc_novnc.sh)
# Mot de passe VNC : demande au lancement, ou   sudo VNC_PASS='...' bash setup_vnc_novnc.sh
# Relancable sans danger.
#
# Resultat :
#   - serveur VNC  : affichage :1 (port 5901) ou le premier libre, bureau XFCE, demarre au boot
#   - noVNC        : http://IP_DE_LA_MACHINE:6080/vnc.html, demarre au boot

set -u
[ "$(id -u)" -eq 0 ] || { echo "Lancer avec sudo : sudo bash $0" >&2; exit 1; }

TARGET_USER="${TARGET_USER:-${SUDO_USER:-}}"
[ -n "$TARGET_USER" ] && [ "$TARGET_USER" != root ] || { echo "Precise le compte : sudo TARGET_USER=nom bash $0" >&2; exit 1; }
id "$TARGET_USER" >/dev/null 2>&1 || { echo "Utilisateur $TARGET_USER inconnu." >&2; exit 1; }
HOME_DIR="$(getent passwd "$TARGET_USER" | cut -d: -f6)"
GEOMETRY="${GEOMETRY:-1280x800}"
# Affichage VNC : le premier libre (:1 est souvent pris par la session graphique GNOME)
N="${VNC_DISPLAY:-1}"
while [ -e "/tmp/.X11-unix/X$N" ] || [ -e "/tmp/.X$N-lock" ]; do
    # si c'est deja notre service VNC, on le reutilise
    systemctl is-active --quiet "vncserver@$N.service" && break
    N=$((N+1))
done
PORT=$((5900+N))

if [ -z "${VNC_PASS:-}" ]; then
    read -r -s -p "Mot de passe VNC pour $TARGET_USER (6 a 8 caracteres utiles) : " VNC_PASS; echo
    read -r -s -p "Confirmer : " V2; echo
    [ "$VNC_PASS" = "$V2" ] && [ ${#VNC_PASS} -ge 6 ] || { echo "Mots de passe differents ou trop courts (min. 6)." >&2; exit 1; }
fi

etape() { echo; echo "=== $* ==="; }
export DEBIAN_FRONTEND=noninteractive
# attend la fin d'un autre apt (PackageKit, mises a jour auto) au lieu d'echouer
APT="apt-get -o DPkg::Lock::Timeout=600 -y"

etape "1/6 Mise a jour du systeme"
$APT update && $APT upgrade || { echo "Echec de la mise a jour" >&2; exit 1; }

etape "2/6 TigerVNC, XFCE, git, websockify"
$APT install tigervnc-standalone-server tigervnc-common tigervnc-tools \
    xfce4 xfce4-goodies dbus-x11 git python3 python3-pip python3-websockify \
    openssh-server net-tools curl || { echo "Echec de l'installation des paquets" >&2; exit 1; }

etape "3/6 Configuration VNC de $TARGET_USER"
install -d -m 0700 -o "$TARGET_USER" -g "$TARGET_USER" "$HOME_DIR/.vnc"
# mot de passe VNC (stocke obscurci dans ~/.vnc/passwd, droits 600)
printf '%s\n' "$VNC_PASS" | vncpasswd -f > "$HOME_DIR/.vnc/passwd"
chown "$TARGET_USER:$TARGET_USER" "$HOME_DIR/.vnc/passwd"; chmod 600 "$HOME_DIR/.vnc/passwd"
# xstartup : lance XFCE. Difference avec le TP : 'exec startxfce4' au lieu de
# 'startxfce4 &' ; avec le '&' le script se termine aussitot et TigerVNC arrete la
# session ("exited too early"), car XFCE doit etre le processus principal.
cat > "$HOME_DIR/.vnc/xstartup" <<'EOF'
#!/bin/bash
[ -r "$HOME/.Xresources" ] && xrdb "$HOME/.Xresources"
exec startxfce4
EOF
chown "$TARGET_USER:$TARGET_USER" "$HOME_DIR/.vnc/xstartup"; chmod +x "$HOME_DIR/.vnc/xstartup"
# config : resolution, ecoute sur le reseau (le tunnel SSH reste possible)
cat > "$HOME_DIR/.vnc/config" <<EOF
geometry=$GEOMETRY
localhost=no
EOF
chown "$TARGET_USER:$TARGET_USER" "$HOME_DIR/.vnc/config"

etape "4/6 noVNC dans /opt"
if [ -d /opt/noVNC/.git ]; then
    git -C /opt/noVNC pull --ff-only || true
else
    git clone https://github.com/novnc/noVNC.git /opt/noVNC
fi
ln -sf /opt/noVNC/vnc.html /opt/noVNC/index.html

etape "5/6 Services systemd (demarrage automatique)"
cat > /etc/systemd/system/vncserver@.service <<EOF
[Unit]
Description=Serveur TigerVNC, affichage :%i
After=network.target

[Service]
Type=forking
User=$TARGET_USER
Group=$TARGET_USER
WorkingDirectory=$HOME_DIR
PIDFile=$HOME_DIR/.vnc/%H:%i.pid
ExecStartPre=-/usr/bin/vncserver -kill :%i
ExecStart=/usr/bin/vncserver :%i
ExecStop=/usr/bin/vncserver -kill :%i

[Install]
WantedBy=multi-user.target
EOF

cat > /etc/systemd/system/novnc.service <<EOF
[Unit]
Description=noVNC (navigateur -> VNC :5901)
After=vncserver@$N.service network.target
Wants=vncserver@$N.service

[Service]
Type=simple
ExecStart=/opt/noVNC/utils/novnc_proxy --vnc localhost:$PORT --listen 6080
Restart=on-failure

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
# Un eventuel vncserver lance a la main sur :1 est arrete avant le service
systemctl stop "vncserver@$N.service" >/dev/null 2>&1 || true
systemctl enable --now "vncserver@$N.service"
systemctl enable novnc.service && systemctl restart novnc.service

etape "6/6 Verification"
sleep 4
systemctl is-active "vncserver@$N.service" novnc.service
ss -ltn | grep -E ":($PORT|6080)\b" || echo "Ports $PORT/6080 non ouverts : voir journalctl -u vncserver@$N -u novnc"
IP="$(hostname -I | awk '{print $1}')"
echo
echo "VNC   : client VNC -> ${IP}:${N}  (ou ${IP}:${PORT})"
echo "noVNC : http://${IP}:6080/vnc.html   (mot de passe VNC demande)"
echo "Tunnel SSH :  ssh -L ${PORT}:localhost:${PORT} ${TARGET_USER}@${IP}   puis VNC sur localhost:${PORT}"
echo "              ssh -L 6080:localhost:6080 ${TARGET_USER}@${IP}   puis http://localhost:6080/vnc.html"
