#!/usr/bin/env bash
# tests_client_ubuntu.sh - TP Services Reseaux Avances (L3 GLSI, DGI / ESP, Dr GUEYE)
# Auteurs : Ahmed Mouhamed Moustapha Diop et Abdoulaye Dieme
#
# A installer sur la machine CLIENTE Ubuntu (celle d'Abdoulaye). Le script teste, a travers
# le reseau, les services de la machine SERVEUR (celle d'Ahmed) :
#   SSH (+ tunnels vers Apache et MariaDB), VNC / noVNC, RDP, DNS (BIND9) et DHCP (Kea).
#
# Utilisation :   ./tests_client_ubuntu.sh -s IP_SERVEUR -u COMPTE_SSH [options]
# Aide complete : ./tests_client_ubuntu.sh --aide
#
# Ce que le script ne fait PAS : il ne modifie rien sur le serveur (seul un petit fichier
# dans /tmp est cree puis efface pendant le test scp), il ne touche pas a ~/.ssh/known_hosts
# (fichier temporaire), il n'ecrit aucun mot de passe ni aucun secret dans son journal.
# Les secrets (TSIG, base de donnees) se passent par variables d'environnement, pas en option.

set -u
PROG="$(basename "$0")"

# ----------------------------------------------------------------------------- valeurs par defaut
SERVER_IP="${SERVER_IP:-}"            # machine serveur (SSH, tunnels)
SSH_USER="${SSH_USER:-}"              # compte SSH sur le serveur
SSH_KEY="${SSH_KEY:-}"                # cle privee a utiliser (ex. ~/.ssh/id_tp_tests)
SSH_PORT="${SSH_PORT:-22}"
VNC_HOST="${VNC_HOST:-}"              # par defaut : SERVER_IP
VNC_PORT="${VNC_PORT:-5902}"          # 5900 + numero d'affichage
NOVNC_PORT="${NOVNC_PORT:-6080}"
RDP_HOST="${RDP_HOST:-}"              # par defaut : SERVER_IP (dans le TP : le PC Windows hote)
RDP_PORT="${RDP_PORT:-3389}"
DNS1="${DNS1:-192.168.10.10}"         # ns1 (primaire)
DNS2="${DNS2:-192.168.10.11}"         # ns2 (secondaire) ; "none" pour ne pas le tester
DOMAIN="${DOMAIN:-groupe10.lab}"
LAB_PREFIX="${LAB_PREFIX:-192.168.10.}"
DHCP_SERVER="${DHCP_SERVER:-192.168.10.5}"   # identifiant du serveur Kea attendu
DHCP_IFACE="${DHCP_IFACE:-}"          # interface du client reliee au reseau du lab
TSIG_NAME="${TSIG_NAME:-transfer-key}"
TSIG_KEY_FILE="${TSIG_KEY_FILE:-}"    # fichier de cle au format BIND (voir le PDF)
TSIG_SECRET="${TSIG_SECRET:-}"        # ou le secret seul (variable d'environnement)
DB_USER="${DB_USER:-}"                # compte MariaDB (pour la requete SQL a travers le tunnel)
DB_PASS="${DB_PASS:-}"                # son mot de passe (variable d'environnement)
DB_NAME="${DB_NAME:-tpssh}"
TESTS="${TESTS:-ssh,vnc,rdp,dns,dhcp}"
LOG="${LOG:-$HOME/tests_services_$(date +%Y%m%d_%H%M%S).log}"
INSTALL=0

usage() {
cat <<EOF
Usage : $PROG -s IP_SERVEUR -u COMPTE_SSH [options]

Machine serveur :
  -s, --serveur IP        adresse du serveur (SSH, tunnels). Obligatoire pour ssh/vnc/rdp
  -u, --utilisateur NOM   compte SSH sur le serveur
  -k, --cle FICHIER       cle privee SSH a utiliser (ex. ~/.ssh/id_tp_tests)
  -p, --port-ssh N        port SSH (defaut 22)
      --vnc-hote IP       machine qui heberge VNC/noVNC (defaut : le serveur)
      --vnc-port N        port VNC (defaut 5902) ;  --novnc-port N (defaut 6080)
      --rdp-hote IP       machine qui heberge le RDP (defaut : le serveur ; dans le TP :
                          le PC Windows hote de la VM)  ;  --rdp-port N (defaut 3389)
Reseau du laboratoire (DNS / DHCP) :
      --dns IP            ns1 (defaut 192.168.10.10)    --dns2 IP|none   ns2 (defaut 192.168.10.11)
      --domaine NOM       domaine teste (defaut groupe10.lab)
      --dhcp-serveur IP   identifiant attendu du serveur Kea (defaut 192.168.10.5)
  -I, --interface NOM     interface du client reliee au reseau du lab (detectee si possible)
Divers :
  -t, --tests LISTE       groupes a lancer, separes par des virgules : ssh,vnc,rdp,dns,dhcp
                          (defaut : tous)
      --installer         installe avec apt les outils manquants (demande sudo)
      --journal FICHIER   fichier journal (defaut : ~/tests_services_DATE.log)
  -h, --aide              cette aide

Secrets (variables d'environnement, jamais en option) :
  TSIG_KEY_FILE=fichier  ou  TSIG_SECRET=...   pour le test d'AXFR signe
  DB_USER=... DB_PASS=...                      pour la requete SQL a travers le tunnel

Exemples :
  ./$PROG -s 192.168.2.119 -u diopa -k ~/.ssh/id_tp_tests -t ssh
  ./$PROG -s 192.168.2.119 -u diopa --rdp-hote 192.168.2.102 -t ssh,rdp
  ./$PROG -t dns,dhcp -I enp0s8
Code de retour : 0 si aucun test n'est en echec, 1 sinon.
EOF
}

val() { [ "$#" -ge 2 ] || { echo "Valeur manquante pour $1 (voir --aide)" >&2; exit 2; }; }
while [ $# -gt 0 ]; do
  case "$1" in
    -s|--serveur)        val "$@"; SERVER_IP="$2"; shift 2 ;;
    -u|--utilisateur)    val "$@"; SSH_USER="$2"; shift 2 ;;
    -k|--cle)            val "$@"; SSH_KEY="$2"; shift 2 ;;
    -p|--port-ssh)       val "$@"; SSH_PORT="$2"; shift 2 ;;
    --vnc-hote)          val "$@"; VNC_HOST="$2"; shift 2 ;;
    --vnc-port)          val "$@"; VNC_PORT="$2"; shift 2 ;;
    --novnc-port)        val "$@"; NOVNC_PORT="$2"; shift 2 ;;
    --rdp-hote)          val "$@"; RDP_HOST="$2"; shift 2 ;;
    --rdp-port)          val "$@"; RDP_PORT="$2"; shift 2 ;;
    --dns)               val "$@"; DNS1="$2"; shift 2 ;;
    --dns2)              val "$@"; DNS2="$2"; shift 2 ;;
    --domaine)           val "$@"; DOMAIN="$2"; shift 2 ;;
    --dhcp-serveur)      val "$@"; DHCP_SERVER="$2"; shift 2 ;;
    -I|--interface)      val "$@"; DHCP_IFACE="$2"; shift 2 ;;
    -t|--tests)          val "$@"; TESTS="$2"; shift 2 ;;
    --journal)           val "$@"; LOG="$2"; shift 2 ;;
    --installer)         INSTALL=1; shift ;;
    -h|--aide|--help)    usage; exit 0 ;;
    *) echo "Option inconnue : $1 (voir --aide)" >&2; exit 2 ;;
  esac
done

want() { case ",$TESTS," in *",all,"*|*",$1,"*) return 0 ;; esac; return 1; }
VNC_HOST="${VNC_HOST:-$SERVER_IP}"
RDP_HOST="${RDP_HOST:-$SERVER_IP}"

# ----------------------------------------------------------------------------- affichage et journal
if [ -t 1 ]; then G=$'\e[32m'; R=$'\e[31m'; Y=$'\e[33m'; C=$'\e[36m'; Z=$'\e[0m'; else G=; R=; Y=; C=; Z=; fi
N_PASS=0; N_FAIL=0; N_WARN=0; N_SKIP=0
: > "$LOG" 2>/dev/null || { LOG="/tmp/tests_services_$$.log"; : > "$LOG"; }

out() { printf '%s\n' "$*"; printf '%s\n' "$*" | sed $'s/\x1b\\[[0-9;]*m//g' >> "$LOG"; }
title() { out ""; out "${C}=== $* ===${Z}"; }
res() {   # res STATUT ID "message" ["detail"]    STATUT = PASS | FAIL | WARN | SKIP
  local st="$1" id="$2" msg="$3" det="${4:-}" tag col
  case "$st" in
    PASS) tag=" OK  "; col=$G; N_PASS=$((N_PASS+1)) ;;
    FAIL) tag="ECHEC"; col=$R; N_FAIL=$((N_FAIL+1)) ;;
    WARN) tag="ATTN "; col=$Y; N_WARN=$((N_WARN+1)) ;;
    *)    tag="SKIP "; col=$C; N_SKIP=$((N_SKIP+1)) ;;
  esac
  out "[${col}${tag}${Z}] ${id}  ${msg}"
  if [ -n "$det" ]; then det="${det//$'\n'/$'\n'           }"; out "           $det"; fi
  return 0
}

# ----------------------------------------------------------------------------- nettoyage
TMP="$(mktemp -d)"
TUNNELS=()
cleanup() {
  local p
  for p in "${TUNNELS[@]:-}"; do [ -n "$p" ] && kill "$p" 2>/dev/null; done
  rm -rf "$TMP"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

# ----------------------------------------------------------------------------- outils reseau (bash pur)
have() { command -v "$1" >/dev/null 2>&1; }

tcp_open() {      # tcp_open HOTE PORT [delai]  -> code 0 si la connexion TCP s'etablit
  timeout "${3:-3}" bash -c 'exec 3<>"/dev/tcp/$1/$2"' _ "$1" "$2" >/dev/null 2>&1
}

tcp_read() {      # tcp_read HOTE PORT DELAI NOMBRE [-N] -> debut de ce que le serveur envoie
  # (par defaut on s'arrete a la fin de la premiere ligne : banniere SSH, VNC ; -N lit NOMBRE
  #  caracteres sans tenir compte des fins de ligne : salutation binaire de MariaDB)
  timeout "$(( $3 + 3 ))" bash -c '
    exec 3<>"/dev/tcp/$1/$2" || exit 1
    IFS= read -r -t "$3" "$5" "$4" -u 3 data
    printf "%s" "$data" | tr -c "[:print:]" "."
  ' _ "$1" "$2" "$3" "$4" "${5:--n}" 2>/dev/null
}

rdp_probe() {     # envoie une demande de connexion RDP (X.224) et rend la reponse en hexadecimal
  timeout 9 bash -c '
    exec 3<>"/dev/tcp/$1/$2" || exit 1
    printf "\x03\x00\x00\x13\x0e\xe0\x00\x00\x00\x00\x00\x01\x00\x08\x00\x03\x00\x00\x00" >&3
    timeout 4 dd bs=32 count=1 <&3 2>/dev/null | od -An -tx1 | tr -d " \n"
  ' _ "$1" "$2" 2>/dev/null
}

free_port() { local p="$1"; while tcp_open 127.0.0.1 "$p" 1; do p=$((p+1)); done; echo "$p"; }

# ----------------------------------------------------------------------------- SSH et tunnels
SSH_O=(-o BatchMode=yes -o ConnectTimeout=6 -o StrictHostKeyChecking=accept-new
       -o "UserKnownHostsFile=$TMP/known_hosts" -o LogLevel=ERROR)
[ -n "$SSH_KEY" ] && SSH_O+=(-i "$SSH_KEY" -o IdentitiesOnly=yes)
sshx() { ssh -n "${SSH_O[@]}" -p "$SSH_PORT" "$SSH_USER@$SERVER_IP" "$@"; }

SSH_AUTH=inconnu
ssh_auth_ok() {
  if [ "$SSH_AUTH" = inconnu ]; then
    SSH_AUTH=non
    if [ -n "$SERVER_IP" ] && [ -n "$SSH_USER" ] && have ssh && sshx true >/dev/null 2>&1; then SSH_AUTH=oui; fi
  fi
  [ "$SSH_AUTH" = oui ]
}

TUN_PID=""
open_tunnel() {   # open_tunnel PORT_LOCAL HOTE_DISTANT PORT_DISTANT -> 0 quand le port local ecoute
  ssh -n "${SSH_O[@]}" -p "$SSH_PORT" -N -o ExitOnForwardFailure=yes \
      -L "127.0.0.1:$1:$2:$3" "$SSH_USER@$SERVER_IP" >/dev/null 2>&1 &
  TUN_PID=$!; TUNNELS+=("$TUN_PID")
  local i
  for i in 1 2 3 4 5 6 7 8 9 10 11 12; do
    tcp_open 127.0.0.1 "$1" 1 && return 0
    kill -0 "$TUN_PID" 2>/dev/null || return 1
    sleep 0.5
  done
  return 1
}
close_tunnel() { [ -n "$TUN_PID" ] && { kill "$TUN_PID" 2>/dev/null; wait "$TUN_PID" 2>/dev/null; }; TUN_PID=""; return 0; }

# ----------------------------------------------------------------------------- verification des outils
check_tools() {
  local missing="" pair t pkg list="timeout:coreutils"
  want ssh  && list="$list ssh:openssh-client scp:openssh-client ssh-keyscan:openssh-client ssh-keygen:openssh-client curl:curl ping:iputils-ping"
  want vnc  && list="$list curl:curl ssh:openssh-client"
  want rdp  && list="$list od:coreutils dd:coreutils"
  want dns  && list="$list dig:dnsutils getent:libc-bin ip:iproute2"
  want dhcp && list="$list nmap:nmap ip:iproute2"
  for pair in $list; do
    t="${pair%%:*}"; pkg="${pair#*:}"
    have "$t" || missing="$missing $pkg"
  done
  if want ssh && [ -n "$DB_USER" ] && ! have mariadb && ! have mysql; then missing="$missing mariadb-client"; fi
  missing="$(printf '%s\n' $missing | sort -u | tr '\n' ' ')"
  if [ -n "${missing// /}" ]; then
    if [ "$INSTALL" -eq 1 ]; then
      out "Installation des outils manquants : $missing"
      sudo apt-get update -qq && sudo apt-get install -y $missing || out "(installation incomplete : les tests concernes seront ignores)"
    else
      out "Outils manquants : $missing"
      out "  -> sudo apt install -y $missing    (ou relancer avec --installer)"
    fi
  fi
}

# ============================================================================= GROUPE SSH
test_ssh() {
  title "SSH : serveur ${SERVER_IP:-?}, compte ${SSH_USER:-?}, port $SSH_PORT"
  if [ -z "$SERVER_IP" ]; then res SKIP SSH-00 "adresse du serveur non donnee" "option -s IP_SERVEUR"; return; fi

  if have ping && ping -c 2 -W 2 "$SERVER_IP" >/dev/null 2>&1; then
    res PASS SSH-01 "ping $SERVER_IP : le serveur repond"
  else
    res WARN SSH-01 "ping sans reponse" "l'ICMP est peut-etre filtre ; on continue avec les tests TCP"
  fi

  if tcp_open "$SERVER_IP" "$SSH_PORT" 4; then
    res PASS SSH-02 "port $SSH_PORT/tcp ouvert"
  else
    res FAIL SSH-02 "port $SSH_PORT/tcp ferme ou filtre" "serveur : systemctl status ssh ; ss -tlnp | grep :22"
    res SKIP SSH-03 "tests SSH suivants ignores"; return
  fi

  local b; b="$(tcp_read "$SERVER_IP" "$SSH_PORT" 3 60 | sed 's/\.*$//')"
  case "$b" in
    SSH-2.0-*) res PASS SSH-03 "banniere SSH : $b" ;;
    *)         res FAIL SSH-03 "banniere inattendue : '$b'" "le port $SSH_PORT n'est pas un serveur SSH ?" ;;
  esac

  if have ssh-keyscan && have ssh-keygen; then
    local fp; fp="$(ssh-keyscan -T 5 -p "$SSH_PORT" "$SERVER_IP" 2>/dev/null | ssh-keygen -lf - 2>/dev/null)"
    if [ -n "$fp" ]; then res PASS SSH-04 "empreintes de cle hote recues" "$fp
a comparer, sur le serveur, avec : ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub"
    else res WARN SSH-04 "aucune cle hote recue par ssh-keyscan"; fi
  else
    res SKIP SSH-04 "ssh-keyscan absent"
  fi

  if [ -z "$SSH_USER" ]; then
    res SKIP SSH-05 "authentification par cle non testee" "option -u COMPTE_SSH"
    return
  fi
  if ! have ssh; then res SKIP SSH-05 "client ssh absent"; return; fi

  local o
  o="$(sshx 'echo CONNECTE; whoami; hostname' 2>&1)"
  if [ "$(printf '%s\n' "$o" | sed -n 1p)" = CONNECTE ]; then
    SSH_AUTH=oui
    res PASS SSH-05 "connexion par cle, sans mot de passe" "serveur : $(printf '%s\n' "$o" | sed -n 3p)"
    if [ "$(printf '%s\n' "$o" | sed -n 2p)" = "$SSH_USER" ]; then
      res PASS SSH-06 "commande distante : whoami renvoie $SSH_USER"
    else
      res FAIL SSH-06 "whoami renvoie '$(printf '%s\n' "$o" | sed -n 2p)' au lieu de $SSH_USER"
    fi
  else
    SSH_AUTH=non
    res FAIL SSH-05 "connexion par cle impossible" "$(printf '%s\n' "$o" | tail -n 2)
installer la cle : voir le PDF (la cle .pub est ajoutee dans ~/.ssh/authorized_keys du serveur)"
    res SKIP SSH-06 "ignore (connexion par cle indisponible)"
  fi

  local f ud
  ud="tp_inexistant_$$"
  o="$(ssh -n "${SSH_O[@]}" -p "$SSH_PORT" -o PreferredAuthentications=publickey "$ud@$SERVER_IP" true 2>&1)"
  if printf '%s' "$o" | grep -qi 'permission denied'; then
    res PASS SSH-07 "un compte inexistant est refuse (Permission denied)"
  else
    res FAIL SSH-07 "le compte inexistant $ud n'est pas refuse comme prevu" "$o"
  fi

  if ssh_auth_ok && have scp; then
    f="$TMP/aller.txt"; head -c 3000 /dev/urandom | base64 > "$f"
    local r="/tmp/tp_tests_$$_$RANDOM"
    if scp -q "${SSH_O[@]}" -P "$SSH_PORT" "$f" "$SSH_USER@$SERVER_IP:$r" 2>/dev/null \
       && scp -q "${SSH_O[@]}" -P "$SSH_PORT" "$SSH_USER@$SERVER_IP:$r" "$TMP/retour.txt" 2>/dev/null \
       && cmp -s "$f" "$TMP/retour.txt"; then
      res PASS SSH-08 "scp aller-retour : le fichier revient identique ($(sha256sum "$f" | cut -c1-12)...)"
    else
      res FAIL SSH-08 "scp aller-retour en echec" "verifier les droits d'ecriture dans /tmp du serveur"
    fi
    sshx "rm -f '$r'" >/dev/null 2>&1
  else
    res SKIP SSH-08 "scp ignore (connexion par cle indisponible)"
  fi

  if ssh_auth_ok; then
    local lp code page
    lp="$(free_port 18080)"
    if open_tunnel "$lp" localhost 80; then
      code="$(curl -s -o "$TMP/page.html" -m 6 -w '%{http_code}' "http://127.0.0.1:$lp/" 2>/dev/null)"
      page="$(sed 's/<[^>]*>//g' "$TMP/page.html" 2>/dev/null | tr -s ' \n' ' ' | cut -c1-70)"
      if [ "$code" = 200 ]; then res PASS SSH-09 "tunnel -L $lp:localhost:80 : le serveur web repond (HTTP 200)" "page : $page"
      else res FAIL SSH-09 "tunnel ouvert mais le serveur web ne repond pas (HTTP $code)" "serveur : systemctl status apache2 ; ss -tln | grep :80"; fi
    else
      res FAIL SSH-09 "le tunnel -L $lp:localhost:80 ne s'ouvre pas" "serveur : AllowTcpForwarding interdit dans sshd_config ?"
    fi
    close_tunnel

    lp="$(free_port 13307)"
    if open_tunnel "$lp" localhost 3306; then
      b="$(tcp_read 127.0.0.1 "$lp" 3 60 -N)"
      if printf '%s' "$b" | grep -qiE 'mariadb|mysql'; then
        v="$(printf '%s' "$b" | grep -oE '([0-9]+\.){2}[0-9]+-(([0-9]+\.){2}[0-9]+-)?MariaDB' | head -n 1)"
        [ -n "$v" ] || v="$(printf '%s' "$b" | tr -s '.' ' ' | cut -c1-60)"
        res PASS SSH-10 "tunnel -L $lp:localhost:3306 : MariaDB repond a travers SSH" "salutation du serveur : $v"
      else
        res WARN SSH-10 "le tunnel est ouvert mais la reponse ne ressemble pas a MariaDB" "recu : $b"
      fi
      if [ -n "$DB_USER" ] && [ -n "$DB_PASS" ] && { have mariadb || have mysql; }; then
        local cli=mariadb; have mariadb || cli=mysql
        o="$(MYSQL_PWD="$DB_PASS" "$cli" -h 127.0.0.1 -P "$lp" -u "$DB_USER" "$DB_NAME" -e 'SELECT * FROM etudiants;' 2>&1)"
        if [ $? -eq 0 ]; then res PASS SSH-10b "requete SQL a travers le tunnel (base $DB_NAME)" "$o"
        else res FAIL SSH-10b "requete SQL refusee" "$(printf '%s' "$o" | head -n 2)"; fi
      else
        res SKIP SSH-10b "requete SQL ignoree" "definir DB_USER et DB_PASS (variables d'environnement) pour la lancer"
      fi
    else
      res FAIL SSH-10 "le tunnel -L $lp:localhost:3306 ne s'ouvre pas"
    fi
    close_tunnel
  else
    res SKIP SSH-09 "tunnel vers le serveur web ignore (connexion par cle indisponible)"
    res SKIP SSH-10 "tunnel vers MariaDB ignore (connexion par cle indisponible)"
  fi

  if tcp_open "$SERVER_IP" 3306 3; then
    res FAIL SSH-11 "MariaDB repond directement sur $SERVER_IP:3306" "il ne devrait ecouter que sur 127.0.0.1 (le tunnel SSH est le seul acces)"
  else
    res PASS SSH-11 "MariaDB n'est pas joignable directement (3306 ferme) : seul le tunnel y donne acces"
  fi
}

# ============================================================================= GROUPE VNC / noVNC
test_vnc() {
  title "VNC / noVNC : ${VNC_HOST:-?} (ports $VNC_PORT et $NOVNC_PORT)"
  if [ -z "$VNC_HOST" ]; then res SKIP VNC-00 "machine VNC non donnee" "option -s ou --vnc-hote"; return; fi
  local b h

  if tcp_open "$VNC_HOST" "$VNC_PORT" 4; then
    res PASS VNC-01 "port VNC $VNC_PORT/tcp ouvert"
    b="$(tcp_read "$VNC_HOST" "$VNC_PORT" 3 12 | sed 's/\.*$//')"
    case "$b" in
      RFB\ 00[0-9].[0-9][0-9][0-9]) res PASS VNC-02 "banniere du protocole VNC : $b" ;;
      *) res FAIL VNC-02 "banniere inattendue : '$b'" "ce port n'est pas un serveur VNC (RFB) ?" ;;
    esac
  else
    res WARN VNC-01 "port VNC $VNC_PORT/tcp ferme" "VNC non installe ici, ecoute en local seulement (localhost=yes) ou filtre ; serveur : ss -ltn | grep $VNC_PORT"
    res SKIP VNC-02 "banniere VNC ignoree"
  fi

  if tcp_open "$VNC_HOST" "$NOVNC_PORT" 4; then
    res PASS VNC-03 "port noVNC $NOVNC_PORT/tcp ouvert"
    if have curl; then
      h="$(curl -sI -m 6 "http://$VNC_HOST:$NOVNC_PORT/vnc.html" 2>/dev/null | tr -d '\r')"
      if printf '%s' "$h" | head -n 1 | grep -q ' 200'; then
        res PASS VNC-04 "page noVNC servie : $(printf '%s' "$h" | head -n 1)" "$(printf '%s\n' "$h" | grep -i '^server:' | head -n 1)"
      else
        res FAIL VNC-04 "vnc.html non servie" "$(printf '%s' "$h" | head -n 1)"
      fi
      h="$(curl -s -i -m 3 -H 'Connection: Upgrade' -H 'Upgrade: websocket' -H 'Sec-WebSocket-Version: 13' \
            -H 'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==' "http://$VNC_HOST:$NOVNC_PORT/websockify" 2>/dev/null | head -n 1 | tr -d '\r')"
      case "$h" in
        *" 101"*) res PASS VNC-05 "websockify accepte la poignee de main WebSocket : $h" ;;
        *)        res WARN VNC-05 "pas de reponse 101 sur /websockify" "recu : '${h:-rien}'" ;;
      esac
    else
      res SKIP VNC-04 "curl absent"; res SKIP VNC-05 "curl absent"
    fi
  else
    res WARN VNC-03 "port noVNC $NOVNC_PORT/tcp ferme" "serveur : systemctl status novnc ; ss -ltn | grep $NOVNC_PORT"
    res SKIP VNC-04 "page noVNC ignoree"; res SKIP VNC-05 "WebSocket ignore"
  fi

  if [ "$VNC_HOST" = "$SERVER_IP" ] && ssh_auth_ok; then
    local lp; lp="$(free_port 15902)"
    if open_tunnel "$lp" localhost "$VNC_PORT"; then
      b="$(tcp_read 127.0.0.1 "$lp" 3 12 | sed 's/\.*$//')"
      case "$b" in
        RFB*) res PASS VNC-06 "tunnel SSH -L $lp:localhost:$VNC_PORT : banniere $b a travers le tunnel" ;;
        *)    res FAIL VNC-06 "tunnel ouvert mais pas de banniere VNC" "recu : '$b'" ;;
      esac
    else
      res FAIL VNC-06 "le tunnel -L $lp:localhost:$VNC_PORT ne s'ouvre pas"
    fi
    close_tunnel
  else
    res SKIP VNC-06 "tunnel SSH vers VNC ignore" "il faut que VNC soit sur le serveur SSH et que la connexion par cle fonctionne"
  fi
}

# ============================================================================= GROUPE RDP
test_rdp() {
  title "RDP : ${RDP_HOST:-?} (port $RDP_PORT)"
  if [ -z "$RDP_HOST" ]; then res SKIP RDP-00 "machine RDP non donnee" "option -s ou --rdp-hote"; return; fi
  if tcp_open "$RDP_HOST" "$RDP_PORT" 4; then
    res PASS RDP-01 "port RDP $RDP_PORT/tcp ouvert"
  else
    res FAIL RDP-01 "port RDP $RDP_PORT/tcp ferme ou filtre" "PC hote : VBoxManage controlvm \"Ubuntu 26.04\" vrde on ; netstat -ano | findstr :$RDP_PORT ; pare-feu Windows"
    res SKIP RDP-02 "sonde RDP ignoree"; return
  fi
  local hex; hex="$(rdp_probe "$RDP_HOST" "$RDP_PORT")"
  if printf '%s' "$hex" | grep -qE '^0300[0-9a-f]{4}0ed0'; then
    res PASS RDP-02 "le serveur repond a la demande de connexion RDP (X.224 Connection Confirm)" "debut de la reponse : $(printf '%s' "$hex" | cut -c1-24)"
  elif [ -n "$hex" ]; then
    res WARN RDP-02 "le port repond mais pas comme un serveur RDP" "debut de la reponse : $(printf '%s' "$hex" | cut -c1-24)"
  else
    res WARN RDP-02 "aucune reponse a la sonde RDP" "le service attend peut-etre un protocole different, ou la connexion a ete coupee"
  fi
}

# ============================================================================= GROUPE DNS
d()  { dig +time=2 +tries=1 +short "$@" 2>/dev/null | grep -v '^;;'; }     # +short affiche quand meme ";; communications error" : on les retire
qt() { dig +time=3 +tries=2 "$@" 2>/dev/null | sed -n 's/^;; Query time: \([0-9]*\) msec.*/\1/p'; }
soa_serial() { d @"$1" "$DOMAIN" SOA | awk '{print $3}'; }

test_dns() {
  title "DNS (BIND9) : ns1 $DNS1, ns2 $DNS2, domaine $DOMAIN"
  if ! have dig; then res SKIP DNS-00 "dig absent" "sudo apt install dnsutils (ou --installer)"; return; fi
  if ! ip -4 -o addr show 2>/dev/null | awk '{print $4}' | grep -q "^$LAB_PREFIX"; then
    if ! d @"$DNS1" "$DOMAIN" SOA | grep -q .; then
      res SKIP DNS-00 "ce client n'a aucune adresse en ${LAB_PREFIX}x et ns1 ne repond pas" \
          "relier le client au reseau du laboratoire (voir le PDF) ; les tests DNS/DHCP exigent ce reseau"
      return
    fi
  fi
  local soa; soa="$(d @"$DNS1" "$DOMAIN" SOA)"
  if [ -z "$soa" ]; then
    res FAIL DNS-00 "ns1 ($DNS1) ne repond pas aux requetes" "serveur : systemctl status named ; sudo ufw status numbered (le LAN doit etre autorise sur 53)"
    return
  fi
  res PASS DNS-00 "ns1 repond ($DNS1)"

  case "$soa" in *"ns1.$DOMAIN. admin.$DOMAIN."*) res PASS DNS-01 "SOA correct" "$soa" ;;
                 *) res FAIL DNS-01 "SOA inattendu" "$soa" ;; esac

  local o; o="$(d @"$DNS1" "$DOMAIN" NS)"
  if printf '%s' "$o" | grep -q "ns1.$DOMAIN." && printf '%s' "$o" | grep -q "ns2.$DOMAIN."; then
    res PASS DNS-02 "NS : ns1 et ns2"; else res FAIL DNS-02 "NS inattendus" "$o"; fi

  o="$(d @"$DNS1" "$DOMAIN" MX)"
  [ "$o" = "10 srv-web.$DOMAIN." ] && res PASS DNS-03 "MX : $o" || res FAIL DNS-03 "MX inattendu" "$o"

  o="$(d @"$DNS1" "$DOMAIN" TXT)"
  [ "$o" = '"v=spf1 mx -all"' ] && res PASS DNS-04 "TXT : $o" || res FAIL DNS-04 "TXT inattendu" "$o"

  local pair name exp got n=0 bad=""
  for pair in ns1:192.168.10.10 ns2:192.168.10.11 dhcp:192.168.10.5 srv-web:192.168.10.20 client1:192.168.10.30; do
    name="${pair%%:*}"; exp="${pair#*:}"; got="$(d @"$DNS1" "$name.$DOMAIN" A)"
    if [ "$got" = "$exp" ]; then n=$((n+1)); else bad="$bad $name:'$got'(attendu $exp)"; fi
  done
  [ "$n" -eq 5 ] && res PASS DNS-05 "5 enregistrements A corrects (ns1, ns2, dhcp, srv-web, client1)" || res FAIL DNS-05 "$n/5 enregistrements A corrects" "$bad"

  n=0; bad=""
  for name in ssh novnc; do
    got="$(d @"$DNS1" "$name.$DOMAIN" CNAME)"
    if [ "$got" = "srv-web.$DOMAIN." ] && d @"$DNS1" "$name.$DOMAIN" A | grep -q '^192.168.10.20$'; then n=$((n+1)); else bad="$bad $name:'$got'"; fi
  done
  [ "$n" -eq 2 ] && res PASS DNS-06 "alias ssh et novnc -> srv-web (192.168.10.20)" || res FAIL DNS-06 "$n/2 alias corrects" "$bad"

  n=0; bad=""
  for pair in 5:dhcp 10:ns1 11:ns2 20:srv-web; do
    got="$(d @"$DNS1" -x "${LAB_PREFIX}${pair%%:*}")"
    if [ "$got" = "${pair#*:}.$DOMAIN." ]; then n=$((n+1)); else bad="$bad ${LAB_PREFIX}${pair%%:*}:'$got'"; fi
  done
  [ "$n" -eq 4 ] && res PASS DNS-07 "zone inverse : 4 PTR corrects (.5 .10 .11 .20)" || res FAIL DNS-07 "$n/4 PTR corrects" "$bad"

  if dig +time=2 +tries=1 @"$DNS1" "inconnu.$DOMAIN" A 2>/dev/null | grep -q 'status: NXDOMAIN'; then
    res PASS DNS-08 "un nom inexistant donne NXDOMAIN"; else res FAIL DNS-08 "pas de NXDOMAIN pour un nom inexistant"; fi

  if dig +tcp +time=2 +tries=1 +short @"$DNS1" "$DOMAIN" SOA 2>/dev/null | grep -q .; then
    res PASS DNS-09 "requete en TCP acceptee (en plus de l'UDP)"; else res FAIL DNS-09 "requete TCP sans reponse" "pare-feu : 53/tcp doit etre autorise pour le LAN"; fi

  local t1 t2
  if d @"$DNS1" www.wikipedia.org A | grep -q .; then
    t1="$(qt @"$DNS1" www.wikipedia.org A)"; t2="$(qt @"$DNS1" www.wikipedia.org A)"
    if [ -n "$t1" ] && [ -n "$t2" ] && { [ "$t2" -le "$t1" ] || [ "$t2" -le 20 ]; }; then
      res PASS DNS-10 "recursion et cache : meme requete en ${t1} ms puis ${t2} ms"
    else
      res WARN DNS-10 "recursion : reponse obtenue mais le cache n'est pas net" "durees : ${t1:-?} ms puis ${t2:-?} ms"
    fi
  else
    res WARN DNS-10 "www.wikipedia.org non resolu par ns1" "ns1 a-t-il acces a Internet ? (redirecteurs 1.1.1.1 / 8.8.8.8)"
  fi

  if [ "$DNS2" = none ]; then
    res SKIP DNS-11 "ns2 non teste (--dns2 none)"
  else
    local s1 s2
    got="$(d @"$DNS2" srv-web."$DOMAIN" A)"
    if [ "$got" = 192.168.10.20 ]; then
      res PASS DNS-11 "ns2 ($DNS2) repond : srv-web = $got"
      s1="$(soa_serial "$DNS1")"; s2="$(soa_serial "$DNS2")"
      [ "$s1" = "$s2" ] && res PASS DNS-12 "ns1 et ns2 ont le meme serial ($s1)" || res WARN DNS-12 "serials differents : ns1=$s1 ns2=$s2" "transfert en cours ? serveur ns2 : journalctl -u named | grep transfer"
      if dig +time=2 +tries=1 @"$DNS2" www.wikipedia.org A 2>/dev/null | grep -q 'status: REFUSED'; then
        res PASS DNS-13 "ns2 refuse la recursion (secondaire, faisant autorite seulement)"
      else
        res WARN DNS-13 "ns2 ne repond pas REFUSED a une requete recursive"
      fi
    else
      res FAIL DNS-11 "ns2 ($DNS2) ne repond pas comme prevu" "reponse : '$got'"
      res SKIP DNS-12 "serials non compares"; res SKIP DNS-13 "recursion ns2 non testee"
    fi
  fi

  n="$(dig +time=3 +tries=1 @"$DNS1" "$DOMAIN" AXFR 2>/dev/null | grep -c 'IN[[:space:]]*SOA')"
  [ "$n" -lt 2 ] && res PASS DNS-14 "transfert de zone (AXFR) refuse sans cle" || res FAIL DNS-14 "AXFR accepte sans cle TSIG !" "allow-transfer doit etre limite a la cle transfer-key"

  local kf=""
  if [ -n "$TSIG_KEY_FILE" ] && [ -r "$TSIG_KEY_FILE" ]; then
    kf="$TSIG_KEY_FILE"
  elif [ -n "$TSIG_SECRET" ]; then
    ( umask 077; printf 'key "%s" {\n  algorithm hmac-sha256;\n  secret "%s";\n};\n' "$TSIG_NAME" "$TSIG_SECRET" > "$TMP/tsig.key" )
    kf="$TMP/tsig.key"
  fi
  if [ -n "$kf" ]; then
    o="$(dig +time=3 +tries=1 -k "$kf" @"$DNS1" "$DOMAIN" AXFR 2>&1 | grep -v '<<>>')"
    n="$(printf '%s\n' "$o" | grep -c 'IN[[:space:]]*SOA')"
    if [ "$n" -ge 2 ]; then
      res PASS DNS-15 "AXFR accepte avec la cle TSIG $TSIG_NAME" "$(printf '%s\n' "$o" | grep -E 'XFR size' | head -n 1)"
    else
      res FAIL DNS-15 "AXFR refuse malgre la cle" "$(printf '%s\n' "$o" | grep -iE 'failed|tsig|refused|notauth' | head -n 2)"
    fi
  else
    res SKIP DNS-15 "AXFR avec cle non teste" "definir TSIG_KEY_FILE=fichier ou TSIG_SECRET=... (variable d'environnement)"
  fi

  n=0; bad=""; mute=""
  for got in "$DNS1" "$DNS2"; do
    [ "$got" = none ] && continue
    o="$(d @"$got" version.bind CH TXT)"
    if [ "$o" = '"none"' ]; then n=$((n+1)); elif [ -z "$o" ]; then mute="$mute $got"; else bad="$bad $got:$o"; fi
  done
  if [ -n "$bad" ]; then res FAIL DNS-16 "version de BIND visible" "$bad"
  elif [ -n "$mute" ]; then res WARN DNS-16 "version non verifiable : pas de reponse de$mute" "versions masquees sur les serveurs qui ont repondu : $n"
  else res PASS DNS-16 "version de BIND masquee (\"none\") sur $n serveur(s)"; fi

  got="$(getent hosts "srv-web" 2>/dev/null | awk '{print $1}' | head -n 1)"
  if [ "$got" = 192.168.10.20 ]; then
    res PASS DNS-17 "le client resout le nom court srv-web ($got) : resolveur et domaine de recherche venus du DHCP"
  else
    res WARN DNS-17 "nom court srv-web non resolu par le systeme du client" "le client n'utilise pas ns1/ns2 ou n'a pas le domaine de recherche $DOMAIN (voir le test DHCP)"
  fi
}

# ============================================================================= GROUPE DHCP
test_dhcp() {
  title "DHCP (Kea) : serveur attendu $DHCP_SERVER, reseau ${LAB_PREFIX}0/24"
  if ! have nmap; then res SKIP DHCP-00 "nmap absent" "sudo apt install nmap (ou --installer)"; return; fi
  local iface="$DHCP_IFACE"
  [ -n "$iface" ] || iface="$(ip -4 -o addr show 2>/dev/null | awk -v p="$LAB_PREFIX" 'index($4,p)==1 {print $2; exit}')"
  if [ -z "$iface" ]; then
    res SKIP DHCP-00 "aucune interface sur ${LAB_PREFIX}0/24" "indiquer l'interface reliee au reseau du lab : -I enp0s8"
    return
  fi
  if ! ip link show "$iface" >/dev/null 2>&1; then res FAIL DHCP-00 "interface $iface introuvable"; return; fi
  res PASS DHCP-01 "interface utilisee pour la decouverte DHCP : $iface"

  local SUDO=""
  if [ "$(id -u)" -ne 0 ]; then
    SUDO=sudo
    if ! sudo -n true 2>/dev/null; then      # sudo sans mot de passe ? sinon on le demande (sudo -v ignore NOPASSWD)
      out "           (nmap envoie un DHCPDISCOVER en broadcast : sudo demande votre mot de passe)"
      sudo -v || { res SKIP DHCP-02 "droits administrateur refuses"; return; }
    fi
  fi
  local raw; raw="$($SUDO nmap --script broadcast-dhcp-discover -e "$iface" 2>&1)"
  local ips srvs
  ips="$(printf '%s\n' "$raw" | sed -n 's/.*IP Offered: *//p')"
  srvs="$(printf '%s\n' "$raw" | sed -n 's/.*Server Identifier: *//p' | tr -d ' \r')"
  if [ -z "$ips" ]; then
    res FAIL DHCP-02 "aucune offre DHCP recue en reponse au DISCOVER" \
        "serveur : systemctl status kea-dhcp4-server ; sudo ss -lunp | grep ':67 ' ; meme reseau ?
$(printf '%s\n' "$raw" | grep -iE 'error|failed|root|permission' | head -n 2)"
    return
  fi
  res PASS DHCP-02 "DISCOVER envoye, OFFER recu : adresse proposee $(printf '%s' "$ips" | head -n 1)" \
      "$(printf '%s\n' "$raw" | grep -E 'IP Offered|Server Identifier|Subnet Mask|Router|Domain Name|Lease Time' | sed 's/^|[ _]*//' | head -n 8)"
  if printf '%s\n' "$srvs" | grep -qx "$DHCP_SERVER"; then
    res PASS DHCP-03 "l'offre vient bien du serveur Kea attendu ($DHCP_SERVER)"
  else
    res WARN DHCP-03 "serveur DHCP different de $DHCP_SERVER" "reponse de : $(printf '%s' "$srvs" | tr '\n' ' ') ; un autre serveur DHCP (box) repond-il sur ce reseau ?"
  fi
  if printf '%s\n' "$ips" | grep -q "^$LAB_PREFIX"; then
    res PASS DHCP-04 "l'adresse proposee est dans ${LAB_PREFIX}0/24"
  else
    res FAIL DHCP-04 "adresse proposee hors du reseau du lab" "$(printf '%s' "$ips" | tr '\n' ' ')"
  fi
  if printf '%s\n' "$raw" | grep -q "Domain Name: *$DOMAIN\$"; then
    res PASS DHCP-05 "le domaine annonce par le DHCP est $DOMAIN"
  else
    res WARN DHCP-05 "domaine annonce different de $DOMAIN (ou non annonce)" "$(printf '%s\n' "$raw" | grep -E 'Domain Name:' | sed 's/^|[ _]*//' | head -n 1)"
  fi
}

# ============================================================================= programme principal
out "Tests clients - $(date '+%d/%m/%Y %H:%M:%S') - client : $(hostname) ($(ip -4 -o addr show scope global 2>/dev/null | awk '{print $4}' | tr '\n' ' '))"
out "Serveur : ${SERVER_IP:-?}   Groupes : $TESTS   Journal : $LOG"
check_tools

want ssh  && test_ssh
want vnc  && test_vnc
want rdp  && test_rdp
want dns  && test_dns
want dhcp && test_dhcp

title "RESULTAT"
out "  ${G}OK${Z} : $N_PASS    ${R}ECHEC${Z} : $N_FAIL    ${Y}ATTENTION${Z} : $N_WARN    ${C}IGNORES${Z} : $N_SKIP"
out ""
out "A faire a la main (voir le PDF) :"
out "  - VNC graphique : vncviewer IP:2   et   navigateur http://IP:$NOVNC_PORT/vnc.html"
out "  - RDP : remmina, ou xfreerdp3 /v:IP:$RDP_PORT /cert:ignore"
out "  - DHCP : reservation par adresse MAC, cycle DORA capture avec tshark"
out "  - DNS : source hors LAN bloquee par ufw (dig -b), journaux du serveur"
out "Journal enregistre dans : $LOG"
[ "$N_FAIL" -eq 0 ]
