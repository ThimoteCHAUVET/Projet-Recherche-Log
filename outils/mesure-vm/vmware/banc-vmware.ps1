# Monte le banc du protocole v2 sous VMware Workstation Pro et lance E10, sans clic dans l'interface.
# A lancer sur l'hote Windows avec lancer-banc.bat (double-clic). Reprend la ou il s'est arrete :
# chaque etape terminee laisse un fichier etat\<etape>.ok dans le dossier de travail.
#
#   lancer-banc.bat                -> toutes les etapes restantes
#   lancer-banc.bat -Etape e10     -> une seule etape (import, poste, installation, config, instantane, e10, recuperation)
param([string]$Etape = "")

$ErrorActionPreference = "Stop"
$W      = Split-Path -Parent $MyInvocation.MyCommand.Path          # dossier de travail (Telechargements\banc-wazuh)
$Dl     = Split-Path -Parent $W
$VMW    = "C:\Program Files (x86)\VMware\VMware Workstation"
$vmrun  = Join-Path $VMW "vmrun.exe"
$ovf    = Join-Path $VMW "OVFTool\ovftool.exe"
$vdisk  = Join-Path $VMW "vmware-vdiskmanager.exe"
$VMDIR  = Join-Path $env:USERPROFILE "Documents\Virtual Machines\banc-wazuh"
$MGR    = Join-Path $VMDIR "manager-4.14.11\manager-4.14.11.vmx"
$POSTE  = Join-Path $VMDIR "poste-01\poste-01.vmx"
$OVA    = Join-Path $Dl "wazuh-4.14.11.ova"
$ISO    = Join-Path $Dl "ubuntu-24.04.5-live-server-amd64.iso"
$SEED   = Join-Path $W "seed-poste-01.iso"
$PVN    = "52 62 61 6e 63 2d 77 7a"                                 # segment LAN commun aux deux VM (banc-wazuh)
$GU     = "banc"
$GP     = (Get-Content (Join-Path $W "secrets\poste.txt") -Raw).Trim()
$MGR_PW_NEUF = (Get-Content (Join-Path $W "secrets\manager.txt") -Raw).Trim()
New-Item -ItemType Directory -Force -Path (Join-Path $W "etat"), (Join-Path $W "journaux"), (Join-Path $W "resultats"), $VMDIR | Out-Null
$JOURNAL = Join-Path $W "journal.txt"

function Log($m) { $l = "[{0}] {1}" -f (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ"), $m; Write-Host $l; Add-Content -Path $JOURNAL -Value $l -Encoding UTF8 }
function Fait($e) { Test-Path (Join-Path $W "etat\$e.ok") }
function Marque($e) { Set-Content -Path (Join-Path $W "etat\$e.ok") -Value (Get-Date).ToUniversalTime().ToString("o") }
function VM {
  $ErrorActionPreference = "Continue"     # vmrun ecrit parfois sur stderr : seul le code retour compte
  $out = & $vmrun -T ws @args 2>&1 | Out-String
  if ($LASTEXITCODE -ne 0) { throw "vmrun $($args -join ' ') : $out" }
  return $out.Trim() }
function Invite { VM -gu $GU -gp $GP @args }
# Commande root dans le poste : script bash lance par l'utilisateur banc, qui passe en root avec sudo.
# Ne pas mettre de guillemets doubles dans $cmd (Windows PowerShell 5.1 les transmet mal a vmrun).
function Root($cmd) { Invite runScriptInGuest $POSTE /bin/bash ("sudo bash <<'FIN'`n" + $cmd + "`nFIN`n") | Out-Null }
function Existe($chemin) { try { Invite fileExistsInGuest $POSTE $chemin | Out-Null; $true } catch { $false } }
function Recupere($src, $dst) {        # copie un fichier root du poste vers l'hote
  Root "cp $src /tmp/sortie.tmp && chmod 644 /tmp/sortie.tmp"
  Invite CopyFileFromGuestToHost $POSTE /tmp/sortie.tmp $dst | Out-Null }
function Set-Vmx($vmx, [hashtable]$kv) {
  $lignes = Get-Content $vmx | Where-Object { $k = ($_ -split '=')[0].Trim(); -not $kv.ContainsKey($k) }
  foreach ($k in $kv.Keys) { $lignes += ('{0} = "{1}"' -f $k, $kv[$k]) }
  Set-Content -Path $vmx -Value $lignes -Encoding ASCII }
function Attendre($test, $max, $msg) {
  $t0 = Get-Date
  while (-not (& $test)) {
    if (((Get-Date) - $t0).TotalSeconds -gt $max) { throw "delai depasse : $msg" }
    Start-Sleep -Seconds 20 }
}
# Poste pret : VMware Tools actifs ET connexion possible avec le compte banc (donc systeme installe, pas l'installateur)
function Outils-OK { try { if ((VM checkToolsState $POSTE) -notmatch "running") { return $false }; Invite directoryExistsInGuest $POSTE /home/banc | Out-Null; $true } catch { $false } }
function En-Marche($vmx) { (VM list) -match [regex]::Escape($vmx) }

# Reglages communs : pas de recalage de l'heure par VMware (equivalent de GetHostTimeDisabled du mode d'emploi),
# horloge materielle en UTC, carte 1 en NAT, carte 2 sur le segment LAN du banc.
$HEURE = @{ "tools.syncTime"="FALSE"; "time.synchronize.continue"="FALSE"; "time.synchronize.restore"="FALSE";
  "time.synchronize.resume.disk"="FALSE"; "time.synchronize.shrink"="FALSE"; "time.synchronize.tools.startup"="FALSE";
  "time.synchronize.tools.enable"="FALSE"; "time.synchronize.resume.host"="FALSE"; "rtc.diffFromUTC"="0" }
$RESEAU = @{ "ethernet0.present"="TRUE"; "ethernet0.connectionType"="nat"; "ethernet0.startConnected"="TRUE"; "ethernet0.addressType"="generated";
  "ethernet1.present"="TRUE"; "ethernet1.connectionType"="pvn"; "ethernet1.pvnID"=$PVN; "ethernet1.startConnected"="TRUE"; "ethernet1.addressType"="generated" }

$etapes = "import","poste","installation","config","instantane","e10","recuperation"
if ($Etape) { $etapes = @($Etape) }
Log "===== banc-vmware.ps1, etapes : $($etapes -join ', ')"
Log ("VMware : " + ((Get-Item (Join-Path $VMW "vmware.exe")).VersionInfo.ProductVersion))

try {
foreach ($e in $etapes) {
  if ((Fait $e) -and -not $Etape) { Log "$e : deja fait"; continue }
  Log "----- $e"
  switch ($e) {
  "import" {
    if (-not (Test-Path $MGR)) {
      $ErrorActionPreference = "Continue"
      & $ovf --acceptAllEulas --lax --allowExtraConfig --name=manager-4.14.11 $OVA $VMDIR 2>&1 | Tee-Object -FilePath (Join-Path $W "journaux\ovftool.txt") -Append
      $ErrorActionPreference = "Stop"
      if (-not (Test-Path $MGR)) { throw "import de l'OVA rate (voir journaux\ovftool.txt)" } }
    $vmx = Get-Content $MGR
    $dev = ($vmx | Select-String '^ethernet0.virtualDev' | ForEach-Object { ($_ -split '"')[1] }) | Select-Object -First 1
    if (-not $dev) { $dev = "e1000" }
    $kv = $HEURE + $RESEAU + @{ "numvcpus"="4"; "memsize"="8192"; "virtualhw.version"="19"; "floppy0.present"="FALSE"; "ethernet0.virtualDev"=$dev; "ethernet1.virtualDev"=$dev; "displayName"="manager-4.14.11" }
    Set-Vmx $MGR $kv
    Log "manager importe, carte reseau $dev"
  }
  "poste" {
    $d = Split-Path $POSTE
    New-Item -ItemType Directory -Force -Path $d | Out-Null
    $disque = Join-Path $d "poste-01.vmdk"
    if (-not (Test-Path $disque)) { $ErrorActionPreference = "Continue"; & $vdisk -c -s 20GB -a lsilogic -t 0 $disque 2>&1 | Out-Null; $ErrorActionPreference = "Stop" }
    if (-not (Test-Path $disque)) { throw "creation du disque du poste ratee" }
    $base = @("config.version = ""8""", "virtualHW.version = ""19""", "guestOS = ""ubuntu-64""", ".encoding = ""windows-1252""")
    Set-Content -Path $POSTE -Value $base -Encoding ASCII
    Set-Vmx $POSTE ($HEURE + $RESEAU + @{ "displayName"="poste-01"; "numvcpus"="2"; "memsize"="2048";
      "scsi0.present"="TRUE"; "scsi0.virtualDev"="lsilogic"; "scsi0:0.present"="TRUE"; "scsi0:0.fileName"="poste-01.vmdk";
      "sata0.present"="TRUE"; "sata0:0.present"="TRUE"; "sata0:0.deviceType"="cdrom-image"; "sata0:0.fileName"=$ISO;
      "sata0:1.present"="TRUE"; "sata0:1.deviceType"="cdrom-image"; "sata0:1.fileName"=$SEED;
      "ethernet0.virtualDev"="vmxnet3"; "ethernet1.virtualDev"="vmxnet3"; "bios.bootOrder"="hdd,cdrom";
      "svga.present"="TRUE"; "pciBridge0.present"="TRUE";
      "pciBridge4.present"="TRUE"; "pciBridge4.virtualDev"="pcieRootPort"; "pciBridge4.functions"="8";
      "pciBridge5.present"="TRUE"; "pciBridge5.virtualDev"="pcieRootPort"; "pciBridge5.functions"="8";
      "pciBridge6.present"="TRUE"; "pciBridge6.virtualDev"="pcieRootPort"; "pciBridge6.functions"="8";
      "pciBridge7.present"="TRUE"; "pciBridge7.virtualDev"="pcieRootPort"; "pciBridge7.functions"="8"; "mks.enable3d"="FALSE"; "floppy0.present"="FALSE" })
    Log "VM poste-01 creee"
  }
  "installation" {
    if (-not (En-Marche $MGR)) { VM start $MGR nogui | Out-Null; Log "manager demarre" }
    if (-not (En-Marche $POSTE)) { VM start $POSTE gui | Out-Null; Log "poste demarre sur l'ISO" }
    Log ">>> Dans la fenetre poste-01 : si l'installateur demande 'Continue with autoinstall? (yes|no)', taper yes puis Entree."
    Attendre { Outils-OK } 5400 "installation d'Ubuntu (90 min)"
    Log "Ubuntu installe, VMware Tools actifs"
  }
  "config" {
    if (-not (En-Marche $MGR)) { VM start $MGR nogui | Out-Null }
    if (-not (En-Marche $POSTE)) { VM start $POSTE nogui | Out-Null }
    Attendre { Outils-OK } 900 "VMware Tools du poste"
    Invite CopyFileFromHostToGuest $POSTE (Join-Path $W "poste-install.sh") /tmp/poste-install.sh | Out-Null
    Invite CopyFileFromHostToGuest $POSTE (Join-Path $W "manager-config.sh") /tmp/manager-config.sh | Out-Null
    Log "poste-install.sh lance (10 a 20 min)"
    try { Root "mkdir -p /root/banc/vmware && cp /tmp/manager-config.sh /root/banc/vmware/ && bash /tmp/poste-install.sh wazuh '$MGR_PW_NEUF'" } catch { Log "poste-install.sh : $_" }
    Recupere /root/poste-install.log (Join-Path $W "journaux\poste-install.log")
    Recupere /root/poste-install.etat (Join-Path $W "journaux\poste-install.etat")
    try { Recupere /root/noyau.log (Join-Path $W "journaux\noyau.log") } catch {}
    $etat = (Get-Content (Join-Path $W "journaux\poste-install.etat") -Raw).Trim()
    if ($etat -ne "OK") { throw "poste-install.sh : $etat (voir journaux\poste-install.log)" }
    Recupere /root/versions-poste.txt (Join-Path $W "journaux\versions-poste.txt")
    Recupere /root/versions-manager.txt (Join-Path $W "journaux\versions-manager.txt")
    Log "banc configure"
  }
  "instantane" {
    foreach ($v in $POSTE, $MGR) { if (En-Marche $v) { VM stop $v soft | Out-Null } }
    Start-Sleep -Seconds 10
    Set-Vmx $POSTE @{ "sata0:0.present"="FALSE"; "sata0:1.present"="FALSE" }   # ISO retirees avant l'instantane
    VM snapshot $MGR base-v2 | Out-Null
    VM snapshot $POSTE base-v2 | Out-Null
    Log "instantanes base-v2 pris"
  }
  "e10" {
    foreach ($v in $POSTE, $MGR) { if (En-Marche $v) { VM stop $v hard | Out-Null } }
    VM revertToSnapshot $MGR base-v2 | Out-Null
    VM revertToSnapshot $POSTE base-v2 | Out-Null
    VM start $MGR nogui | Out-Null; VM start $POSTE nogui | Out-Null
    Attendre { Outils-OK } 900 "VMware Tools du poste"
    VM disconnectNamedDevice $MGR ethernet0 | Out-Null
    VM disconnectNamedDevice $POSTE ethernet0 | Out-Null
    Log "instantanes restaures, cartes NAT debranchees, attente de 5 min (chrony, agent)"
    Start-Sleep -Seconds 300
    Root "chronyc tracking > /root/chrony-avant-serie.txt 2>&1; chronyc sources -v >> /root/chrony-avant-serie.txt 2>&1"
    Recupere /root/chrony-avant-serie.txt (Join-Path $W "journaux\chrony-avant-E10.txt")
    Get-Content (Join-Path $W "journaux\chrony-avant-E10.txt") | ForEach-Object { Log "  $_" }
    Root "rm -f /tmp/E10-FINI; tmux new -d -s e10 '/root/banc/serie.sh E10 1 S0 S1b S2b; touch /tmp/E10-FINI'"
    Log "serie E10 lancee (S0, S1b, S2b) : ne plus toucher au PC jusqu'a la fin (environ 1 h)"
    Attendre { Existe /tmp/E10-FINI } 14400 "fin de E10"
    Log "E10 terminee"
  }
  "recuperation" {
    Root "cd /root && tar czf /tmp/E10.tgz mesures && chmod 644 /tmp/E10.tgz"
    Invite CopyFileFromGuestToHost $POSTE /tmp/E10.tgz (Join-Path $W "resultats\E10.tgz") | Out-Null
    Log "resultats copies dans resultats\E10.tgz"
  }
  }
  Marque $e
}
Log "===== termine"
} catch {
  Log "ECHEC : $_"
  Set-Content -Path (Join-Path $W "etat\ECHEC.txt") -Value "$_"
  exit 1
}
