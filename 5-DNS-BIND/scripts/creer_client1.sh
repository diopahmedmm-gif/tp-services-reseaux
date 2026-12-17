#!/bin/bash
# creer_client1.sh - recree "client1", le poste client simule sur ns1 (Ubuntu) : un namespace reseau
# relie au pont br-lab par une paire veth, qui obtient son adresse du serveur Kea par DHCP.
# A lancer avec sudo. Le namespace ne survit pas a un redemarrage de la VM : relancer ce script.
# NB : ces commandes sont celles executees a la main pendant le TP ; le script a ete rejoue tel quel le 15 decembre, apres un redemarrage de la VM.
set -e
ip netns del client1 2>/dev/null || true
ip link del veth-br1 2>/dev/null || true
ip netns add client1
ip link add veth-c1 type veth peer name veth-br1
ip link set veth-br1 master br-lab
ip link set veth-br1 up
ip link set veth-c1 netns client1
ip netns exec client1 ip link set lo up
ip netns exec client1 ip link set veth-c1 address 02:00:00:10:00:30   # MAC reservee dans Kea (192.168.10.30)
ip netns exec client1 ip link set veth-c1 up
mkdir -p /etc/netns/client1
# dhcpcd : le client dhclient est confine par AppArmor, et le hook systemd-resolved n'existe pas dans le namespace
ip netns exec client1 dhcpcd -4 -q --nohook resolv.conf --nohook hostname --nohook ntp.conf --nohook yp.conf veth-c1
sleep 6
# resolv.conf du namespace ecrit a partir des options DHCP recues
BAIL="$(ip netns exec client1 dhcpcd -4 -U veth-c1)"
DNS="$(echo "$BAIL" | sed -n 's/^domain_name_servers=//p' | tr -d "'")"
DOM="$(echo "$BAIL" | sed -n 's/^domain_search=//p' | tr -d "'")"
{ echo "search $DOM"; for ns in $DNS; do echo "nameserver $ns"; done; } > /etc/netns/client1/resolv.conf
ip netns exec client1 ip -br a show veth-c1
cat /etc/netns/client1/resolv.conf
