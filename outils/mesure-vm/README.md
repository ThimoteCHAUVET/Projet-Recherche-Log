# Banc de mesure dans nos VM (protocole v2)

Ce dossier contient tout ce qu'il faut pour monter le banc et lancer les essais du protocole v2
(cahier de Yassine, p. 05). Les versions et les sources de chaque réglage sont dans
`references/wazuh-4.14.11.md`.

| Fichier | Rôle | Où il tourne |
|---|---|---|
| `gen.py` | écrit les lignes numérotées dans le fichier surveillé et tient la vérité terrain (`sent.csv`) | poste |
| `essai.sh` | lance un essai complet : remise à zéro, panne, collecte, analyse | poste (root) |
| `serie.sh` | enchaîne les essais d'une série dans l'ordre tiré au sort | poste (root) |
| `suivi_journal.py` | horodate à la milliseconde chaque ligne du journal de l'agent | poste (lancé par `essai.sh`) |
| `analyse.py` | calcule toutes les mesures d'un essai | poste ou n'importe quel PC (Python 3, sans dépendance) |
| `synthese.py` | regroupe les essais par scénario (médiane, min, max) | idem |
| `kpi.py` | exporte tous les indicateurs en CSV, trace les graphiques et écrit `rapport.html` | idem (matplotlib pour les graphiques) |
| `versions.sh` | relève les versions du poste | poste |
| `banc-manager.sh` | les seules commandes que le poste peut lancer sur le manager (via ssh + sudo) | manager |
| `scenarios.tsv` | la liste des scénarios et leurs réglages | |
| `config/` | modèles de configuration de l'agent, exemple de `banc.conf`, logrotate | |

Pour monter le banc sous VMware Workstation Pro sans passer par l'interface, voir `vmware/README.md`.

Toutes les commandes ci-dessous sont à lancer en root (`sudo -i`), sauf mention contraire.
Noter dans le cahier chaque commande lancée et chaque écart à cette procédure.

## 0. Hôte et hyperviseur

- Un PC x86_64 avec la virtualisation activée dans le BIOS, au moins 12 Go de RAM libres (8 Go pour le manager, 2 Go pour le poste).
- VirtualBox (noter la version exacte : `VBoxManage --version`).
- Pendant une série, ne rien faire d'autre sur le PC (charge de l'hôte = biais).

Réseau : deux cartes par VM.

| Carte | Mode | Usage |
|---|---|---|
| 1 | NAT | installation des paquets seulement, **câble débranché pendant les mesures** |
| 2 | réseau interne `banc-wazuh` | le banc : manager `10.10.10.10/24`, poste `10.10.10.20/24` |

## 1. VM manager (OVA Wazuh 4.14.11)

Sur l'hôte :

```
# télécharger https://packages.wazuh.com/4.x/vm/wazuh-4.14.11.ova
# et https://packages.wazuh.com/4.x/checksums/wazuh/4.14.11/wazuh-4.14.11.ova.sha512, puis vérifier :
sha512sum -c wazuh-4.14.11.ova.sha512          # (sous Windows : certutil -hashfile wazuh-4.14.11.ova SHA512)
VBoxManage import wazuh-4.14.11.ova --vsys 0 --vmname manager-4.14.11
VBoxManage modifyvm manager-4.14.11 --cpus 4 --memory 8192 --graphicscontroller vmsvga --rtcuseutc on
VBoxManage modifyvm manager-4.14.11 --nic1 nat --nic2 intnet --intnet2 banc-wazuh
VBoxManage startvm manager-4.14.11
```

Dans la VM (connexion `wazuh-user` / `wazuh`, puis `sudo -i`) :

```
passwd wazuh-user                                  # la doc demande de changer les mots de passe par défaut
timedatectl set-timezone UTC
ip -br link                                        # repérer le nom de la 2e carte (souvent enp0s8)
cat > /etc/systemd/network/20-banc.network <<'EOF'
[Match]
Name=enp0s8
[Network]
Address=10.10.10.10/24
EOF
systemctl restart systemd-networkd && ip -br addr
```

Archivage de tous les événements (doc « Event logging ») : dans `/var/ossec/etc/ossec.conf`, section `<global>`,
mettre `<logall_json>yes</logall_json>`. Puis dans `/etc/filebeat/filebeat.yml`, passer `archives: enabled:` à `true`.

```
systemctl restart wazuh-manager filebeat
grep -o '<logall_json>[a-z]*</logall_json>' /var/ossec/etc/ossec.conf
```

Changer les mots de passe du dashboard et de l'indexeur avec l'outil de la doc Wazuh (« Password management »).

Horloge : le manager sert de référence de temps au poste (réseau isolé, pas d'accès à Internet).

```
cat >> /etc/chrony.conf <<'EOF'
# banc : le manager sert d'horloge de référence au poste
local stratum 10
allow 10.10.10.0/24
EOF
systemctl restart chronyd && chronyc tracking
```

Script d'aide pour le poste (copier `banc-manager.sh` dans la VM, par exemple avec `scp` depuis le poste plus tard) :

```
install -m 0755 -o root -g root banc-manager.sh /usr/local/sbin/banc-manager.sh
echo 'wazuh-user ALL=(root) NOPASSWD: /usr/local/sbin/banc-manager.sh' > /etc/sudoers.d/banc
chmod 0440 /etc/sudoers.d/banc && visudo -c
/usr/local/sbin/banc-manager.sh versions           # recopier la sortie dans le cahier (version du noyau comprise)
```

Ne jamais lancer `dnf upgrade` sur cette VM : les versions doivent rester celles relevées.

## 2. VM poste (Ubuntu Server 24.04.5, noyau 6.8.0-149-generic)

Sur l'hôte : nouvelle VM `poste-01`, Ubuntu 64 bits, 2 vCPU, 2048 Mo, disque 20 Go,
ISO `ubuntu-24.04.5-live-server-amd64.iso` (vérifier sa somme SHA256 avec le fichier `SHA256SUMS` de releases.ubuntu.com).

```
VBoxManage modifyvm poste-01 --rtcuseutc on --nic1 nat --nic2 intnet --intnet2 banc-wazuh
# si les additions invitées sont installées, empêcher VirtualBox de recaler l'horloge :
VBoxManage setextradata poste-01 "VBoxInternal/Devices/VMMDev/0/Config/GetHostTimeDisabled" 1
```

Installation : « Ubuntu Server » (pas la version minimisée), nom d'hôte `poste-01`, OpenSSH coché, aucun snap supplémentaire.

Dans la VM, en root :

```
timedatectl set-timezone UTC
systemctl disable --now unattended-upgrades.service apt-daily.timer apt-daily-upgrade.timer

# Noyau GA 6.8 (24.04.5 peut installer le noyau HWE 7.0)
apt-get update
apt-get install -y linux-generic linux-image-6.8.0-149-generic linux-modules-6.8.0-149-generic
reboot                                             # choisir 6.8.0-149-generic dans GRUB si besoin
uname -r                                           # doit afficher 6.8.0-149-generic
apt-get purge -y linux-generic-hwe-24.04 2>/dev/null; apt-get autoremove -y
apt-mark hold linux-generic linux-image-generic linux-headers-generic linux-image-6.8.0-149-generic
```

Si `linux-image-6.8.0-149-generic` n'est plus proposé le jour de l'installation, prendre la version que
`apt-cache policy linux-image-generic` propose, la noter dans le cahier, et utiliser la même pour tout le projet.

Outils et agent (doc « Installing Wazuh agents on Linux », version fixée) :

```
apt-get install -y gnupg apt-transport-https curl chrony nftables python3 openssh-client logrotate
curl -s https://packages.wazuh.com/key/GPG-KEY-WAZUH | gpg --no-default-keyring --keyring gnupg-ring:/usr/share/keyrings/wazuh.gpg --import && chmod 644 /usr/share/keyrings/wazuh.gpg
echo "deb [signed-by=/usr/share/keyrings/wazuh.gpg] https://packages.wazuh.com/4.x/apt/ stable main" > /etc/apt/sources.list.d/wazuh.list
apt-get update
apt-cache policy wazuh-agent                       # vérifier que 4.14.11-1 est proposé
WAZUH_MANAGER="10.10.10.10" WAZUH_AGENT_NAME="poste-01" apt-get install -y wazuh-agent=4.14.11-1
echo "wazuh-agent hold" | dpkg --set-selections
sed -i "s/^deb /#deb /" /etc/apt/sources.list.d/wazuh.list && apt-get update
```

Réseau du banc (`/etc/netplan/60-banc.yaml`, nom de carte à vérifier avec `ip -br link`) :

```
cat > /etc/netplan/60-banc.yaml <<'EOF'
network:
  version: 2
  ethernets:
    enp0s8:
      addresses: [10.10.10.20/24]
EOF
chmod 600 /etc/netplan/60-banc.yaml && netplan apply && ping -c 3 10.10.10.10
```

Horloge (le poste se cale sur le manager) : dans `/etc/chrony/chrony.conf`, commenter les lignes `pool` et
`sourcedir`, puis ajouter :

```
server 10.10.10.10 iburst minpoll 4 maxpoll 6
```

```
systemctl restart chrony && sleep 60 && chronyc tracking   # "System time" doit être sous la milliseconde
```

Enrôlement et premier démarrage de l'agent :

```
systemctl daemon-reload && systemctl enable --now wazuh-agent
grep -E '\(4102\)|ERROR' /var/ossec/logs/ossec.log | tail
```

Le banc :

```
mkdir -p /root/banc && cp -r outils/mesure-vm/* /root/banc/     # depuis une copie du dépôt
cp /root/banc/config/banc.conf.exemple /root/banc/banc.conf
chmod +x /root/banc/*.sh /root/banc/*.py
ssh-keygen -t ed25519 -f /root/.ssh/banc_ed25519 -N ''
ssh-copy-id -i /root/.ssh/banc_ed25519.pub wazuh-user@10.10.10.10
scp -i /root/.ssh/banc_ed25519 /root/banc/banc-manager.sh wazuh-user@10.10.10.10:   # puis l'installer (partie 1)
ssh -i /root/.ssh/banc_ed25519 wazuh-user@10.10.10.10 sudo -n /usr/local/sbin/banc-manager.sh is-active   # doit afficher "active"
/root/banc/versions.sh                             # recopier la sortie dans le cahier
```

## 3. Instantanés et isolement

Une fois les deux VM prêtes, l'agent connecté et le banc testé :

```
VBoxManage controlvm manager-4.14.11 acpipowerbutton ; VBoxManage controlvm poste-01 acpipowerbutton
VBoxManage snapshot manager-4.14.11 take base-v2 --description "OVA 4.14.11, logall_json, chrony, banc-manager.sh"
VBoxManage snapshot poste-01 take base-v2 --description "Ubuntu 24.04.5, noyau 6.8.0-149, agent 4.14.11-1, banc"
```

Avant chaque série : restaurer les deux instantanés, démarrer les VM, **débrancher la carte NAT**, attendre 5 min
(chrony et connexion de l'agent), vérifier `chronyc tracking` sur le poste.

```
VBoxManage snapshot manager-4.14.11 restore base-v2 ; VBoxManage snapshot poste-01 restore base-v2
VBoxManage startvm manager-4.14.11 --type headless ; VBoxManage startvm poste-01 --type headless
VBoxManage controlvm manager-4.14.11 setlinkstate1 off ; VBoxManage controlvm poste-01 setlinkstate1 off
```

## 4. Lancer les essais

Un essai seul (RUN = `E10-S0-r01`, résultats dans `/root/mesures/E10-S0-r01/`) :

```
/root/banc/essai.sh S0 E10 1
```

Une série (l'ordre des scénarios est celui tiré au sort dans le protocole) :

```
/root/banc/serie.sh E11 1 S1q S4 S0 S2a S2b S2q S1a S1b
```

Lancer une série dans `tmux` ou `screen`, pour qu'elle survive à une déconnexion SSH.

Ce que contient le dossier d'un essai :

| Fichier | Contenu |
|---|---|
| `temps.env` | réglages du scénario et horodatage de chaque étape (T0, fin de panne...) |
| `sent.csv` | vérité terrain : chaque ligne écrite avec son heure et son empreinte |
| `archives.jsonl` | ce que le manager a archivé pour cet essai |
| `ossec-agent.log`, `ossec-agent-horodate.log` | journal de l'agent pendant l'essai (le second horodaté à la ms) |
| `ossec-manager.log` | journal du manager pendant l'essai |
| `ossec.conf`, `local_internal_options.conf` | configuration exacte de l'agent pendant l'essai |
| `versions-*.txt`, `chrony-*.txt` | versions et état des horloges avant et après |
| `SHA256SUMS` | empreintes des fichiers bruts, calculées avant toute analyse |
| `analyse/` | sorties de `analyse.py` (`resume.txt` à lire en premier) |

Règle du dépôt : les fichiers bruts ne sont jamais modifiés. Pour vérifier : `cd /root/mesures/<RUN> && sha256sum -c SHA256SUMS`.

Copier ensuite chaque dossier d'essai dans `results/<date>-protocole-v2/` du dépôt.

## 5. Synthèse

```
python3 /root/banc/synthese.py /root/mesures E11
```

Produit `synthese.md` (tableau à recopier dans le cahier) et `synthese.csv`.

## Tests faits avant de livrer ces outils

Le 2026-12-01, sans Wazuh : `gen.py` lancé à 200 lignes/s, puis `analyse.py` et `synthese.py` sur une sortie Wazuh
simulée (pertes, doublon, lignes tronquées et lignes avec octet nul connues d'avance) ; les chiffres attendus sont
retrouvés. `essai.sh` a tourné de bout en bout avec des commandes simulées (`systemctl`, `nft`, `ssh`, `chronyc`),
et l'intégrité (`sha256sum -c`) est bonne. Les scripts shell passent `shellcheck`.
**Rien n'a encore tourné face à un vrai Wazuh** : le premier essai E10 sert à le vérifier.
