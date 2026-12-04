# Banc du protocole v2 sous VMware Workstation Pro

Adaptation du mode d'emploi (`../README.md`) pour monter le banc sous VMware Workstation Pro au lieu de VirtualBox,
sans passer par l'interface graphique. Les choix de versions, les scripts de mesure et le déroulé des essais sont
inchangés. Les écarts au protocole v2 sont listés en bas et notés dans le cahier de Yassine (p. 06).

| Fichier | Rôle | Où il tourne |
|---|---|---|
| `banc-vmware.ps1` | importe l'OVA, crée le poste, attend l'installation, configure, prend les instantanés, lance E10, récupère les résultats | hôte Windows |
| `lancer-banc.bat` | lance `banc-vmware.ps1` d'un double-clic | hôte Windows |
| `fabriquer-seed.py` | fabrique l'ISO `CIDATA` qui porte l'installation automatique d'Ubuntu | n'importe quel PC (Python 3 + `pycdlib`) |
| `user-data.template` | configuration autoinstall d'Ubuntu Server 24.04.5 | |
| `poste-install.sh` | partie 2 du mode d'emploi, puis configuration du manager par ssh | poste (root) |
| `manager-config.sh` | partie 1 du mode d'emploi (IP du banc, `logall_json`, archives Filebeat, chrony, `banc-manager.sh`) | manager (root) |

## Préparation

Dans un dossier `Téléchargements\banc-wazuh\` (le script attend l'OVA et l'ISO dans le dossier parent, sommes vérifiées) :

- les fichiers de ce dossier ;
- `secrets\poste.txt` (mot de passe de l'utilisateur `banc` du poste) et `secrets\manager.txt` (nouveau mot de passe de `wazuh-user`) ;
- `seed-poste-01.iso`, fabriqué avec `fabriquer-seed.py user-data.template "$(openssl passwd -6 MOT_DE_PASSE)" seed-poste-01.iso`.

Puis double-cliquer sur `lancer-banc.bat`. Pendant l'installation d'Ubuntu, la fenêtre de `poste-01` peut demander
`Continue with autoinstall? (yes|no)` : taper `yes`. Suivre l'avancement dans `journal.txt` ; en cas d'échec, corriger et
relancer, le script reprend à l'étape en échec (`etat\*.ok`).

## Correspondance avec le mode d'emploi VirtualBox

| VirtualBox | VMware (ici) |
|---|---|
| `VBoxManage import` | `ovftool --lax` |
| `--rtcuseutc on` | `rtc.diffFromUTC = "0"` |
| `GetHostTimeDisabled 1` | `tools.syncTime` et `time.synchronize.*` à `FALSE` dans le `.vmx`, plus `vmware-toolbox-cmd timesync disable` dans les deux VM |
| carte 1 NAT | `ethernet0` en `nat` |
| réseau interne `banc-wazuh` | segment LAN (`ethernet1.connectionType = "pvn"`, même `pvnID` sur les deux VM) |
| `setlinkstate1 off` | `vmrun disconnectNamedDevice <vm> ethernet0` |
| `snapshot take/restore` | `vmrun snapshot` / `vmrun revertToSnapshot` |

## Écarts au protocole v2

1. Hyperviseur VMware Workstation Pro au lieu de VirtualBox (version relevée dans `journal.txt`). Le réseau virtuel n'est pas le même : la durée de détection d'une coupure et les pertes avant détection peuvent différer de ce qu'on aurait avec VirtualBox.
2. Ubuntu installé par autoinstall au lieu de l'installateur interactif, avec les mêmes choix. `open-vm-tools` est installé (VMware), avec la synchronisation d'heure coupée.
3. Noyau : au lieu de garder `linux-generic` en `hold` et de choisir le noyau dans GRUB, tous les autres noyaux et les métapaquets `linux-generic*` sont purgés et seul `6.8.0-149-generic` reste, en `hold`. Résultat identique (`uname -r`), sans dépendre de GRUB. Le détail est dans `journaux/noyau.log`.
4. Le poste configure le manager par ssh sur le réseau NAT (une seule fois, avant l'instantané) au lieu d'une saisie à la console.
5. Les mots de passe du dashboard et de l'indexeur ne sont pas changés (le banc n'a pas d'accès réseau pendant les mesures). Celui de `wazuh-user` est changé.
