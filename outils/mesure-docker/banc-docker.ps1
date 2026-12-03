# Lance une série du protocole v2 sur le banc Docker, de la construction des images à la copie des résultats.
# Usage (sur l'hôte Windows, Docker Desktop démarré) : lancer-serie.bat [EXPERIENCE] [REPETITION] [SCENARIOS...]
#   par défaut : E10 1 S0 S1b S2b
# Avant chaque série, les conteneurs et le volume de clés sont recréés à partir des images (équivalent de la
# restauration des instantanés base-v2 dans les VM).
param([string]$Exp = "E10", [int]$Rep = 1, [Parameter(ValueFromRemainingArguments)][string[]]$Scenarios)
if (-not $Scenarios) { $Scenarios = @("S0", "S1b", "S2b") }
$ErrorActionPreference = "Continue"
$Ici = Split-Path -Parent $MyInvocation.MyCommand.Path
$Racine = Resolve-Path (Join-Path $Ici "..\..\..")            # dossier qui contient le clone du dépôt
$Res = Join-Path $Racine "resultats"
New-Item -ItemType Directory -Force -Path $Res | Out-Null
$Serie = "{0}-r{1:d2}" -f $Exp, $Rep
$Journal = Join-Path $Res "journal-$Serie.txt"
function Log($m) { $l = "[{0}] {1}" -f (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ"), $m; Write-Host $l; Add-Content -Path $Journal -Value $l -Encoding UTF8 }
function D { $o = & docker @args 2>&1 | Out-String; $script:rc = $LASTEXITCODE; Add-Content -Path $Journal -Value $o -Encoding UTF8; return $o.Trim() }
Set-Location $Ici

Log "===== série $Serie : $($Scenarios -join ' ')"
Log ("docker : " + (D version --format '{{.Server.Version}} ({{.Server.Os}}/{{.Server.Arch}})'))
Log ("noyau des conteneurs : " + (D info --format '{{.KernelVersion}}'))
Log ("hôte : " + (Get-CimInstance Win32_OperatingSystem).Caption + " " + (Get-CimInstance Win32_OperatingSystem).Version)
Log ("dépôt : " + (& git -C $Racine\depot log -1 --format='%H %s' 2>&1))

Log "construction des images (paquets wazuh 4.14.11-1)"
D compose build | Out-Null
if ($rc -ne 0) { Log "ECHEC : construction des images"; exit 1 }

Log "recréation des conteneurs"
D compose down -v | Out-Null
D compose up -d | Out-Null
if ($rc -ne 0) { Log "ECHEC : démarrage des conteneurs"; exit 1 }

Log "attente du manager et de l'accès ssh depuis le poste"
$ok = $false
for ($i = 0; $i -lt 60; $i++) {
  $a = D exec banc-poste ssh -i /root/.ssh/banc_ed25519 -o BatchMode=yes -o ConnectTimeout=5 wazuh-user@10.10.10.10 sudo -n /usr/local/sbin/banc-manager.sh is-active
  if ($a -match "^active") { $ok = $true; break }
  Start-Sleep -Seconds 5
}
if (-not $ok) { Log "ECHEC : manager inactif ou ssh refusé"; D logs banc-manager | Out-Null; exit 1 }
Log "manager actif, 60 s d'attente avant la série"
Start-Sleep -Seconds 60

D exec banc-poste /root/banc/versions.sh | Set-Content -Path (Join-Path $Res "versions-poste-$Serie.txt") -Encoding UTF8
D exec banc-poste ssh -i /root/.ssh/banc_ed25519 -o BatchMode=yes wazuh-user@10.10.10.10 sudo -n /usr/local/sbin/banc-manager.sh versions | Set-Content -Path (Join-Path $Res "versions-manager-$Serie.txt") -Encoding UTF8

Log "série lancée : ne plus utiliser le PC jusqu'à la fin"
$args2 = @("exec", "banc-poste", "/root/banc/serie.sh", $Exp, "$Rep") + $Scenarios
& docker @args2 2>&1 | Tee-Object -FilePath (Join-Path $Res "serie-$Serie.txt") -Append
Log "série terminée (code $LASTEXITCODE)"

$Dest = Join-Path $Res $Serie
New-Item -ItemType Directory -Force -Path $Dest | Out-Null
D cp banc-poste:/root/mesures/. $Dest | Out-Null
Log "résultats copiés dans $Dest"
D exec banc-manager tar czf /tmp/archives-manager.tgz -C /var/ossec/logs archives ossec.log | Out-Null
D cp banc-manager:/tmp/archives-manager.tgz (Join-Path $Dest "archives-manager-complet.tgz") | Out-Null
Set-Content -Path (Join-Path $Res "FINI-$Serie.txt") -Value (Get-Date).ToUniversalTime().ToString("o")
Log "===== fin"
