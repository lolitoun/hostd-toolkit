<#
  hostd-toolkit - a small local toolkit for a Sia hostd node on Windows.

  Dashboard (opened in your default browser, only reachable from this PC), in English or French:
    Disks           what every disk is doing: busy %, MiB/s, GB read/written (hour, today, 7 days),
                    yearly write rate vs the manufacturer's workload limit, hostd's volumes on each disk,
                    hostd and Windows memory. Read-only: it never changes anything.
    Write rotation  OFF by default. When you turn it on, it spreads new data across your volumes by
                    setting a few of them read-only in turn (never more than MaxClosed at once).
  Tray icons next to the Windows clock: hostd's traffic (sent / received) for today, the last 24 h or
  the last hour. Left click: open the dashboard. Right click: menu.

  What it talks to:
    - Windows performance counters (in memory, no access to your storage drives);
    - hostd's API: GET /api/volumes, GET /api/metrics, and PUT /api/volumes/:id {"readOnly":...}
      only when the write rotation is turned on.
  The dashboard listens on 127.0.0.1 only and every call needs a random token.
  Settings are in config.json; measurements are saved in the data folder every 5 minutes and when
  hostd-toolkit stops, so charts and counters go on at the next start.

  Start it with hostd-toolkit.bat. See README.md.
  Options:  -NoBrowser       do not open the browser
            -Restore         put back the volumes the rotation closed, then exit
            -ResetPassword   ask for the hostd password again
#>
[CmdletBinding()]
param([switch]$NoBrowser, [switch]$Restore, [switch]$ResetPassword)

$ErrorActionPreference = 'Stop'
$Version      = '1.0.0'
$Root         = $PSScriptRoot
$DataDir      = Join-Path $Root 'data'
$ConfigFile   = Join-Path $Root 'config.json'
$PageFile     = Join-Path $Root 'dashboard.html'
$StopFile     = Join-Path $Root 'STOP'
$PasswordFile = Join-Path $DataDir 'hostd-password.dat'
$HistoryFile  = Join-Path $DataDir 'history.json'
$StateFile    = Join-Path $DataDir 'state.json'
$RotationFile = Join-Path $DataDir 'rotation-state.json'
$LogDir       = Join-Path $DataDir 'logs'
$SectorSize   = 4194304   # 4 MiB: hostd always reads and writes whole sectors
$MinutesKept  = 360       # 6 hours of per-minute history
$DaysKept     = 14
$SaveMinutes  = 5         # data saved every 5 minutes (and when hostd-toolkit stops)

# numbers and dates in English inside the program (dot as decimal separator); texts use the chosen language
[Threading.Thread]::CurrentThread.CurrentCulture = [Globalization.CultureInfo]'en-US'
if (-not (Test-Path $DataDir)) { New-Item -ItemType Directory -Path $DataDir | Out-Null }

# ================================================================ texts (English / French)
$Msg = @{
  en = @{
    winTitle = 'hostd-toolkit - running. To stop: Quit button in the dashboard or the tray icon, or press Q here'
    firstStart = 'hostd-toolkit - first start'
    askAddress = 'hostd API address (press Enter for {0})'
    askPassword1 = 'Type the password of the hostd web UI, then press Enter.'
    askPassword2 = '(nothing shows while you type; it is encrypted by Windows and only your user account can read it)'
    passwordPrompt = 'hostd password'
    passwordOk = 'OK: hostd answers ({0} volumes). Password saved.'
    passwordRefused = 'hostd refused this password, try again.'
    passwordNoAnswer = 'Password saved, but hostd does not answer right now ({0}). hostd-toolkit will keep trying.'
    stopFile = 'A STOP file is in the folder: delete it to start hostd-toolkit.'
    restoreFailed = 'Could not restore: {0}'
    portInUse = 'Port {0} is already in use: hostd-toolkit is probably already running. Opening its dashboard.'
    howToStop = 'To stop: Quit button in the dashboard or in the tray icon menu, or press Q here. Closing this window also stops it, but leaves read-only volumes as they are.'
    started = 'hostd-toolkit {0} started. Dashboard: {1}'
    stateLoaded = 'Saved data loaded (saved at {0}): charts, counters and log go on.'
    rotResume = 'Write rotation on: going on where it stopped ({0} volume(s) still read-only).'
    rotStartToday = 'Write rotation on: it starts with what each volume received since midnight.'
    rotOffInfo = 'Write rotation off (turn it on in the Write rotation tab if you want it).'
    stopFileFound = 'STOP file found: stopping.'
    stopKeyboard = 'Stop requested from the keyboard.'
    stopDashboard = 'Stop requested from the dashboard.'
    stopTray = 'Stop requested from the tray icon.'
    configUnreadable = 'config.json cannot be read, keeping the previous settings: {0}'
    unexpected = 'Unexpected error: {0}'
    restoreFailedLog = 'Could not put the volumes back: {0}. Run hostd-toolkit.ps1 -Restore.'
    stopped = 'hostd-toolkit stopped (data saved).'
    saveFailed = 'Could not save the data: {0}'
    trayFailed = 'The tray icons could not start: {0}. The dashboard works without them.'
    apiDown = "hostd's API does not answer ({0}). Disk measurements go on."
    apiBack = 'hostd answers again.'
    failuresAtStart = '{0}: hostd already counted {1} failure(s) since it started ({2} read, {3} write).'
    newFailures = '{0}: {1} new hostd failure(s) (total {2} read, {3} write). The disk or its enclosure may have dropped out.'
    rMissing = 'Windows does not see this disk any more (unplugged, enclosure hung, or disk not answering)'
    rBusy = 'busy above {0}% for {1} min'
    rFailures = 'hostd read/write failures at {0}'
    rUnavailable = 'hostd says {0} is unavailable'
    rPace = "today's pace is about {0:N0} TB/year, above the manufacturer's limit ({1} TB/year)"
    diskBack = '{0} - back to normal.'
    diskBetter = '{0} - better, but still: {1}'
    setRO = 'Set read-only'
    setRW = 'Set writable'
    hostdTook = ' (hostd took {0:N0} s)'
    refused = "hostd refused '{0}' for {1}: {2}"
    noAnswer15 = 'no answer within 15 min'
    slow = "hostd is slow: '{0}' for {1} has been waiting for 1 min. Waiting (nothing else moves meanwhile)."
    stillUnanswered = '{0} request(s) to hostd still unanswered after {1} s.'
    restored = 'Volumes put back the way they were before the rotation.'
    restoreIncomplete = 'Some volumes could not be put back (see above). Check them in hostd, or run hostd-toolkit.ps1 -Restore when hostd answers.'
    writtenSinceMidnight = 'Written since midnight (counted while hostd-toolkit was running): {0}'
    volGB = '{0} {1:N1} GB'
    volMissing = 'Volume listed in config.json not found in hostd: {0}'
    tooFew = 'The write rotation needs at least 3 volumes (found {0}): it does nothing.'
    full = '{0} has only {1} GB free (less than {2} GB): full, the rotation skips it.'
    notFull = '{0} has {1} GB free again: back in the rotation.'
    noHostdExe = 'hostd.exe process not found on this PC: the memory safety net cannot watch it.'
    safety = 'SAFETY NET: hostd uses {0:N1} GB of memory (limit {1} GB). Reopening every volume and turning the rotation off. Turn it back on when hostd is back to normal.'
    originalSaved = 'Original state of the volumes saved (to put everything back later).'
    roWord = 'read-only'
    rwWord = 'writable'
    checked = "Checked in hostd's volume list: {0} is {1}. Waiting {2:N0} s before the next move."
    notShown = 'hostd answered OK for {0}, but its volume list still does not show it {1} after 2 min. Waiting (nothing else moves).'
    reopenedOutside = '{0} was reopened outside hostd-toolkit: counted as open again.'
    byHand = 'Read-only volume(s) not closed by hostd-toolkit: {0}. They count against the limit of {1}.'
    blocked = '{0} reached {1:N1} GB, but {2} volumes are already read-only and none was closed by hostd-toolkit: doing nothing.'
    reopenOldest = '{0} reached {1:N1} GB: {2} volumes are already read-only, reopening the oldest one first, {3}.'
    tooFewOpen = '{0} reached {1:N1} GB, but only one writable volume with room would be left: not closing it.'
    closing = '{0} reached {1:N1} GB: setting it read-only ({2} read-only after it).'
    status = 'Status: read-only = {0}; hostd memory = {1} GB'
    none = 'none'
    ramStillHigh = 'hostd still uses {0:N1} GB of memory (limit {1} GB): wait until it goes down.'
    rotOn = 'Write rotation turned on: a volume is set read-only after {0} GB, {1} read-only at most, safety net at {2} GB of hostd memory.'
    rotOff = 'Write rotation turned off (volumes put back the way they were).'
    aRam = 'hostd uses {0:N1} GB of RAM (warning at {1} GB): it may be jammed.'
    aCommit = 'Windows committed memory at {0}% of its limit: programs may crash.'
    aNoHostd = 'hostd.exe is not running on this PC.'
    aApi = "hostd's API does not answer: {0}"
    alreadyOn = 'Already on'
    rotOnShort = 'Write rotation on'
    alreadyOff = 'Already off'
    rotOffShort = 'Write rotation off, volumes put back the way they were'
    closeAfterRange = 'Value between 1 and 100 GB'
    closeAfterLog = 'Setting changed in the dashboard: a volume is set read-only after {0:0.#} GB.'
    closeAfterOk = 'Read-only after {0:0.#} GB'
    unknownDisk = 'Unknown disk'
    limitRange = 'Value between 0 and 100000 TB/year'
    limitLog = 'Workload limit of {0} set to {1:0} TB/year.'
    limitOk = '{0} workload limit: {1} TB/year'
    limitNone = '{0}: no workload limit'
    stoppedReply = 'hostd-toolkit stopped'
    aSafety = 'The safety net turned the write rotation off (hostd memory too high). Turn it back on when hostd is back to normal.'
    rCalm = 'recent alert: back to normal after 2 calm minutes'
    webError = 'Dashboard request failed: {0}'
    stAllGood = 'All good'
    disksEdited = 'Disk data changed in the dashboard (names and workload limits of {0} disks).'
    stWorth = 'Worth a look: {0}'
    stAlert = 'ALERT: {0}'
    saved = 'Saved'
    badValue = 'Invalid value'
    langChanged = 'Language: English'
    trSent = 'Sent'
    trReceived = 'Received'
    trPeriod_today = 'today'
    trPeriod_24h = '(last 24 h)'
    trPeriod_1h = '(last hour)'
    trMenu_today = 'Today (00:00 - 23:59)'
    trMenu_24h = 'Last 24 hours'
    trMenu_1h = 'Last hour'
    trPeriod = 'Period'
    trError = 'hostd unreachable'
    trRefresh = 'Refresh'
    trOpen = 'Open the dashboard'
    trQuit = 'Quit hostd-toolkit'
    unitGB = 'GB'
    unitTB = 'TB'
    unitMB = 'MB'
  }
  fr = @{
    winTitle = 'hostd-toolkit - en marche. Pour arrêter : bouton Quitter du tableau de bord ou de l''icône, ou touche Q ici'
    firstStart = 'hostd-toolkit - premier lancement'
    askAddress = 'Adresse de l''API hostd (Entrée pour garder {0})'
    askPassword1 = 'Tape le mot de passe de l''interface web de hostd, puis appuie sur Entrée.'
    askPassword2 = '(rien ne s''affiche pendant la frappe ; il est chiffré par Windows et seul ton compte utilisateur peut le lire)'
    passwordPrompt = 'Mot de passe hostd'
    passwordOk = 'OK : hostd répond ({0} volumes). Mot de passe enregistré.'
    passwordRefused = 'hostd refuse ce mot de passe, réessaie.'
    passwordNoAnswer = 'Mot de passe enregistré, mais hostd ne répond pas pour l''instant ({0}). hostd-toolkit va réessayer.'
    stopFile = 'Un fichier STOP est dans le dossier : supprime-le pour lancer hostd-toolkit.'
    restoreFailed = 'Impossible de remettre les volumes : {0}'
    portInUse = 'Le port {0} est déjà pris : hostd-toolkit tourne sans doute déjà. Ouverture de son tableau de bord.'
    howToStop = 'Pour arrêter : bouton Quitter du tableau de bord ou du menu de l''icône, ou touche Q ici. Fermer cette fenêtre l''arrête aussi, mais laisse les volumes en lecture seule comme ils sont.'
    started = 'hostd-toolkit {0} démarré. Tableau de bord : {1}'
    stateLoaded = 'Données enregistrées reprises (enregistrées à {0}) : les courbes, les compteurs et le journal continuent.'
    rotResume = 'Rotation des écritures en marche : reprise là où elle s''était arrêtée ({0} volume(s) encore en lecture seule).'
    rotStartToday = 'Rotation des écritures en marche : elle part de ce que chaque volume a reçu depuis minuit.'
    rotOffInfo = 'Rotation des écritures éteinte (à allumer dans l''onglet Rotation des écritures si tu la veux).'
    stopFileFound = 'Fichier STOP trouvé : arrêt.'
    stopKeyboard = 'Arrêt demandé au clavier.'
    stopDashboard = 'Arrêt demandé depuis le tableau de bord.'
    stopTray = 'Arrêt demandé depuis l''icône près de l''horloge.'
    configUnreadable = 'config.json illisible, les réglages précédents sont gardés : {0}'
    unexpected = 'Erreur inattendue : {0}'
    restoreFailedLog = 'Impossible de remettre les volumes : {0}. Lancer hostd-toolkit.ps1 -Restore.'
    stopped = 'hostd-toolkit arrêté (données enregistrées).'
    saveFailed = 'Impossible d''enregistrer les données : {0}'
    trayFailed = 'Les icônes près de l''horloge n''ont pas pu démarrer : {0}. Le tableau de bord marche sans elles.'
    apiDown = 'L''API de hostd ne répond pas ({0}). Les mesures des disques continuent.'
    apiBack = 'hostd répond de nouveau.'
    failuresAtStart = '{0} : hostd a déjà compté {1} échec(s) depuis son démarrage ({2} en lecture, {3} en écriture).'
    newFailures = '{0} : {1} nouvel(s) échec(s) hostd (total {2} en lecture, {3} en écriture). Le disque ou son boîtier a peut-être décroché.'
    rMissing = 'Windows ne voit plus ce disque (débranché, boîtier bloqué ou disque qui ne répond plus)'
    rBusy = 'occupé à plus de {0} % depuis {1} min'
    rFailures = 'échecs de lecture/écriture hostd à {0}'
    rUnavailable = 'hostd indique que {0} est indisponible'
    rPace = 'le rythme du jour est d''environ {0:N0} To/an, au-dessus de la limite du fabricant ({1} To/an)'
    diskBack = '{0} - revenu à la normale.'
    diskBetter = '{0} - mieux, mais encore : {1}'
    setRO = 'Passage en lecture seule'
    setRW = 'Réouverture en écriture'
    hostdTook = ' (hostd a mis {0:N0} s)'
    refused = 'hostd a refusé « {0} » pour {1} : {2}'
    noAnswer15 = 'pas de réponse en 15 min'
    slow = 'hostd est lent : « {0} » pour {1} attend depuis 1 min. On attend (rien d''autre ne bouge pendant ce temps).'
    stillUnanswered = '{0} demande(s) à hostd toujours sans réponse après {1} s.'
    restored = 'Volumes remis comme avant la rotation.'
    restoreIncomplete = 'Certains volumes n''ont pas pu être remis (voir plus haut). Les vérifier dans hostd, ou lancer hostd-toolkit.ps1 -Restore quand hostd répond.'
    writtenSinceMidnight = 'Écrit depuis minuit (compté pendant que hostd-toolkit tournait) : {0}'
    volGB = '{0} {1:N1} Go'
    volMissing = 'Volume indiqué dans config.json introuvable dans hostd : {0}'
    tooFew = 'La rotation des écritures a besoin d''au moins 3 volumes ({0} trouvé(s)) : elle ne fait rien.'
    full = '{0} n''a plus que {1} Go libres (moins de {2} Go) : plein, la rotation le saute.'
    notFull = '{0} a de nouveau {1} Go libres : il revient dans la rotation.'
    noHostdExe = 'Processus hostd.exe introuvable sur ce PC : le garde-fou mémoire ne peut pas le surveiller.'
    safety = 'GARDE-FOU : hostd utilise {0:N1} Go de mémoire (limite {1} Go). Tous les volumes sont rouverts et la rotation s''éteint. La rallumer quand hostd est revenu à la normale.'
    originalSaved = 'État d''origine des volumes enregistré (pour tout remettre plus tard).'
    roWord = 'en lecture seule'
    rwWord = 'en écriture'
    checked = 'Vérifié dans la liste des volumes de hostd : {0} est {1}. Attente de {2:N0} s avant le mouvement suivant.'
    notShown = 'hostd a répondu OK pour {0}, mais sa liste des volumes ne le montre toujours pas {1} après 2 min. On attend (rien d''autre ne bouge).'
    reopenedOutside = '{0} a été rouvert en dehors de hostd-toolkit : il compte de nouveau comme ouvert.'
    byHand = 'Volume(s) en lecture seule non fermé(s) par hostd-toolkit : {0}. Ils comptent dans la limite de {1}.'
    blocked = '{0} a atteint {1:N1} Go, mais {2} volumes sont déjà en lecture seule et aucun n''a été fermé par hostd-toolkit : rien n''est fait.'
    reopenOldest = '{0} a atteint {1:N1} Go : {2} volumes sont déjà en lecture seule, réouverture d''abord du plus ancien, {3}.'
    tooFewOpen = '{0} a atteint {1:N1} Go, mais il ne resterait qu''un seul volume en écriture avec de la place : il n''est pas fermé.'
    closing = '{0} a atteint {1:N1} Go : passage en lecture seule ({2} en lecture seule après lui).'
    status = 'État : en lecture seule = {0} ; mémoire hostd = {1} Go'
    none = 'aucun'
    ramStillHigh = 'hostd utilise encore {0:N1} Go de mémoire (limite {1} Go) : attendre que ça redescende.'
    rotOn = 'Rotation des écritures allumée : un volume passe en lecture seule après {0} Go, {1} en lecture seule au plus, garde-fou à {2} Go de mémoire hostd.'
    rotOff = 'Rotation des écritures éteinte (volumes remis comme avant).'
    aRam = 'hostd utilise {0:N1} Go de RAM (alerte à {1} Go) : il est peut-être encombré.'
    aCommit = 'Mémoire engagée de Windows à {0} % de sa limite : des programmes peuvent planter.'
    aNoHostd = 'hostd.exe ne tourne pas sur ce PC.'
    aApi = 'L''API de hostd ne répond pas : {0}'
    alreadyOn = 'Déjà en marche'
    rotOnShort = 'Rotation des écritures en marche'
    alreadyOff = 'Déjà éteinte'
    rotOffShort = 'Rotation des écritures éteinte, volumes remis comme avant'
    closeAfterRange = 'Valeur entre 1 et 100 Go'
    closeAfterLog = 'Réglage changé dans le tableau de bord : un volume passe en lecture seule après {0:0.#} Go.'
    closeAfterOk = 'Lecture seule après {0:0.#} Go'
    unknownDisk = 'Disque inconnu'
    limitRange = 'Valeur entre 0 et 100000 To/an'
    limitLog = 'Limite du fabricant de {0} réglée à {1:0} To/an.'
    limitOk = 'Limite du fabricant de {0} : {1} To/an'
    limitNone = '{0} : pas de limite'
    stoppedReply = 'hostd-toolkit arrêté'
    aSafety = 'Le garde-fou a éteint la rotation des écritures (mémoire de hostd trop haute). La rallumer quand hostd est revenu à la normale.'
    rCalm = 'alerte récente : retour à la normale après 2 minutes calmes'
    webError = 'Demande du tableau de bord en échec : {0}'
    stAllGood = 'Tout va bien'
    disksEdited = 'Données des disques modifiées dans le tableau de bord (noms et limites de {0} disques).'
    stWorth = 'À regarder : {0}'
    stAlert = 'ALERTE : {0}'
    saved = 'Enregistré'
    badValue = 'Valeur incorrecte'
    langChanged = 'Langue : français'
    trSent = 'Envoyé'
    trReceived = 'Reçu'
    trPeriod_today = 'aujourd''hui'
    trPeriod_24h = '(24 dernières h)'
    trPeriod_1h = '(dernière heure)'
    trMenu_today = 'Aujourd''hui (00:00 - 23:59)'
    trMenu_24h = '24 dernières heures'
    trMenu_1h = 'Dernière heure'
    trPeriod = 'Période'
    trError = 'hostd injoignable'
    trRefresh = 'Actualiser'
    trOpen = 'Ouvrir le tableau de bord'
    trQuit = 'Quitter hostd-toolkit'
    unitGB = 'Go'
    unitTB = 'To'
    unitMB = 'Mo'
  }
}
$LevelNames = @{
  en = @{ INFO = 'INFO'; ACTION = 'ACTION'; WARNING = 'WARNING'; ALERT = 'ALERT'; OK = 'OK' }
  fr = @{ INFO = 'INFO'; ACTION = 'ACTION'; WARNING = 'ATTENTION'; ALERT = 'ALERTE'; OK = 'OK' }
}
$script:Lang = 'en'
$script:Culture = [Globalization.CultureInfo]'en-US'

# 'en' or 'fr'; anything else = the Windows language (French if Windows is in French, English otherwise)
function Set-Language([string]$lang) {
    if ($lang -notin @('en', 'fr')) { $lang = if ((Get-UICulture).TwoLetterISOLanguageName -eq 'fr') { 'fr' } else { 'en' } }
    $script:Lang = $lang
    if ($lang -eq 'fr') {
        $c = ([Globalization.CultureInfo]'fr-FR').Clone()
        $c.NumberFormat.NumberGroupSeparator = ' '   # plain space: shows everywhere, even in this window
        $script:Culture = $c
    } else { $script:Culture = [Globalization.CultureInfo]'en-US' }
    return $lang
}

# text in the chosen language; extra arguments fill {0}, {1}... (numbers written the French or English way)
function Tr([string]$Key) {
    $f = $Msg[$script:Lang][$Key]
    if ($null -eq $f) { $f = $Msg['en'][$Key] }
    if ($null -eq $f) { $f = $Key }
    if ($args.Count -gt 0) { return [string]::Format($script:Culture, $f, [object[]]$args) }
    return $f
}
# "label: value" in English, "label : value" in French
function Get-Sep { if ($script:Lang -eq 'fr') { ' : ' } else { ': ' } }

# ================================================================ log
$script:RecentLog = New-Object System.Collections.ArrayList
# A message given as { Tr 'key' ... } is written in both languages, so the dashboard's log can switch language
# afterwards. (The block runs here, so it still sees the caller's variables: locals here start with __.)
function Get-Texts($__make) {
    if ($__make -isnot [scriptblock]) { return @{ en = [string]$__make; fr = [string]$__make } }
    $__saved = $script:Lang
    $__texts = @{}
    try { foreach ($__l in @('en', 'fr')) { [void](Set-Language $__l); $__texts[$__l] = [string](& $__make) } }
    finally { [void](Set-Language $__saved) }
    return $__texts
}
function Write-Log([string]$Level, $Message) {
    $__texts = Get-Texts $Message
    $__text = $__texts[$script:Lang]
    $label = $LevelNames[$script:Lang][$Level]; if (-not $label) { $label = $Level }
    $line = '{0}  {1,-9} {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $label, $__text
    $color = switch ($Level) { 'ALERT' { 'Red' } 'WARNING' { 'Yellow' } 'ACTION' { 'Green' } 'OK' { 'Green' } default { 'Gray' } }
    Write-Host $line -ForegroundColor $color
    try {
        if (-not (Test-Path $LogDir)) { New-Item -ItemType Directory -Path $LogDir | Out-Null }
        Add-Content -Path (Join-Path $LogDir ('hostd-toolkit-{0}.log' -f (Get-Date -Format 'yyyy-MM-dd'))) -Value $line -Encoding UTF8
    } catch { }
    [void]$script:RecentLog.Add(@{ t = (Get-EpochMs (Get-Date)); level = $Level; en = $__texts.en; fr = $__texts.fr })
    while ($script:RecentLog.Count -gt 200) { $script:RecentLog.RemoveAt(0) }
}

# ================================================================ settings (config.json, created on first start)
function New-DefaultConfig {
    return [ordered]@{
        Language          = 'auto'   # 'auto' = the Windows language at the first start, then the flag chosen in the dashboard
        HostdApi          = 'http://127.0.0.1:9980/api'
        DashboardPort     = 9970
        OpenBrowser       = $true
        DiskSampleSeconds = 0.5
        HostdPollSeconds  = 30
        ConfigVersion     = 2
        Display = [ordered]@{ ThroughputScaleMiB = 150; DaysScaleGB = 0; Tab = 'disks'      # DaysScaleGB 0 = automatic
                              HelpNetOpen = $true; HelpConsoleOpen = $false; AlertsHelpOpen = $false }   # folded help cards
        Tray    = [ordered]@{ Enabled = $true; Period = 'today'; RefreshSeconds = 60 }
        Alerts  = [ordered]@{ BusyPercent = 90; BusyMinutes = 10; HostdRamWarningGB = 8; CommitAlertPercent = 90 }
        Disks   = [ordered]@{}
        Rotation = [ordered]@{
            Enabled = $false; CloseAfterGB = 10; MaxClosed = 3; HostdRamLimitGB = 10
            WaitAfterChangeSeconds = 30; MinFreeGB = 50; Volumes = @()
        }
    }
}

# adds the settings missing from config.json (older file, or a key deleted by hand); returns $true if something was added
function Add-MissingSettings($obj, $defaults) {
    $added = $false
    foreach ($k in $defaults.Keys) {
        $p = $obj.PSObject.Properties[$k]
        if (-not $p) { $obj | Add-Member -NotePropertyName $k -NotePropertyValue $defaults[$k]; $added = $true }
        elseif ($defaults[$k] -is [System.Collections.Specialized.OrderedDictionary] -and $defaults[$k].Count -gt 0 -and $p.Value -is [System.Management.Automation.PSCustomObject]) {
            if (Add-MissingSettings $p.Value $defaults[$k]) { $added = $true }
        }
    }
    return $added
}

function Get-Config {
    if (-not (Test-Path $ConfigFile)) { Save-Config ([pscustomobject](New-DefaultConfig | ConvertTo-Json -Depth 5 | ConvertFrom-Json)) }
    $c = Get-Content $ConfigFile -Raw -Encoding UTF8 | ConvertFrom-Json
    $old = -not $c.PSObject.Properties['ConfigVersion']
    if (Add-MissingSettings $c (New-DefaultConfig)) {
        # config.json from v0.1: the hostd memory warning goes from 12 to 8 GB (before the rotation's safety net at 10 GB)
        if ($old -and [double]$c.Alerts.HostdRamWarningGB -eq 12) { $c.Alerts.HostdRamWarningGB = 8 }
        Save-Config $c
    }
    if ([double]$c.DiskSampleSeconds -lt 0.5) { $c.DiskSampleSeconds = 0.5 }
    if ([int]$c.HostdPollSeconds -lt 10) { $c.HostdPollSeconds = 10 }
    if ([double]$c.Display.ThroughputScaleMiB -le 0) { $c.Display.ThroughputScaleMiB = 150 }
    if ([double]$c.Display.DaysScaleGB -lt 0) { $c.Display.DaysScaleGB = 0 }
    if (@('today', '24h', '1h') -notcontains [string]$c.Tray.Period) { $c.Tray.Period = 'today' }
    if ([int]$c.Tray.RefreshSeconds -lt 15) { $c.Tray.RefreshSeconds = 15 }
    $r = $c.Rotation
    if ([double]$r.CloseAfterGB -le 0) { $r.CloseAfterGB = 10 }
    if ([int]$r.MaxClosed -lt 1) { $r.MaxClosed = 1 }
    if ([double]$r.HostdRamLimitGB -le 0) { $r.HostdRamLimitGB = 10 }
    if ($null -eq $r.Volumes) { $r.Volumes = @() }
    return $c
}

# files are written to a temporary file first, then swapped: a power cut never leaves a half-written file
function Save-TextFile([string]$path, [string]$text) {
    $tmp = $path + '.tmp'
    [IO.File]::WriteAllText($tmp, $text, (New-Object Text.UTF8Encoding $false))
    if (-not (Test-Path $path)) { [IO.File]::Move($tmp, $path); return }
    try { [IO.File]::Replace($tmp, $path, [NullString]::Value) }   # no backup copy
    catch { [IO.File]::Copy($tmp, $path, $true); [IO.File]::Delete($tmp) }
}
function Save-Config($c) { Save-TextFile $ConfigFile ($c | ConvertTo-Json -Depth 6) }

function Get-DiskSetting([string]$letter, [string]$name) {
    $p = $script:Config.Disks.PSObject.Properties[$letter]
    if ($p -and $p.Value.PSObject.Properties[$name]) { return $p.Value.$name }
    return $null
}

# ================================================================ hostd password (encrypted by Windows for this user account)
function Read-Password {
    $sec  = Get-Content $PasswordFile | ConvertTo-SecureString
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
    try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
}
$script:AuthHeader = $null
function Get-AuthHeader {
    if (-not $script:AuthHeader) {
        $bytes = [Text.Encoding]::UTF8.GetBytes(':' + (Read-Password))
        $script:AuthHeader = @{ Authorization = 'Basic ' + [Convert]::ToBase64String($bytes) }
    }
    return $script:AuthHeader
}
function Get-HostdVolumes {
    return @(Invoke-RestMethod -Method Get -Uri ($script:Config.HostdApi.TrimEnd('/') + '/volumes') -Headers (Get-AuthHeader) -TimeoutSec 30)
}

# ================================================================ small helpers
function Get-EpochMs([datetime]$d) { [long]($d.ToUniversalTime() - [datetime]'1970-01-01').TotalMilliseconds }
function Get-GB([double]$bytes, [int]$dec = 2) { [math]::Round($bytes / 1e9, $dec) }
function Get-SectorsGB($sectors) { [math]::Round([double]$sectors * $SectorSize / 1e9, 2) }
# JSON read back from disk -> hashtables and lists, like the ones the program builds
function ConvertTo-Hashtable($o) {
    if ($null -eq $o) { return $null }
    if ($o -is [System.Management.Automation.PSCustomObject]) {
        $h = @{}; foreach ($p in $o.PSObject.Properties) { $h[$p.Name] = ConvertTo-Hashtable $p.Value }; return $h
    }
    if ($o -is [System.Array]) { return ,@($o | ForEach-Object { ConvertTo-Hashtable $_ }) }
    return $o
}
function Get-DriveLetter([string]$path) { if ($path -match '^([A-Za-z]:)') { return $Matches[1].ToUpperInvariant() }; return '?' }
function Test-SamePath($a, $b) { $a.TrimEnd('\').ToLowerInvariant() -eq $b.TrimEnd('\').ToLowerInvariant() }
function Get-VolumeName($v) { '{0} (id {1})' -f $v.localPath, $v.id }
function Get-FreeGB($v) { [math]::Round(([double]$v.totalSectors - [double]$v.usedSectors) * $SectorSize / 1e9, 1) }

# ================================================================ daily totals (data\history.json, 14 days)
# Days[yyyy-MM-dd] = @{ disks = @{ 'D:' = @{ read; written; seconds } } ; volumes = @{ 'D:\sia' = @{ writes; reads } } }
# (disk figures in bytes; volume figures in hostd operations: 1 write = one 4 MiB sector)
$script:Days = @{}
if (Test-Path $HistoryFile) {
    try { $script:Days = ConvertTo-Hashtable ((Get-Content $HistoryFile -Raw -Encoding UTF8 | ConvertFrom-Json).Days) } catch { $script:Days = @{} }
    if (-not $script:Days) { $script:Days = @{} }
}
function Get-Today {
    $d = (Get-Date).ToString('yyyy-MM-dd')
    if (-not $script:Days.ContainsKey($d)) {
        $script:Days[$d] = @{ disks = @{}; volumes = @{} }
        foreach ($k in @($script:Days.Keys | Sort-Object)) { if ($script:Days.Count -gt $DaysKept) { $script:Days.Remove($k) } }
    }
    $j = $script:Days[$d]
    if ($null -eq $j.disks) { $j.disks = @{} }
    if ($null -eq $j.volumes) { $j.volumes = @{} }
    return $j
}

# ================================================================ disks (Windows performance counters)
$script:PrevRaw     = @{}    # letter -> previous raw sample
$script:Disks       = @{}    # letter -> latest computed sample
$script:Window      = @{}    # letter -> samples of the last minute
$script:Seen        = @{}    # letters already seen (to notice a disk that disappears)
$script:Minutes     = New-Object System.Collections.ArrayList   # @{ t ; d ; v ; ram ; paged }, one per minute, 6 h
$script:CurMinute   = $null
$script:BusyMinutes = @{}    # letter -> minutes in a row above the busy threshold
$script:LastFailure = @{}    # letter -> time of the last hostd read/write failure on this disk
$script:Models      = @{}    # Windows disk number -> "model (size)"
$script:ModelsReadAt = [datetime]::MinValue
$script:Hostd  = @{ ok = $false; contacted = $false; message = ''; failures = 0; last = $null; process = $false
                    ramGB = $null; privateGB = $null; guardGB = $null; cpu = $null; cpuPrev = $null; cpuT = $null }
$script:System = @{}
$script:Volumes = @()
$CoreCount = [Environment]::ProcessorCount
$TotalRam = 0
try { $TotalRam = [double](Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory } catch { }

# disk models come from Windows (Win32_DiskDrive); read again at most once a minute when a new disk shows up
function Update-DiskModels {
    if (((Get-Date) - $script:ModelsReadAt).TotalSeconds -lt 60) { return }
    $script:ModelsReadAt = Get-Date
    try {
        foreach ($d in @(Get-CimInstance Win32_DiskDrive)) {
            # name and size kept apart: the size is written in the chosen language (TB / To)
            $script:Models[[int]$d.Index] = @{ name = ([string]$d.Model).Trim(); tb = [double]$d.Size / 1e12 }
        }
    } catch { }
}
# name given in the dashboard ("Edit disk data"), or else the one Windows gives (for a USB disk: often the enclosure's)
function Get-DiskModel([string]$letter) {
    $own = Get-DiskSetting $letter 'Model'
    if ($own) { return [string]$own }
    return Get-DetectedModel $letter
}
function Get-DetectedModel([string]$letter) {
    $d = $script:Disks[$letter]
    if ($d -and $null -ne $d.index -and $script:Models.ContainsKey($d.index)) {
        $m = $script:Models[$d.index]
        if ($m.tb -gt 0) { return '{0} ({1} {2})' -f $m.name, $m.tb.ToString('0.#', $script:Culture), (Tr 'unitTB') }
        return $m.name
    }
    return ''
}

function New-Minute {
    $m = Get-Date; $start = Get-Date -Year $m.Year -Month $m.Month -Day $m.Day -Hour $m.Hour -Minute $m.Minute -Second 0 -Millisecond 0
    return @{ t = (Get-EpochMs $start); d = @{}; v = @{} }
}
function Close-Minute {
    if (-not $script:CurMinute) { return }
    $c = $script:CurMinute
    $d = @{}
    foreach ($k in $c.d.Keys) {
        $x = $c.d[$k]
        $busy = if ($x.n -gt 0) { $x.busyS / $x.n } else { 0 }
        $d[$k] = @{ busy = [math]::Round($busy, 1); read = $x.read; written = $x.written }
        if ($busy -ge [double]$script:Config.Alerts.BusyPercent) { $script:BusyMinutes[$k] = 1 + [int]$script:BusyMinutes[$k] }
        else { $script:BusyMinutes[$k] = 0 }
    }
    $v = @{}; foreach ($k in $c.v.Keys) { $v[$k] = @{ writes = $c.v[$k].writes; reads = $c.v[$k].reads } }
    [void]$script:Minutes.Add(@{ t = $c.t; d = $d; v = $v; ram = $script:Hostd.ramGB; paged = $script:System.pagedGB })
    $limit = Get-EpochMs ((Get-Date).AddMinutes(-$MinutesKept))
    while ($script:Minutes.Count -gt 0 -and [long]$script:Minutes[0].t -lt $limit) { $script:Minutes.RemoveAt(0) }
}
function Get-CurrentMinute {
    $n = New-Minute
    if (-not $script:CurMinute -or $script:CurMinute.t -ne $n.t) { Close-Minute; $script:CurMinute = $n }
    return $script:CurMinute
}

function Measure-Disks {
    $raw = @(Get-CimInstance Win32_PerfRawData_PerfDisk_PhysicalDisk)
    $min = Get-CurrentMinute
    $today = Get-Today
    $present = @{}
    foreach ($b in $raw) {
        if ($b.Name -eq '_Total') { continue }
        $letters = @([regex]::Matches($b.Name, '[A-Za-z]:') | ForEach-Object { $_.Value.ToUpperInvariant() })
        if ($letters.Count -eq 0) { continue }
        $key = $letters[0]
        $index = if ($b.Name -match '^\s*(\d+)') { [int]$Matches[1] } else { $null }
        if ($null -ne $index -and -not $script:Models.ContainsKey($index)) { Update-DiskModels }
        $present[$key] = $true
        $script:Seen[$key] = $true
        $p = $script:PrevRaw[$key]
        $script:PrevRaw[$key] = $b
        if (-not $p -or $p.Name -ne $b.Name) { continue }   # first sample (or disk renumbered): wait for the next one

        $dt = ([double]$b.Timestamp_PerfTime - [double]$p.Timestamp_PerfTime) / [double]$b.Frequency_PerfTime
        if ($dt -le 0) { continue }
        $idleBase = [double]$b.PercentIdleTime_Base - [double]$p.PercentIdleTime_Base
        $idle = if ($idleBase -gt 0) { 100 * ([double]$b.PercentIdleTime - [double]$p.PercentIdleTime) / $idleBase } else { 100 }
        $busy = [math]::Max(0, [math]::Min(100, 100 - $idle))
        $read  = [math]::Max(0, [double]$b.DiskReadBytesPersec - [double]$p.DiskReadBytesPersec)
        $wrote = [math]::Max(0, [double]$b.DiskWriteBytesPersec - [double]$p.DiskWriteBytesPersec)

        $script:Disks[$key] = @{
            name = $b.Name; index = $index; letters = $letters; busy = [math]::Round($busy, 1)
            readMB = [math]::Round($read / $dt / 1e6, 2); writeMB = [math]::Round($wrote / $dt / 1e6, 2)
            missing = $false
        }
        if (-not $script:Window.ContainsKey($key)) { $script:Window[$key] = New-Object System.Collections.ArrayList }
        [void]$script:Window[$key].Add($busy)
        $nb = [math]::Max(3, [math]::Ceiling(60 / [double]$script:Config.DiskSampleSeconds))
        while ($script:Window[$key].Count -gt $nb) { $script:Window[$key].RemoveAt(0) }
        if (-not $min.d.ContainsKey($key)) { $min.d[$key] = @{ busyS = 0.0; n = 0; read = 0.0; written = 0.0 } }
        $x = $min.d[$key]; $x.busyS += $busy; $x.n += 1; $x.read += $read; $x.written += $wrote
        if (-not $today.disks.ContainsKey($key)) { $today.disks[$key] = @{ read = 0.0; written = 0.0; seconds = 0.0 } }
        $j = $today.disks[$key]
        $j.read = [double]$j.read + $read; $j.written = [double]$j.written + $wrote; $j.seconds = [double]$j.seconds + $dt
    }
    foreach ($key in @($script:Seen.Keys)) {
        if (-not $present.ContainsKey($key)) {
            if ($script:Disks.ContainsKey($key)) { $script:Disks[$key].missing = $true }
            else { $script:Disks[$key] = @{ name = $key; index = $null; letters = @($key); busy = 0; readMB = 0; writeMB = 0; missing = $true } }
            $script:PrevRaw.Remove($key)
        }
    }
}

# ================================================================ memory (hostd process and Windows)
function Measure-Memory {
    try {
        $m = Get-CimInstance Win32_PerfRawData_PerfOS_Memory
        $script:System = @{
            totalGB = Get-GB $TotalRam 1; availableGB = Get-GB ([double]$m.AvailableBytes) 1
            commitGB = Get-GB ([double]$m.CommittedBytes) 1; commitLimitGB = Get-GB ([double]$m.CommitLimit) 1
            commitPct = $(if ([double]$m.CommitLimit -gt 0) { [math]::Round(100 * [double]$m.CommittedBytes / [double]$m.CommitLimit, 0) } else { 0 })
            pagedGB = Get-GB ([double]$m.PoolPagedBytes) 2
        }
    } catch { }
    $proc = Get-Process -Name hostd -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($proc) {
        # the figure Task Manager shows (private working set)
        try {
            $pp = Get-CimInstance Win32_PerfRawData_PerfProc_Process -Filter "Name='hostd'" | Select-Object -First 1
            $script:Hostd.tmGB = if ($pp) { Get-GB ([double]$pp.WorkingSetPrivate) 2 } else { $null }
        } catch { $script:Hostd.tmGB = $null }
        $script:Hostd.ramGB = Get-GB ([double]$proc.WorkingSet64) 2
        $script:Hostd.privateGB = Get-GB ([double]$proc.PrivateMemorySize64) 2
        # the rotation safety net uses the larger of the two (it reads higher than Task Manager: on purpose)
        $script:Hostd.guardGB = [math]::Max($script:Hostd.ramGB, $script:Hostd.privateGB)
        $t = Get-Date
        $cpuTotal = $proc.TotalProcessorTime.TotalSeconds
        if ($null -ne $script:Hostd.cpuPrev -and $cpuTotal -ge $script:Hostd.cpuPrev) {
            $script:Hostd.cpu = [math]::Round(100 * ($cpuTotal - $script:Hostd.cpuPrev) / (($t - $script:Hostd.cpuT).TotalSeconds * $CoreCount), 1)
        }
        $script:Hostd.cpuPrev = $cpuTotal; $script:Hostd.cpuT = $t
        $script:Hostd.process = $true
    } else {
        $script:Hostd.ramGB = $null; $script:Hostd.privateGB = $null; $script:Hostd.guardGB = $null
        $script:Hostd.cpu = $null; $script:Hostd.cpuPrev = $null; $script:Hostd.process = $false; $script:Hostd.tmGB = $null
    }
}

# ================================================================ hostd volumes (one read feeds the Disks tab and the rotation)
$script:PrevCounters = @{}        # volume id -> @{ writes ; reads ; failures }

# hostd's volume list is asked for in the background: a slow hostd never freezes the dashboard
$script:PollTask = $null
$script:PollHttp = $null
function Start-HostdPoll {
    if ($script:PollTask) { return }
    try {
        if (-not $script:PollHttp) {
            $h = New-Object System.Net.Http.HttpClient
            $h.Timeout = [TimeSpan]::FromSeconds(30)
            $h.DefaultRequestHeaders.Authorization = New-Object System.Net.Http.Headers.AuthenticationHeaderValue('Basic', (Get-AuthHeader).Authorization.Substring(6))
            $script:PollHttp = $h
        }
        $script:PollTask = $script:PollHttp.GetStringAsync($script:Config.HostdApi.TrimEnd('/') + '/volumes')
    } catch { Set-HostdFailure $_.Exception.Message }
}
function Watch-HostdPoll {
    $t = $script:PollTask
    if (-not $t -or -not $t.IsCompleted) { return }
    $script:PollTask = $null
    if ($t.IsFaulted -or $t.IsCanceled) {
        Set-HostdFailure $(if ($t.Exception) { $t.Exception.GetBaseException().Message } else { 'timeout' })
        return
    }
    try { $vols = @(ConvertFrom-Json $t.Result | ForEach-Object { $_ }) }   # ForEach-Object: one entry per volume
    catch { Set-HostdFailure $_.Exception.Message; return }
    Use-HostdVolumes $vols
    Update-ClosedLog
}
function Set-HostdFailure([string]$message) {
    $script:Hostd.failures += 1
    $script:Hostd.ok = $false; $script:Hostd.contacted = $true; $script:Hostd.message = $message
    if ($script:Hostd.failures -eq 2) { Write-Log 'WARNING' { Tr 'apiDown' $message } }
}

function Use-HostdVolumes($vols) {
    if ($script:Hostd.failures -ge 2) { Write-Log 'OK' { Tr 'apiBack' } }
    $script:Hostd.failures = 0; $script:Hostd.ok = $true; $script:Hostd.contacted = $true; $script:Hostd.message = ''; $script:Hostd.last = Get-Date
    $script:Volumes = $vols
    foreach ($v in $vols) { $l = Get-DriveLetter $v.localPath; if ($l -ne '?') { $script:Seen[$l] = $true } }

    $min = Get-CurrentMinute
    $today = Get-Today
    $deltas = @{}   # id -> sectors written since the previous read
    foreach ($v in $vols) {
        $id = [long]$v.id; $path = [string]$v.localPath
        $w = [double]$v.successfulWrites; $r = [double]$v.successfulReads; $f = [double]$v.failedReads + [double]$v.failedWrites
        $p = $script:PrevCounters[$id]
        $script:PrevCounters[$id] = @{ writes = $w; reads = $r; failures = $f }
        if (-not $p) {
            $deltas[$id] = 0
            if ($f -gt 0) { Write-Log 'WARNING' { Tr 'failuresAtStart' $path $f $v.failedReads $v.failedWrites } }
            continue
        }
        # a counter that goes down means hostd restarted: start again from the new value
        $dW = if ($w -lt $p.writes) { $w } else { $w - $p.writes }
        $dR = if ($r -lt $p.reads) { $r } else { $r - $p.reads }
        $dF = if ($f -lt $p.failures) { $f } else { $f - $p.failures }
        $deltas[$id] = $dW
        if ($dF -gt 0) {
            $script:LastFailure[(Get-DriveLetter $path)] = Get-Date
            Write-Log 'ALERT' { Tr 'newFailures' $path $dF $v.failedReads $v.failedWrites }
        }
        if (-not $min.v.ContainsKey($path)) { $min.v[$path] = @{ writes = 0.0; reads = 0.0 } }
        $min.v[$path].writes += $dW; $min.v[$path].reads += $dR
        if (-not $today.volumes.ContainsKey($path)) { $today.volumes[$path] = @{ writes = 0.0; reads = 0.0 } }
        $today.volumes[$path].writes = [double]$today.volumes[$path].writes + $dW
        $today.volumes[$path].reads = [double]$today.volumes[$path].reads + $dR
    }
    Invoke-Rotation $vols $deltas
}

# ================================================================ disk health ("is it working too hard?")
$script:Levels = @{}   # letter -> @{ level ; reasons ; downSince }
function Get-WriteRate([string]$key) {
    $limit = [double](Get-DiskSetting $key 'WorkloadTBPerYear')
    $res = @{ tbYear = $null; limit = $limit; pct = 0; yesterday = $false }
    # at least 30 min of samples, or the projection on a year is meaningless;
    # until then (just after midnight), yesterday's pace is shown instead (greyed in the page, no alert)
    $j = (Get-Today).disks[$key]
    if (-not $j -or [double]$j.seconds -lt 1800) {
        $y = $script:Days[(Get-Date).AddDays(-1).ToString('yyyy-MM-dd')]
        $j = if ($y -and $y.disks) { $y.disks[$key] } else { $null }
        if (-not $j -or [double]$j.seconds -lt 1800) { return $res }
        $res.yesterday = $true
    }
    $tb = ([double]$j.read + [double]$j.written) / [double]$j.seconds * 86400 * 365 / 1e12
    $res.tbYear = [math]::Round($tb, 0)
    if ($limit -gt 0) { $res.pct = [math]::Round(100 * $tb / $limit, 0) }
    return $res
}

# a disk alert reason: text key + values, so it can be written in either language
function New-Reason([string]$k) { return @{ k = $k; a = @($args) } }
function Format-Reason($r) { $values = @($r.a); return Tr $r.k @values }   # @values: each value becomes {0}, {1}...
function Format-Reasons($list) { return (@($list) | ForEach-Object { Format-Reason $_ }) -join '; ' }

function Test-Disk([string]$key) {
    $a = $script:Config.Alerts
    $d = $script:Disks[$key]
    $reasons = New-Object System.Collections.ArrayList
    $level = 0
    if ($d.missing) { $level = 2; [void]$reasons.Add((New-Reason 'rMissing')) }
    $busy1 = 0
    $w = $script:Window[$key]
    if ($w -and $w.Count -gt 0) { $s = 0.0; foreach ($x in $w) { $s += $x }; $busy1 = $s / $w.Count }
    if (-not $d.missing) {
        $bm = [int]$script:BusyMinutes[$key]
        if ($bm -ge [int]$a.BusyMinutes) { $level = [math]::Max($level, 1); [void]$reasons.Add((New-Reason 'rBusy' $a.BusyPercent $bm)) }
    }
    if ($script:LastFailure.ContainsKey($key) -and ((Get-Date) - $script:LastFailure[$key]).TotalMinutes -lt 30) {
        $level = 2; [void]$reasons.Add((New-Reason 'rFailures' $script:LastFailure[$key].ToString('HH:mm')))
    }
    foreach ($v in $script:Volumes) {
        if ((Get-DriveLetter $v.localPath) -eq $key -and -not $v.available) { $level = 2; [void]$reasons.Add((New-Reason 'rUnavailable' $v.localPath)) }
    }
    $r = Get-WriteRate $key
    if ($r.pct -ge 100 -and -not $r.yesterday) { $level = [math]::Max($level, 1); [void]$reasons.Add((New-Reason 'rPace' $r.tbYear $r.limit)) }

    # level goes up at once, comes down after 2 quiet minutes (no blinking)
    if (-not $script:Levels.ContainsKey($key)) { $script:Levels[$key] = @{ level = 0; reasons = @(); downSince = $null } }
    $n = $script:Levels[$key]
    $model = Get-DiskModel $key
    $name = if ($model) { '{0} ({1})' -f $key, $model } else { $key }
    if ($level -gt $n.level) {
        $n.level = $level; $n.downSince = $null
        Write-Log $(if ($level -eq 2) { 'ALERT' } else { 'WARNING' }) { '{0} - {1}' -f $name, (Format-Reasons $reasons) }
    } elseif ($level -lt $n.level) {
        if (-not $n.downSince) { $n.downSince = Get-Date }
        elseif (((Get-Date) - $n.downSince).TotalSeconds -ge 120) {
            $n.level = $level; $n.downSince = $null
            if ($level -eq 0) { Write-Log 'OK' { Tr 'diskBack' $name } }
            else { Write-Log 'WARNING' { Tr 'diskBetter' $name (Format-Reasons $reasons) } }
        }
    } else { $n.downSince = $null }
    $n.reasons = @($reasons)
    return @{ level = $n.level; reasons = @($reasons | ForEach-Object { Format-Reason $_ }); busy1 = [math]::Round($busy1, 1) }
}

# ================================================================ write rotation
# hostd decides on its own where new data goes; the only lever is the volume's readOnly flag.
# Rule: every volume is writable, except at most MaxClosed (3) of them. An open volume that received
# CloseAfterGB since it was (re)opened is set read-only. If MaxClosed are already read-only, the oldest one is
# reopened first. One request to hostd at a time; each change is checked in hostd's volume list, then we wait
# WaitAfterChangeSeconds before the next one.
# Why never more than 3: to place each new sector, hostd (2.12.2) scans the free slots of ALL volumes and only then
# skips the read-only ones. Read-only volumes with lots of free space make that scan very slow (seen: SQLite write
# queue jammed, hostd memory up to 14-24 GB with 9 volumes out of 10 read-only).
Add-Type -AssemblyName System.Net.Http
$script:Http = $null
$script:Requests = @{}    # id -> @{ ReadOnly ; Task ; Start ; Name ; Warned ; Rotation }
$script:Pending  = $null  # last move: @{ Id ; ReadOnly ; Name ; Since ; CheckedAt ; Warned }
$script:NextRotationCheck = $null
$script:RotationNow = $false
$script:LoadToday   = $false
$script:Full        = @{}  # id -> $true below MinFreeGB
$script:Notified    = @{}  # key -> last time this notice was written

function Write-LogHourly([string]$__key, [string]$__level, $__text) {
    if (-not $script:Notified[$__key] -or ((Get-Date) - $script:Notified[$__key]).TotalMinutes -ge 60) { Write-Log $__level $__text; $script:Notified[$__key] = Get-Date }
}

function Read-RotationState {
    if (Test-Path $RotationFile) { $s = Get-Content $RotationFile -Raw -Encoding UTF8 | ConvertFrom-Json } else { $s = [pscustomobject]@{} }
    # Original: id -> readOnly before the rotation; Written: id -> sectors since (re)opened; Closed: [{id; t}], oldest first
    foreach ($f in 'Original', 'Written') { if (-not $s.PSObject.Properties[$f]) { $s | Add-Member -NotePropertyName $f -NotePropertyValue ([pscustomobject]@{}) } }
    if (-not $s.PSObject.Properties['Closed']) { $s | Add-Member -NotePropertyName 'Closed' -NotePropertyValue @() }
    $s.Closed = @($s.Closed | Where-Object { $null -ne $_ })
    if (-not $s.PSObject.Properties['SafetyStop']) { $s | Add-Member -NotePropertyName 'SafetyStop' -NotePropertyValue $false }
    return $s
}
function Save-RotationState { Save-TextFile $RotationFile ($script:RS | ConvertTo-Json -Depth 5) }
function Get-Written([long]$id) { $p = $script:RS.Written.PSObject.Properties['id' + $id]; if ($p) { [double]$p.Value } else { 0 } }
function Set-Written([long]$id, [double]$sectors) { $script:RS.Written | Add-Member -NotePropertyName ('id' + $id) -NotePropertyValue $sectors -Force }
function Test-Closed([long]$id) { @($script:RS.Closed | Where-Object { [long]$_.id -eq $id }).Count -gt 0 }
function Remove-Closed([long]$id) { $script:RS.Closed = @($script:RS.Closed | Where-Object { [long]$_.id -ne $id }) }
function Test-InRotation($v) {
    $list = @($script:Config.Rotation.Volumes)
    if ($list.Count -eq 0) { return $true }   # empty list = all of hostd's volumes
    return @($list | Where-Object { Test-SamePath $_ $v.localPath }).Count -gt 0
}

function Get-HttpClient {
    if (-not $script:Http) {
        $script:Http = New-Object System.Net.Http.HttpClient
        $script:Http.Timeout = [TimeSpan]::FromMinutes(15)
        $script:Http.DefaultRequestHeaders.Authorization = New-Object System.Net.Http.Headers.AuthenticationHeaderValue('Basic', (Get-AuthHeader).Authorization.Substring(6))
    }
    return $script:Http
}

# hostd sometimes needs more than a minute to apply a change (its database is busy): the request runs in the background
function Send-ReadOnly($v, [bool]$ReadOnly, [bool]$Rotation = $false) {
    $id = [long]$v.id
    if ($script:Requests.ContainsKey($id)) { return }
    $body = if ($ReadOnly) { '{"readOnly":true}' } else { '{"readOnly":false}' }
    $content = New-Object System.Net.Http.StringContent($body, [Text.Encoding]::UTF8, 'application/json')
    $task = (Get-HttpClient).PutAsync($script:Config.HostdApi.TrimEnd('/') + "/volumes/$id", $content)
    $script:Requests[$id] = @{ ReadOnly = $ReadOnly; Task = $task; Start = Get-Date; Name = (Get-VolumeName $v); Warned = $false; Rotation = $Rotation }
}

function Watch-Requests {
    foreach ($id in @($script:Requests.Keys)) {
        $r = $script:Requests[$id]
        $secs = ((Get-Date) - $r.Start).TotalSeconds
        $whatKey = if ($r.ReadOnly) { 'setRO' } else { 'setRW' }
        if ($r.Task.IsCompleted) {
            $script:Requests.Remove($id)
            $ok = $false; $err = $null
            if ($r.Task.IsFaulted -or $r.Task.IsCanceled) {
                $err = if ($r.Task.Exception) { $r.Task.Exception.GetBaseException().Message } else { Tr 'noAnswer15' }
            } else {
                $resp = $r.Task.Result
                $ok = $resp.IsSuccessStatusCode
                if (-not $ok) { $err = "HTTP $([int]$resp.StatusCode) " + $resp.Content.ReadAsStringAsync().Result }
                $resp.Dispose()
            }
            if ($ok) {
                Write-Log 'ACTION' { '{0}{1}{2}{3}' -f (Tr $whatKey), (Get-Sep), $r.Name, $(if ($secs -ge 5) { Tr 'hostdTook' $secs } else { '' }) }
                $v = $script:Volumes | Where-Object { [long]$_.id -eq $id }
                if ($v) { $v.readOnly = $r.ReadOnly }
                if ($r.Rotation) {
                    # hostd's OK is not enough: check it in the volume list (next read, right away), then wait
                    $script:Pending = @{ Id = $id; ReadOnly = $r.ReadOnly; Name = $r.Name; Since = Get-Date; CheckedAt = $null; Warned = $false }
                    $script:RotationNow = $true
                }
            } else {
                Write-Log 'ALERT' { Tr 'refused' (Tr $whatKey) $r.Name $err }
                Set-RotationIssue "refused-$id" 1 { Tr 'refused' (Tr $whatKey) $r.Name $err }
                $script:RequestFailed = $true
                if ($r.Rotation -and $r.ReadOnly) { Remove-Closed $id; Save-RotationState }
            }
        } elseif ($secs -ge 60 -and -not $r.Warned) {
            Write-Log 'WARNING' { Tr 'slow' (Tr $whatKey) $r.Name }
            $r.Warned = $true
        }
    }
}

function Wait-Requests([int]$MaxSeconds = 600) {
    $end = (Get-Date).AddSeconds($MaxSeconds)
    while ($script:Requests.Count -gt 0 -and (Get-Date) -lt $end) { Watch-Requests; Invoke-TrayEvents; Start-Sleep -Milliseconds 200 }
    if ($script:Requests.Count -gt 0) { Write-Log 'ALERT' { Tr 'stillUnanswered' $script:Requests.Count $MaxSeconds } }
}

# puts every volume the rotation touched back the way it was before (reopen first, then close)
function Restore-Original {
    $orig = @($script:RS.Original.PSObject.Properties)
    Wait-Requests
    $script:Pending = $null
    $script:RequestFailed = $false
    if ($orig.Count -gt 0) {
        $vols = Get-HostdVolumes
        $script:Volumes = $vols
        foreach ($step in @($false, $true)) {
            foreach ($p in $orig) {
                if ([bool]$p.Value -ne $step) { continue }
                $v = $vols | Where-Object { ('id' + $_.id) -eq $p.Name }
                if ($v -and [bool]$v.readOnly -ne $step) { Send-ReadOnly $v $step }
            }
            Wait-Requests
        }
        if ($script:RequestFailed) { Write-Log 'ALERT' { Tr 'restoreIncomplete' }; Set-RotationIssue 'restore' 2 { Tr 'restoreIncomplete' }; return }   # state kept: -Restore or the next start tries again
        Write-Log 'INFO' { Tr 'restored' }
    }
    $script:RS.Original = [pscustomobject]@{}
    $script:RS.Closed = @()
    $script:RS.Written = [pscustomobject]@{}
    Save-RotationState
}

# start every counter with what the volume received since midnight (counted by the Disks part, see Use-HostdVolumes)
function Import-TodayWrites($rotation) {
    $script:RS.Written = [pscustomobject]@{}
    $today = Get-Today
    $list = @()
    foreach ($v in $rotation) {
        $p = @($today.volumes.Keys | Where-Object { Test-SamePath $_ $v.localPath }) | Select-Object -First 1
        $s = if ($p) { [double]$today.volumes[$p].writes } else { 0 }
        Set-Written ([long]$v.id) $s
        $list += [pscustomobject]@{ Name = $v.localPath; GB = (Get-SectorsGB $s) }
    }
    Write-Log 'INFO' { Tr 'writtenSinceMidnight' (($list | Sort-Object GB -Descending | ForEach-Object { Tr 'volGB' $_.Name $_.GB }) -join ', ') }
}

function Invoke-Rotation($vols, $deltas) {
    $r = $script:Config.Rotation
    if (-not $r.Enabled) { return }
    $rotation = @($vols | Where-Object { Test-InRotation $_ })
    foreach ($path in @($r.Volumes)) {
        if (-not ($vols | Where-Object { Test-SamePath $_.localPath $path })) { Write-LogHourly "missing-$path" 'WARNING' { Tr 'volMissing' $path } }
    }
    if ($rotation.Count -lt 3) {
        Write-LogHourly 'too-few' 'WARNING' { Tr 'tooFew' $rotation.Count }
        return
    }

    if ($script:LoadToday) { Import-TodayWrites $rotation; $script:LoadToday = $false }

    # "written since (re)opened": only for volumes the rotation did not close
    foreach ($v in $rotation) {
        $id = [long]$v.id
        if (-not (Test-Closed $id) -and $deltas.ContainsKey($id)) { Set-Written $id ((Get-Written $id) + $deltas[$id]) }
    }

    foreach ($v in $rotation) {
        $id = [long]$v.id
        $full = (Get-FreeGB $v) -lt [double]$r.MinFreeGB
        if ($full -and -not $script:Full[$id]) { Write-Log 'WARNING' { Tr 'full' (Get-VolumeName $v) (Get-FreeGB $v) $r.MinFreeGB } }
        elseif (-not $full -and $script:Full[$id]) { Write-Log 'INFO' { Tr 'notFull' (Get-VolumeName $v) (Get-FreeGB $v) } }
        $script:Full[$id] = $full
    }

    # safety net: hostd's memory
    $ram = $script:Hostd.guardGB
    if ($null -eq $ram) {
        Write-LogHourly 'no-hostd' 'WARNING' { Tr 'noHostdExe' }
    } elseif ($ram -gt [double]$r.HostdRamLimitGB) {
        Write-Log 'ALERT' { Tr 'safety' $ram $r.HostdRamLimitGB }
        Restore-Original
        $script:Config.Rotation.Enabled = $false; Save-Config $script:Config
        $script:RS.SafetyStop = $true; Save-RotationState
        return
    }

    if (@($script:RS.Original.PSObject.Properties).Count -eq 0) {
        foreach ($v in $rotation) { $script:RS.Original | Add-Member -NotePropertyName ('id' + $v.id) -NotePropertyValue ([bool]$v.readOnly) -Force }
        Write-Log 'INFO' { Tr 'originalSaved' }
    }

    # check the last move in hostd's volume list, then wait before the next one
    $wait = [double]$r.WaitAfterChangeSeconds
    if ($script:Pending) {
        $a = $script:Pending
        $howKey = if ($a.ReadOnly) { 'roWord' } else { 'rwWord' }
        if ($null -eq $a.CheckedAt) {
            $v = $rotation | Where-Object { [long]$_.id -eq [long]$a.Id }
            if ($v -and [bool]$v.readOnly -eq [bool]$a.ReadOnly) {
                $a.CheckedAt = Get-Date
                Write-Log 'INFO' { Tr 'checked' $a.Name (Tr $howKey) $wait }
                if (-not $a.ReadOnly) { Remove-Closed ([long]$a.Id); Set-Written ([long]$a.Id) 0 }   # reopened: starts again from zero
                $script:NextRotationCheck = (Get-Date).AddSeconds($wait)
            } elseif (((Get-Date) - $a.Since).TotalMinutes -ge 2 -and -not $a.Warned) {
                Write-Log 'WARNING' { Tr 'notShown' $a.Name (Tr $howKey) }
                $a.Warned = $true
            }
        }
        if ($a.CheckedAt -and ((Get-Date) - $a.CheckedAt).TotalSeconds -ge ($wait - 1)) { $script:Pending = $null }
    }

    # follow what hostd really shows: a volume reopened by someone else is open again
    foreach ($c in @($script:RS.Closed)) {
        $v = $rotation | Where-Object { [long]$_.id -eq [long]$c.id }
        if (-not $v) { Remove-Closed ([long]$c.id); continue }
        if (-not $v.readOnly -and -not $script:Requests.ContainsKey([long]$v.id) -and -not ($script:Pending -and [long]$script:Pending.Id -eq [long]$v.id)) {
            Write-Log 'WARNING' { Tr 'reopenedOutside' (Get-VolumeName $v) }
            Remove-Closed ([long]$v.id); Set-Written ([long]$v.id) 0
        }
    }

    # read-only volumes that count against the limit: closed by the rotation or by hand, if they still have room
    $min = [double]$r.MinFreeGB
    $closedNow = @($rotation | Where-Object { (Get-FreeGB $_) -ge $min -and ((Test-Closed ([long]$_.id)) -or $_.readOnly) })
    $usefulOpen = @($rotation | Where-Object { $_.available -and $_.status -eq 'ready' -and (Get-FreeGB $_) -ge $min -and -not (Test-Closed ([long]$_.id)) -and -not $_.readOnly })
    $byHand = @($closedNow | Where-Object { -not (Test-Closed ([long]$_.id)) })
    if ($byHand.Count) { Write-LogHourly 'by-hand' 'WARNING' { Tr 'byHand' (($byHand | ForEach-Object { $_.localPath }) -join ', ') $r.MaxClosed } }

    # one move at a time
    $threshold = [math]::Ceiling([double]$r.CloseAfterGB * 1e9 / $SectorSize)
    $toClose = $usefulOpen | Where-Object { (Get-Written ([long]$_.id)) -ge $threshold } | Sort-Object { Get-Written ([long]$_.id) } -Descending | Select-Object -First 1
    if ($toClose -and $script:Requests.Count -eq 0 -and -not $script:Pending) {
        $gb = Get-SectorsGB (Get-Written ([long]$toClose.id))
        if ($closedNow.Count -ge [int]$r.MaxClosed) {
            $oldest = @($script:RS.Closed)[0]
            $vOld = if ($oldest) { $rotation | Where-Object { [long]$_.id -eq [long]$oldest.id } } else { $null }
            if (-not $vOld) {
                Write-LogHourly 'blocked' 'ALERT' { Tr 'blocked' (Get-VolumeName $toClose) $gb $closedNow.Count }
                Set-RotationIssue 'blocked' 1 { Tr 'blocked' (Get-VolumeName $toClose) $gb $closedNow.Count }
            } else {
                Write-Log 'ACTION' { Tr 'reopenOldest' (Get-VolumeName $toClose) $gb $closedNow.Count (Get-VolumeName $vOld) }
                Send-ReadOnly $vOld $false $true
            }
        } elseif ($usefulOpen.Count -le 2) {
            Write-LogHourly 'too-few-open' 'WARNING' { Tr 'tooFewOpen' (Get-VolumeName $toClose) $gb }
        } else {
            Write-Log 'ACTION' { Tr 'closing' (Get-VolumeName $toClose) $gb ($closedNow.Count + 1) }
            $script:RS.Closed = @($script:RS.Closed) + @([pscustomobject]@{ id = [long]$toClose.id; t = (Get-EpochMs (Get-Date)) })
            Send-ReadOnly $toClose $true $true
        }
    }
    Save-RotationState

    # a short status line every 10 min
    if (-not $script:Notified['status'] -or ((Get-Date) - $script:Notified['status']).TotalMinutes -ge 10) {
        $names = @($script:RS.Closed | ForEach-Object { $id = [long]$_.id; ($rotation | Where-Object { [long]$_.id -eq $id }).localPath })
        Write-Log 'INFO' { Tr 'status' $(if ($names.Count) { $names -join ', ' } else { Tr 'none' }) $(if ($null -ne $ram) { $ram.ToString('N1', $script:Culture) } else { '?' }) }
        $script:Notified['status'] = Get-Date
    }
}

function Enable-Rotation {
    $r = $script:Config.Rotation
    if ($null -ne $script:Hostd.guardGB -and $script:Hostd.guardGB -gt [double]$r.HostdRamLimitGB) {
        return (Tr 'ramStillHigh' $script:Hostd.guardGB $r.HostdRamLimitGB)
    }
    $r.Enabled = $true; Save-Config $script:Config
    $script:RS.SafetyStop = $false; Save-RotationState
    $script:RotationIssues = @{}
    $script:LoadToday = $true; $script:RotationNow = $true
    Write-Log 'INFO' { Tr 'rotOn' $r.CloseAfterGB $r.MaxClosed $r.HostdRamLimitGB }
    return $null
}

function Disable-Rotation {
    Restore-Original
    $script:Config.Rotation.Enabled = $false; Save-Config $script:Config
    Write-Log 'INFO' { Tr 'rotOff' }
}

# closed periods for the timeline: one entry per read-only period started by the rotation
$script:ClosedLog = New-Object System.Collections.ArrayList   # @{ id ; start ; end }
function Update-ClosedLog {
    $now = Get-EpochMs (Get-Date)
    $closed = if ($script:Config.Rotation.Enabled) { @($script:RS.Closed | ForEach-Object { [long]$_.id }) } else { @() }
    foreach ($e in $script:ClosedLog) { if ($null -eq $e.end -and $closed -notcontains [long]$e.id) { $e.end = $now } }
    foreach ($c in @($script:RS.Closed)) {
        if ($closed -contains [long]$c.id -and -not @($script:ClosedLog | Where-Object { [long]$_.id -eq [long]$c.id -and $null -eq $_.end }).Count) {
            [void]$script:ClosedLog.Add(@{ id = [long]$c.id; start = [long]$c.t; end = $null })
        }
    }
    $limit = $now - 3 * 3600000
    while ($script:ClosedLog.Count -gt 0 -and $null -ne $script:ClosedLog[0].end -and $script:ClosedLog[0].end -lt $limit) { $script:ClosedLog.RemoveAt(0) }
}

# ================================================================ saved data (data\history.json and data\state.json)
# history.json: daily totals (14 days). state.json: the last 6 hours minute by minute (charts, timeline),
# the timeline and the dashboard log. Saved every 5 minutes and when hostd-toolkit stops.
function Save-State {
    try {
        Save-TextFile $HistoryFile (([ordered]@{ Days = $script:Days }) | ConvertTo-Json -Depth 6 -Compress)
        $s = [ordered]@{
            SavedAt = (Get-EpochMs (Get-Date))
            Minutes = @($script:Minutes); ClosedLog = @($script:ClosedLog); Log = @($script:RecentLog)
        }
        Save-TextFile $StateFile ($s | ConvertTo-Json -Depth 6 -Compress)
    } catch { Write-Log 'WARNING' { Tr 'saveFailed' $_.Exception.Message } }
}

function Read-State {
    if (-not (Test-Path $StateFile)) { return $null }
    try { $s = Get-Content $StateFile -Raw -Encoding UTF8 | ConvertFrom-Json } catch { return $null }
    $limit = Get-EpochMs ((Get-Date).AddMinutes(-$MinutesKept))
    foreach ($m in @($s.Minutes)) {
        if ($null -eq $m -or [long]$m.t -lt $limit) { continue }
        $h = ConvertTo-Hashtable $m
        if ($null -eq $h.d) { $h.d = @{} }
        if ($null -eq $h.v) { $h.v = @{} }
        [void]$script:Minutes.Add($h)
    }
    $savedAt = [long]$s.SavedAt
    $closed = if ($script:Config.Rotation.Enabled) { @($script:RS.Closed | ForEach-Object { [long]$_.id }) } else { @() }
    foreach ($e in @($s.ClosedLog)) {
        if ($null -eq $e) { continue }
        $end = $e.end
        if ($null -eq $end -and $closed -notcontains [long]$e.id) { $end = $savedAt }   # it was reopened when hostd-toolkit stopped
        [void]$script:ClosedLog.Add(@{ id = [long]$e.id; start = [long]$e.start; end = $(if ($null -ne $end) { [long]$end } else { $null }) })
    }
    foreach ($l in @($s.Log)) {
        if ($null -eq $l -or -not $l.t) { continue }
        $en = if ($l.en) { [string]$l.en } else { [string]$l.message }   # lines saved by v0.2 had one language only
        $fr = if ($l.fr) { [string]$l.fr } else { [string]$l.message }
        [void]$script:RecentLog.Add(@{ t = [long]$l.t; level = [string]$l.level; en = $en; fr = $fr })
    }
    return ([datetime]'1970-01-01').AddMilliseconds($savedAt).ToLocalTime()
}

# ================================================================ tray icons (hostd traffic, from hostd's own metrics)
# Two icons next to the clock: sent (blue) and received (pink) for the chosen period. The figures come from hostd
# (GET /api/metrics, now minus the start of the period), so nothing needs to be stored here.
# The icons are drawn in memory as a small .ico file: no Windows API declarations are needed.
$script:Tray = $null
$script:TrayColors = $null; $script:TrayGrey = $null; $script:TrayBlue = $null; $script:TrayPink = $null   # set once System.Drawing is loaded
$script:TrayLevel = 0      # 0 all good (green), 1 worth a look (orange), 2 alert (red): same as the dashboard's light
$script:TrayStatus = $null

function Format-TrayShort([double]$bytes) {
    $gb = $bytes / 1e9
    if ($gb -lt 10)   { return $gb.ToString('0.0', $script:Culture) }
    if ($gb -lt 1000) { return $gb.ToString('0', $script:Culture) }
    return ($gb / 1000).ToString('0.0', $script:Culture) + 'T'
}
function Format-TrayLong([double]$bytes) {
    if ($bytes -ge 1e12) { return ($bytes / 1e12).ToString('0.00', $script:Culture) + ' ' + (Tr 'unitTB') }
    if ($bytes -ge 1e9)  { return ($bytes / 1e9).ToString('0.00', $script:Culture) + ' ' + (Tr 'unitGB') }
    return ($bytes / 1e6).ToString('0.00', $script:Culture) + ' ' + (Tr 'unitMB')
}
# start of the chosen period, in the format /api/metrics?timestamp= expects
function Get-PeriodStart([string]$period, [datetime]$now) {
    switch ($period) {
        '24h'   { $start = $now.AddHours(-24) }
        '1h'    { $start = $now.AddHours(-1) }
        default { $start = $now.Date }
    }
    return $start.ToString('yyyy-MM-ddTHH:mm:sszzz', [Globalization.CultureInfo]::InvariantCulture)
}

# -Round: a colored disc (the status icon) instead of a full square
function New-TrayIcon([string]$text, [System.Drawing.Color]$background, [switch]$Round) {
    $bmp = New-Object System.Drawing.Bitmap 32, 32, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    if ($Round) {
        $g.Clear([System.Drawing.Color]::Transparent)
        $brush = New-Object System.Drawing.SolidBrush $background
        $g.FillEllipse($brush, 1, 1, 30, 30); $brush.Dispose()
    } else { $g.Clear($background) }
    # exact glyph outlines, scaled to fill the icon (largest readable text)
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $family = New-Object System.Drawing.FontFamily 'Segoe UI'
    $path.AddString($text, $family, [int][System.Drawing.FontStyle]::Bold, 100, (New-Object System.Drawing.PointF 0, 0), [System.Drawing.StringFormat]::GenericTypographic)
    $box = $path.GetBounds()
    if ($box.Width -gt 0 -and $box.Height -gt 0) {
        $scale = if ($Round) { [Math]::Min(18 / $box.Width, 18 / $box.Height) } else { [Math]::Min(31 / $box.Width, 22 / $box.Height) }
        $m = New-Object System.Drawing.Drawing2D.Matrix
        $m.Translate(16, 16); $m.Scale($scale, $scale); $m.Translate(-($box.X + $box.Width / 2), -($box.Y + $box.Height / 2))
        $path.Transform($m); $m.Dispose()
        $g.FillPath([System.Drawing.Brushes]::White, $path)
    }
    $g.Dispose(); $path.Dispose(); $family.Dispose()

    # pixels of the picture (blue, green, red, alpha), top row first
    $rect = New-Object System.Drawing.Rectangle 0, 0, 32, 32
    $data = $bmp.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $pixels = New-Object byte[] 4096
    [Runtime.InteropServices.Marshal]::Copy($data.Scan0, $pixels, 0, 4096)
    $bmp.UnlockBits($data); $bmp.Dispose()

    # a standard .ico file in memory: header, one 32x32 entry, then the picture bottom row first, then an empty mask
    $ms = New-Object IO.MemoryStream
    $w = New-Object IO.BinaryWriter $ms
    $w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]1)                    # icon file, 1 picture
    $w.Write([byte]32); $w.Write([byte]32); $w.Write([byte]0); $w.Write([byte]0)       # 32 x 32
    $w.Write([uint16]1); $w.Write([uint16]32); $w.Write([uint32](40 + 4096 + 128)); $w.Write([uint32]22)
    $w.Write([uint32]40); $w.Write([int32]32); $w.Write([int32]64); $w.Write([uint16]1); $w.Write([uint16]32)
    $w.Write([uint32]0); $w.Write([uint32]4096); $w.Write([int32]0); $w.Write([int32]0); $w.Write([uint32]0); $w.Write([uint32]0)
    for ($y = 31; $y -ge 0; $y--) { $w.Write($pixels, $y * 128, 128) }
    $w.Write((New-Object byte[] 128))
    $w.Flush(); $ms.Position = 0
    $icon = New-Object System.Drawing.Icon($ms)
    $w.Dispose()
    return $icon
}

function Set-TrayIcon($notify, [string]$text, [System.Drawing.Color]$background, [string]$tooltip, [switch]$Round) {
    $old = $notify.Icon
    $notify.Icon = New-TrayIcon $text $background -Round:$Round
    if ($tooltip.Length -gt 63) { $tooltip = $tooltip.Substring(0, 63) }   # Windows limit
    $notify.Text = $tooltip
    $notify.Visible = $true
    if ($old) { $old.Dispose() }
}

function Open-Dashboard { if ($script:Url) { Start-Process $script:Url } }

function Start-Tray {
    if (-not $script:Config.Tray.Enabled) { return }
    try {
        Add-Type -AssemblyName System.Windows.Forms
        Add-Type -AssemblyName System.Drawing
        $script:TrayBlue = [System.Drawing.Color]::FromArgb(37, 99, 235)    # sent (egress), like the hostd bandwidth chart
        $script:TrayPink = [System.Drawing.Color]::FromArgb(219, 39, 119)   # received (ingress)
        # third icon: a disc with the color of the dashboard's light
        $script:TrayColors = @([System.Drawing.Color]::FromArgb(21, 128, 61), [System.Drawing.Color]::FromArgb(217, 119, 6), [System.Drawing.Color]::FromArgb(200, 30, 30))
        $script:TrayGrey = [System.Drawing.Color]::FromArgb(110, 110, 110)  # hostd unreachable
        $t = @{ Tasks = $null; Next = Get-Date; Http = $null; Last = $null }
        $t.Sent = New-Object System.Windows.Forms.NotifyIcon
        $t.Received = New-Object System.Windows.Forms.NotifyIcon
        $t.Light = New-Object System.Windows.Forms.NotifyIcon
        $menu = New-Object System.Windows.Forms.ContextMenuStrip
        $t.Title = $menu.Items.Add("hostd-toolkit $Version"); $t.Title.Enabled = $false
        $t.Status = $menu.Items.Add('...'); $t.Status.Enabled = $false
        [void]$menu.Items.Add('-')
        $t.Open = $menu.Items.Add('open')
        $t.Open.Font = New-Object System.Drawing.Font($t.Open.Font, [System.Drawing.FontStyle]::Bold)
        $t.Open.Add_Click({ Open-Dashboard })
        $t.Refresh = $menu.Items.Add('refresh')
        $t.Refresh.Add_Click({ Start-TrayUpdate })
        $t.Period = New-Object System.Windows.Forms.ToolStripMenuItem 'period'
        foreach ($key in @('today', '24h', '1h')) {
            $item = New-Object System.Windows.Forms.ToolStripMenuItem $key
            $item.Tag = $key
            $item.Add_Click({ param($source, $evt) Set-TrayPeriod ([string]$source.Tag) })
            [void]$t.Period.DropDownItems.Add($item)
        }
        [void]$menu.Items.Add($t.Period)
        [void]$menu.Items.Add('-')
        $t.Quit = $menu.Items.Add('quit')
        $t.Quit.Add_Click({ Write-Log 'INFO' { Tr 'stopTray' }; $script:Quit = $true })
        foreach ($n in @($t.Sent, $t.Received, $t.Light)) {
            $n.ContextMenuStrip = $menu
            $n.Add_MouseClick({ param($source, $evt) if ($evt.Button -eq [System.Windows.Forms.MouseButtons]::Left) { Open-Dashboard } })
        }
        $script:Tray = $t
        Update-TrayTexts
        Set-TrayIcon $t.Sent '...' $script:TrayGrey 'hostd-toolkit'
        Set-TrayIcon $t.Received '...' $script:TrayGrey 'hostd-toolkit'
    } catch {
        Write-Log 'WARNING' { Tr 'trayFailed' $_.Exception.Message }
        $script:Tray = $null
    }
}

# menu texts in the chosen language, tick on the chosen period
function Update-TrayTexts {
    $t = $script:Tray; if (-not $t) { return }
    $t.Status.Text = $script:TrayStatus
    $t.Open.Text = Tr 'trOpen'; $t.Refresh.Text = Tr 'trRefresh'; $t.Period.Text = Tr 'trPeriod'; $t.Quit.Text = Tr 'trQuit'
    foreach ($item in $t.Period.DropDownItems) {
        $item.Text = Tr ('trMenu_' + $item.Tag)
        $item.Checked = ([string]$item.Tag -eq [string]$script:Config.Tray.Period)
    }
    if ($t.Last) { Show-TrayTraffic $t.Last.Sent $t.Last.Received $t.Last.Time }
}

function Set-TrayPeriod([string]$period) {
    $script:Config.Tray.Period = $period
    Save-Config $script:Config
    Update-TrayTexts
    $script:Tray.Last = $null
    Start-TrayUpdate
}

function Show-TrayTraffic([double]$sent, [double]$received, [string]$time) {
    $t = $script:Tray
    $when = Tr ('trPeriod_' + $script:Config.Tray.Period)
    $sep = Get-Sep
    Set-TrayIcon $t.Sent (Format-TrayShort $sent) $script:TrayBlue ('{0} {1}{2}{3} ({4})' -f (Tr 'trSent'), $when, $sep, (Format-TrayLong $sent), $time)
    Set-TrayIcon $t.Received (Format-TrayShort $received) $script:TrayPink ('{0} {1}{2}{3} ({4})' -f (Tr 'trReceived'), $when, $sep, (Format-TrayLong $received), $time)
}
function Show-TrayError([string]$message) {
    $t = $script:Tray
    $text = '{0} ({1}){2}{3}' -f (Tr 'trError'), (Get-Date -Format 'HH:mm'), (Get-Sep), $message
    Set-TrayIcon $t.Sent '!' $script:TrayGrey $text
    Set-TrayIcon $t.Received '!' $script:TrayGrey $text
}

# asks hostd for its traffic counters in the background (the main loop never waits for hostd)
function Start-TrayUpdate {
    $t = $script:Tray; if (-not $t -or $t.Tasks) { return }
    $t.Next = (Get-Date).AddSeconds([int]$script:Config.Tray.RefreshSeconds)
    try {
        if (-not $t.Http) {
            $h = New-Object System.Net.Http.HttpClient
            $h.Timeout = [TimeSpan]::FromSeconds(30)
            $h.DefaultRequestHeaders.Authorization = New-Object System.Net.Http.Headers.AuthenticationHeaderValue('Basic', (Get-AuthHeader).Authorization.Substring(6))
            $t.Http = $h
        }
        $api = $script:Config.HostdApi.TrimEnd('/')
        $now = Get-Date
        $start = [uri]::EscapeDataString((Get-PeriodStart ([string]$script:Config.Tray.Period) $now))
        $t.Time = $now.ToString('HH:mm')
        $t.Tasks = @($t.Http.GetStringAsync("$api/metrics"), $t.Http.GetStringAsync("$api/metrics?timestamp=$start"))
    } catch { $t.Tasks = $null; Show-TrayError $_.Exception.Message }
}

# hostd metrics are counters that only go up: traffic = metrics now - metrics at the start of the period
function Watch-Tray {
    $t = $script:Tray; if (-not $t) { return }
    if ($t.Tasks) {
        if (@($t.Tasks | Where-Object { -not $_.IsCompleted }).Count) { return }
        $tasks = $t.Tasks; $t.Tasks = $null
        $bad = @($tasks | Where-Object { $_.IsFaulted -or $_.IsCanceled }) | Select-Object -First 1
        if ($bad) {
            Show-TrayError $(if ($bad.Exception) { $bad.Exception.GetBaseException().Message } else { 'timeout' })
            return
        }
        try {
            $after = $tasks[0].Result | ConvertFrom-Json
            $before = $tasks[1].Result | ConvertFrom-Json
            $sent = [double]$after.data.rhp.egress - [double]$before.data.rhp.egress
            $received = [double]$after.data.rhp.ingress - [double]$before.data.rhp.ingress
            $t.Last = @{ Sent = $sent; Received = $received; Time = $t.Time }
            Show-TrayTraffic $sent $received $t.Time
        } catch { Show-TrayError $_.Exception.Message }
    } elseif ((Get-Date) -ge $t.Next) { Start-TrayUpdate }
}

# icons and menu follow the light (checked every 2 s, redrawn only when it changes)
function Update-TrayLight {
    if (-not $script:Tray) { return }
    $ov = Get-Overall
    $first = if (@($ov.alerts).Count) { [string]@($ov.alerts)[0].text } else { '' }
    $status = switch ($ov.level) { 0 { Tr 'stAllGood' } 1 { Tr 'stWorth' $first } default { Tr 'stAlert' $first } }
    if ($status.Length -gt 90) { $status = $status.Substring(0, 87) + '...' }
    if ($ov.level -ne $script:TrayLevel -or $status -ne $script:TrayStatus) {
        $script:TrayLevel = $ov.level; $script:TrayStatus = $status
        $script:Tray.Status.Text = $status
        Set-TrayIcon $script:Tray.Light $(if ($ov.level -gt 0) { '!' } else { '' }) $script:TrayColors[$ov.level] ('hostd-toolkit - ' + $status) -Round
    }
}

# lets Windows deliver clicks on the tray icons and their menu
function Invoke-TrayEvents { if ($script:Tray) { [System.Windows.Forms.Application]::DoEvents() } }

function Stop-Tray {
    $t = $script:Tray; if (-not $t) { return }
    foreach ($n in @($t.Sent, $t.Received, $t.Light)) { try { $n.Visible = $false; if ($n.Icon) { $n.Icon.Dispose() }; $n.Dispose() } catch { } }
    if ($t.Http) { $t.Http.Dispose() }
    $script:Tray = $null
}

# ================================================================ data for the dashboard
function Get-HourSum([string]$type, [string]$key, [string]$field) {
    $limit = Get-EpochMs ((Get-Date).AddMinutes(-60))
    $s = 0.0
    foreach ($m in $script:Minutes) { if ($m.t -ge $limit -and $m[$type].ContainsKey($key)) { $s += [double]$m[$type][$key][$field] } }
    if ($script:CurMinute -and $script:CurMinute[$type].ContainsKey($key)) { $s += [double]$script:CurMinute[$type][$key][$field] }
    return $s
}

function Get-SettingsData {
    $d = $script:Config.Display
    return [ordered]@{ language = $script:Lang; throughputScale = [double]$d.ThroughputScaleMiB; daysScale = [double]$d.DaysScaleGB; tab = [string]$d.Tab
                       open = [ordered]@{ HelpNetOpen = [bool]$d.HelpNetOpen; HelpConsoleOpen = [bool]$d.HelpConsoleOpen; AlertsHelpOpen = [bool]$d.AlertsHelpOpen } }
}

# rotation problems shown by the light for 30 minutes (hostd refused a change, rotation stuck...)
$script:RotationIssues = @{}
function Set-RotationIssue([string]$__key, [int]$__level, $__text) { $script:RotationIssues[$__key] = @{ level = $__level; texts = (Get-Texts $__text); t = Get-Date } }

# everything that makes the light orange or red, worst first
function Get-Overall {
    $a = $script:Config.Alerts
    $alerts = New-Object System.Collections.ArrayList
    foreach ($k in @($script:Levels.Keys | Sort-Object)) {
        $n = $script:Levels[$k]
        if ($n.level -le 0) { continue }
        $model = Get-DiskModel $k
        $name = if ($model) { '{0} ({1})' -f $k, $model } else { $k }
        $why = if (@($n.reasons).Count) { Format-Reasons $n.reasons } else { Tr 'rCalm' }
        [void]$alerts.Add(@{ level = $n.level; text = ('{0} - {1}' -f $name, $why) })
    }
    if ($script:Hostd.ramGB -and $script:Hostd.ramGB -ge [double]$a.HostdRamWarningGB) { [void]$alerts.Add(@{ level = 1; text = (Tr 'aRam' $script:Hostd.ramGB $a.HostdRamWarningGB) }) }
    if ($script:System.commitPct -and $script:System.commitPct -ge [double]$a.CommitAlertPercent) { [void]$alerts.Add(@{ level = 2; text = (Tr 'aCommit' $script:System.commitPct) }) }
    if (-not $script:Hostd.process) { [void]$alerts.Add(@{ level = 2; text = (Tr 'aNoHostd') }) }
    elseif (-not $script:Hostd.ok -and $script:Hostd.failures -ge 2) { [void]$alerts.Add(@{ level = 1; text = (Tr 'aApi' $script:Hostd.message) }) }
    if ($script:RS.SafetyStop) { [void]$alerts.Add(@{ level = 1; text = (Tr 'aSafety') }) }
    foreach ($k in @($script:RotationIssues.Keys)) {
        $i = $script:RotationIssues[$k]
        if (((Get-Date) - $i.t).TotalMinutes -lt 30) { [void]$alerts.Add(@{ level = $i.level; text = ('{0} {1}' -f $i.t.ToString('HH:mm'), $i.texts[$script:Lang]) }) }
        else { $script:RotationIssues.Remove($k) }
    }
    $level = 0; foreach ($x in $alerts) { if ($x.level -gt $level) { $level = $x.level } }
    return @{ level = $level; alerts = @($alerts | Sort-Object { - $_.level }) }
}

function Get-HeaderData {
    $a = $script:Config.Alerts
    $ov = Get-Overall
    return [ordered]@{
        version = $Version; now = (Get-EpochMs (Get-Date)); started = (Get-EpochMs $script:Started)
        hostd = [ordered]@{ ok = $script:Hostd.ok; contacted = $script:Hostd.contacted; process = [bool]$script:Hostd.process; message = $script:Hostd.message
                            ramGB = $script:Hostd.ramGB; privateGB = $script:Hostd.privateGB; tmGB = $script:Hostd.tmGB
                            guardGB = $script:Hostd.guardGB; cpu = $script:Hostd.cpu }
        system = $script:System; alertsConfig = $a; ramLimitGB = [double]$script:Config.Rotation.HostdRamLimitGB
        level = $ov.level; alerts = @($ov.alerts)
        rotationEnabled = [bool]$script:Config.Rotation.Enabled
        settings = (Get-SettingsData)
    }
}

function Get-DisksJson([bool]$Full = $true) {
    $today = Get-Today
    $level = 0
    $disks = @()
    $limit3h = Get-EpochMs ((Get-Date).AddHours(-3))
    $recent = if ($Full) { @($script:Minutes | Where-Object { [long]$_.t -ge $limit3h }) } else { @() }
    foreach ($key in @($script:Disks.Keys | Sort-Object)) {
        $d = $script:Disks[$key]
        $ev = Test-Disk $key
        if ($ev.level -gt $level) { $level = $ev.level }
        $jd = $today.disks[$key]
        $r = Get-WriteRate $key
        $vols = @()
        foreach ($v in ($script:Volumes | Where-Object { (Get-DriveLetter $_.localPath) -eq $key } | Sort-Object localPath)) {
            $path = [string]$v.localPath
            $jv = $today.volumes[$path]
            $vols += [ordered]@{
                path = $path; readOnly = [bool]$v.readOnly; status = [string]$v.status
                usedGB = Get-GB ([double]$v.usedSectors * $SectorSize) 0; totalGB = Get-GB ([double]$v.totalSectors * $SectorSize) 0
                todayWriteGB = $(if ($jv) { Get-SectorsGB $jv.writes } else { 0 })
            }
        }
        $disks += [ordered]@{
            letter = $key; letters = @($d.letters); model = (Get-DiskModel $key); detected = (Get-DetectedModel $key)
            ownModel = [string](Get-DiskSetting $key 'Model'); missing = [bool]$d.missing
            level = $ev.level; reasons = @($ev.reasons)
            busy = $d.busy; readMB = $d.readMB; writeMB = $d.writeMB
            hourReadGB = $(if ($Full) { Get-GB (Get-HourSum 'd' $key 'read') } else { $null }); hourWriteGB = $(if ($Full) { Get-GB (Get-HourSum 'd' $key 'written') } else { $null })
            todayReadGB = $(if ($jd) { Get-GB ([double]$jd.read) } else { 0 }); todayWriteGB = $(if ($jd) { Get-GB ([double]$jd.written) } else { 0 })
            rateTBYear = $r.tbYear; limitTBYear = $r.limit; ratePct = $r.pct; rateYesterday = [bool]$r.yesterday
            busyHistory = $(if ($Full) { ,@($recent | ForEach-Object { if ($_.d.ContainsKey($key)) { $_.d[$key].busy } else { $null } }) } else { $null })
            volumes = @($vols)
            usedTB = [math]::Round((@($vols | ForEach-Object { [double]$_.usedGB }) | Measure-Object -Sum).Sum / 1000, 2)
            totalTB = [math]::Round((@($vols | ForEach-Object { [double]$_.totalGB }) | Measure-Object -Sum).Sum / 1000, 2)
            statuses = @($vols | Where-Object { $_.status -and $_.status -ne 'ready' } | ForEach-Object { '{0}: {1}' -f $_.path, $_.status })
        }
    }
    $header = Get-HeaderData
    $level = $header.level
    $days = @()
    if ($Full) {
        foreach ($k in @($script:Days.Keys | Sort-Object -Descending | Select-Object -First 7)) {
            $dd = [ordered]@{}
            foreach ($l in @($script:Days[$k].disks.Keys | Sort-Object)) {
                $x = $script:Days[$k].disks[$l]
                $dd[$l] = [ordered]@{ read = Get-GB ([double]$x.read) 1; written = Get-GB ([double]$x.written) 1; hours = [math]::Round([double]$x.seconds / 3600, 1) }
            }
            $days += [ordered]@{ date = $k; disks = $dd }
        }
    }
    $state = [ordered]@{
        header = $header; level = $level; full = $Full; sampleSeconds = [double]$script:Config.DiskSampleSeconds
        disks = @($disks)
        busyTimes = $(if ($Full) { ,@($recent | ForEach-Object { $_.t }) } else { $null })
        memoryTimes = $(if ($Full) { ,@($script:Minutes | ForEach-Object { $_.t }) } else { $null })
        memory = $(if ($Full) { ,@($script:Minutes | ForEach-Object { [ordered]@{ ram = $_.ram; paged = $_.paged } }) } else { $null })
        days = $(if ($Full) { ,@($days) } else { $null })
    }
    return ($state | ConvertTo-Json -Depth 7 -Compress)
}

# per-volume data received over the last 3 hours, from the per-minute history (for the timeline)
function Get-RotationJson {
    $r = $script:Config.Rotation
    $ids = @{}; foreach ($v in $script:Volumes) { $ids[[string]$v.localPath] = [long]$v.id }
    $vols = @()
    $today = Get-Today
    foreach ($v in $script:Volumes) {
        $id = [long]$v.id
        $jv = $today.volumes[[string]$v.localPath]
        $c = @($script:RS.Closed | Where-Object { [long]$_.id -eq $id }) | Select-Object -First 1
        $role = if (-not (Test-InRotation $v)) { 'outside' }
                elseif ((Get-FreeGB $v) -lt [double]$r.MinFreeGB) { 'full' }
                elseif (-not $v.available -or $v.status -ne 'ready') { 'unavailable' }
                elseif ($c -and $r.Enabled) { 'closed' }
                else { 'open' }
        $vols += [ordered]@{
            id = $id; path = [string]$v.localPath; readOnly = [bool]$v.readOnly; role = $role
            closedSince = $(if ($c) { [long]$c.t } else { $null })
            usedGB = [math]::Round([double]$v.usedSectors * $SectorSize / 1e9, 1); totalGB = [math]::Round([double]$v.totalSectors * $SectorSize / 1e9, 1)
            freeGB = (Get-FreeGB $v); readFailures = [long]$v.failedReads; writeFailures = [long]$v.failedWrites
            sinceOpenGB = (Get-SectorsGB (Get-Written $id))
            # today (00:00 - 23:59), from the daily totals in history.json (counted while hostd-toolkit was running)
            writtenGB = (Get-SectorsGB $(if ($jv) { $jv.writes } else { 0 }))
            reads = [long]$(if ($jv) { $jv.reads } else { 0 })
        }
    }
    $limit = Get-EpochMs ((Get-Date).AddHours(-3))
    $minutes = @($script:Minutes) + @($(if ($script:CurMinute) { $script:CurMinute }))
    $history = @($minutes | Where-Object { [long]$_.t -ge $limit } | ForEach-Object {
        $m = $_
        [ordered]@{ t = $m.t; got = @($m.v.Keys | Where-Object { [double]$m.v[$_].writes -gt 0 -and $ids.ContainsKey($_) } | ForEach-Object { [ordered]@{ id = $ids[$_]; gb = [math]::Round([double]$m.v[$_].writes * $SectorSize / 1e9, 3) } }) }
    })
    $closedLog = @($script:ClosedLog | Where-Object { $null -eq $_.end -or $_.end -ge $limit })
    $state = [ordered]@{
        header = (Get-HeaderData)
        enabled = [bool]$r.Enabled; safetyStop = [bool]$script:RS.SafetyStop
        closeAfterGB = [double]$r.CloseAfterGB; maxClosed = [int]$r.MaxClosed; minFreeGB = [double]$r.MinFreeGB
        ramGB = $script:Hostd.guardGB; ramLimitGB = [double]$r.HostdRamLimitGB; waitSeconds = [double]$r.WaitAfterChangeSeconds
        hostdOk = $script:Hostd.ok; hostdContacted = $script:Hostd.contacted; hostdMessage = $script:Hostd.message
        lastRead = $(if ($script:Hostd.last) { Get-EpochMs $script:Hostd.last } else { $null })
        closed = @($script:RS.Closed | ForEach-Object { [long]$_.id })
        volumes = @($vols | Sort-Object { $_.path })
        history = $history
        closedLog = $closedLog
        pending = $(if ($script:Pending) { [ordered]@{ name = $script:Pending.Name; readOnly = [bool]$script:Pending.ReadOnly; checked = [bool]$script:Pending.CheckedAt
                    left = $(if ($script:Pending.CheckedAt) { [int][math]::Max(0, [double]$r.WaitAfterChangeSeconds - ((Get-Date) - $script:Pending.CheckedAt).TotalSeconds) } else { $null }) } } else { $null })
        requests = @($script:Requests.GetEnumerator() | ForEach-Object { [ordered]@{ name = $_.Value.Name; readOnly = [bool]$_.Value.ReadOnly; seconds = [int]((Get-Date) - $_.Value.Start).TotalSeconds } })
        log = @($script:RecentLog | Select-Object -Last 100 | ForEach-Object { @{ t = $_.t; level = $_.level; message = $_[$script:Lang] } })
    }
    return ($state | ConvertTo-Json -Depth 7 -Compress)
}

# ================================================================ small local web server (127.0.0.1 only)
function Read-Request($stream) {
    $stream.ReadTimeout = 3000
    $buf = New-Object byte[] 16384
    $ms = New-Object IO.MemoryStream
    $headEnd = -1; $length = 0
    while ($true) {
        $n = $stream.Read($buf, 0, $buf.Length)
        if ($n -le 0) { break }
        $ms.Write($buf, 0, $n)
        if ($headEnd -lt 0) {
            $text = [Text.Encoding]::ASCII.GetString($ms.ToArray())
            $headEnd = $text.IndexOf("`r`n`r`n")
            if ($headEnd -ge 0) {
                $m = [regex]::Match($text.Substring(0, $headEnd), '(?im)^content-length:\s*(\d+)')
                if ($m.Success) { $length = [int]$m.Groups[1].Value }
                if ($length -gt 65536) { throw 'request too large' }
            }
        }
        if ($headEnd -ge 0 -and ($ms.Length - $headEnd - 4) -ge $length) { break }
        if ($ms.Length -gt 131072) { throw 'request too large' }
    }
    if ($headEnd -lt 0) { return $null }
    $bytes = $ms.ToArray()
    $lines = [Text.Encoding]::ASCII.GetString($bytes, 0, $headEnd) -split "`r`n"
    $first = $lines[0] -split ' '
    $headers = @{}
    foreach ($l in $lines[1..($lines.Count - 1)]) { $p = $l.IndexOf(':'); if ($p -gt 0) { $headers[$l.Substring(0, $p).Trim().ToLowerInvariant()] = $l.Substring($p + 1).Trim() } }
    $body = if ($length -gt 0) { [Text.Encoding]::UTF8.GetString($bytes, $headEnd + 4, $length) } else { '' }
    return @{ Method = $first[0]; Path = ($first[1] -split '\?')[0]; Headers = $headers; Body = $body }
}

function Send-Response($stream, [int]$code, [string]$type, [string]$text) {
    $reasons = @{ 200 = 'OK'; 400 = 'Bad Request'; 403 = 'Forbidden'; 404 = 'Not Found'; 405 = 'Method Not Allowed'; 500 = 'Internal Server Error' }
    $body = [Text.Encoding]::UTF8.GetBytes($text)
    $head = "HTTP/1.1 $code $($reasons[$code])`r`nContent-Type: $type; charset=utf-8`r`nContent-Length: $($body.Length)`r`n" +
            "Cache-Control: no-store`r`nX-Content-Type-Options: nosniff`r`nX-Frame-Options: DENY`r`nReferrer-Policy: no-referrer`r`nConnection: close`r`n`r`n"
    $o = [Text.Encoding]::ASCII.GetBytes($head)
    $stream.Write($o, 0, $o.Length); $stream.Write($body, 0, $body.Length); $stream.Flush()
}
function Send-Result($stream, [bool]$ok, [string]$message) {
    Send-Response $stream 200 'application/json' (([ordered]@{ ok = $ok; message = $message }) | ConvertTo-Json -Compress)
}

function Invoke-Client($client) {
    $stream = $client.GetStream()
    $req = Read-Request $stream
    if (-not $req) { return }
    $port = $script:Config.DashboardPort
    # only pages served by hostd-toolkit itself (no other website, no DNS rebinding)
    if ($req.Headers['host'] -notin @("127.0.0.1:$port", "localhost:$port")) { Send-Response $stream 403 'text/plain' 'Forbidden'; return }
    if ($req.Method -eq 'GET' -and $req.Path -eq '/') {
        $boot = (Get-SettingsData) | ConvertTo-Json -Compress
        $page = [IO.File]::ReadAllText($PageFile, [Text.Encoding]::UTF8).Replace('__TOKEN__', $script:Token).Replace('"__BOOT__"', $boot)
        Send-Response $stream 200 'text/html' $page; return
    }
    if (-not $req.Path.StartsWith('/api/')) { Send-Response $stream 404 'text/plain' 'Not found'; return }
    if ($req.Headers['x-token'] -ne $script:Token) { Send-Response $stream 403 'text/plain' 'Missing or wrong token'; return }

    if ($req.Method -eq 'GET') {
        switch ($req.Path) {
            '/api/disks'      { Send-Response $stream 200 'application/json' (Get-DisksJson $true); return }
            '/api/disks-fast' { Send-Response $stream 200 'application/json' (Get-DisksJson $false); return }
            '/api/rotation'   { Update-ClosedLog; Send-Response $stream 200 'application/json' (Get-RotationJson); return }
            default           { Send-Response $stream 404 'text/plain' 'Not found'; return }
        }
    }
    if ($req.Method -ne 'POST') { Send-Response $stream 405 'text/plain' 'Method not allowed'; return }
    $data = [pscustomobject]@{}
    if ($req.Body) { try { $data = $req.Body | ConvertFrom-Json } catch { Send-Response $stream 400 'text/plain' 'Invalid JSON'; return } }
    if ($null -eq $data) { $data = [pscustomobject]@{} }

    switch ($req.Path) {
        '/api/rotation/on' {
            if ($script:Config.Rotation.Enabled) { Send-Result $stream $true (Tr 'alreadyOn'); return }
            $err = Enable-Rotation
            if ($err) { Send-Result $stream $false $err } else { Send-Result $stream $true (Tr 'rotOnShort') }
        }
        '/api/rotation/off' {
            if (-not $script:Config.Rotation.Enabled) { Send-Result $stream $true (Tr 'alreadyOff'); return }
            Disable-Rotation
            Send-Result $stream $true (Tr 'rotOffShort')
        }
        '/api/rotation/close-after' {
            $gb = [double]$data.gb
            if ($gb -lt 1 -or $gb -gt 100) { Send-Result $stream $false (Tr 'closeAfterRange'); return }
            $script:Config.Rotation.CloseAfterGB = $gb; Save-Config $script:Config
            Write-Log 'INFO' { Tr 'closeAfterLog' $gb }
            $script:RotationNow = $true
            Send-Result $stream $true (Tr 'closeAfterOk' $gb)
        }
        '/api/disks-edit' {
            # names and workload limits typed in the "Edit disk data" mode, saved in config.json
            $list = @($data.disks)
            foreach ($x in $list) {
                $letter = ([string]$x.disk).ToUpperInvariant()
                $tb = $x.tb -as [double]
                if ($letter -notmatch '^[A-Z]:$') { Send-Result $stream $false (Tr 'unknownDisk'); return }
                if ($null -eq $tb -or $tb -lt 0 -or $tb -gt 100000) { Send-Result $stream $false ('{0}{1}{2}' -f $letter, (Get-Sep), (Tr 'limitRange')); return }
            }
            foreach ($x in $list) {
                $letter = ([string]$x.disk).ToUpperInvariant()
                if (-not $script:Config.Disks.PSObject.Properties[$letter]) { $script:Config.Disks | Add-Member -NotePropertyName $letter -NotePropertyValue ([pscustomobject]@{}) }
                $o = $script:Config.Disks.$letter
                $o | Add-Member -NotePropertyName 'WorkloadTBPerYear' -NotePropertyValue ([double]$x.tb) -Force
                $model = ([string]$x.model).Trim()
                if ($model.Length -gt 80) { $model = $model.Substring(0, 80) }
                if ($model) { $o | Add-Member -NotePropertyName 'Model' -NotePropertyValue $model -Force }
                elseif ($o.PSObject.Properties['Model']) { $o.PSObject.Properties.Remove('Model') }   # empty = the name Windows gives
            }
            Save-Config $script:Config
            Write-Log 'INFO' { Tr 'disksEdited' $list.Count }
            Send-Result $stream $true (Tr 'saved')
        }
        '/api/disk-limit' {
            $letter = ([string]$data.disk).ToUpperInvariant()
            if ($letter -notmatch '^[A-Z]:$') { Send-Result $stream $false (Tr 'unknownDisk'); return }
            $tb = [double]$data.tb
            if ($tb -lt 0 -or $tb -gt 100000) { Send-Result $stream $false (Tr 'limitRange'); return }
            if (-not $script:Config.Disks.PSObject.Properties[$letter]) { $script:Config.Disks | Add-Member -NotePropertyName $letter -NotePropertyValue ([pscustomobject]@{}) }
            $script:Config.Disks.$letter | Add-Member -NotePropertyName 'WorkloadTBPerYear' -NotePropertyValue $tb -Force
            Save-Config $script:Config
            Write-Log 'INFO' { Tr 'limitLog' $letter $tb }
            Send-Result $stream $true $(if ($tb -gt 0) { Tr 'limitOk' $letter $tb } else { Tr 'limitNone' $letter })
        }
        '/api/settings' {
            # page settings, kept in config.json for the next start
            $d = $script:Config.Display
            $message = Tr 'saved'
            foreach ($p in $data.PSObject.Properties) {
                switch ($p.Name) {
                    'language' {
                        if (@('en', 'fr') -notcontains [string]$p.Value) { Send-Result $stream $false (Tr 'badValue'); return }
                        $script:Config.Language = [string]$p.Value
                        [void](Set-Language ([string]$p.Value))
                        $message = Tr 'langChanged'
                        # this window follows the language too: title, and a line in the new language
                        try { $Host.UI.RawUI.WindowTitle = Tr 'winTitle' } catch { }
                        Write-Log 'INFO' { Tr 'langChanged' }
                        Write-Host (Tr 'howToStop') -ForegroundColor White
                    }
                    'throughputScale' {
                        $v = $p.Value -as [double]
                        if ($null -eq $v -or $v -lt 1 -or $v -gt 100000) { Send-Result $stream $false (Tr 'badValue'); return }
                        $d.ThroughputScaleMiB = $v
                    }
                    'daysScale' {
                        $v = $p.Value -as [double]
                        if ($null -eq $v -or $v -lt 0 -or $v -gt 1000000) { Send-Result $stream $false (Tr 'badValue'); return }
                        $d.DaysScaleGB = $v
                    }
                    'tab' {
                        if (@('disks', 'rotation') -notcontains [string]$p.Value) { Send-Result $stream $false (Tr 'badValue'); return }
                        $d.Tab = [string]$p.Value
                    }
                    { $_ -in @('HelpNetOpen', 'HelpConsoleOpen', 'AlertsHelpOpen') } {
                        $d.($p.Name) = [bool]$p.Value
                    }
                }
            }
            Save-Config $script:Config
            if ($data.PSObject.Properties['language']) { Update-TrayTexts }
            Send-Result $stream $true $message
        }
        '/api/quit' {
            Write-Log 'INFO' { Tr 'stopDashboard' }
            $script:Quit = $true
            Send-Result $stream $true (Tr 'stoppedReply')
        }
        default { Send-Response $stream 404 'text/plain' 'Not found' }
    }
}

# Browsers (Brave, Chrome...) open connections in advance and only send their request later: a connection is
# handled once its request has arrived, so the loop never waits for it; one that stays silent 15 s is closed.
$script:Clients = New-Object System.Collections.ArrayList
function Invoke-Server {
    while ($listener.Pending()) { [void]$script:Clients.Add(@{ C = $listener.AcceptTcpClient(); T = Get-Date }) }
    foreach ($x in @($script:Clients)) {
        $done = $false
        try {
            if ($x.C.Available -gt 0) { $done = $true; Invoke-Client $x.C }
            elseif (((Get-Date) - $x.T).TotalSeconds -ge 15) { $done = $true }
        } catch {
            $done = $true
            Write-LogHourly 'web-error' 'WARNING' { Tr 'webError' $_.Exception.Message }
            try { Send-Response $x.C.GetStream() 500 'text/plain' $_.Exception.Message } catch { }
        }
        if ($done) { try { $x.C.Close() } catch { }; $script:Clients.Remove($x) }
    }
}

# log files older than 30 days are deleted (checked at start, then once a day)
$script:LogsCleaned = $null
function Remove-OldLogs {
    $today = (Get-Date).Date
    if ($script:LogsCleaned -eq $today) { return }
    $script:LogsCleaned = $today
    try { Get-ChildItem $LogDir -Filter 'hostd-toolkit-*.log' -ErrorAction Stop | Where-Object { $_.LastWriteTime -lt $today.AddDays(-30) } | Remove-Item -Force } catch { }
}

# ================================================================ start
$script:Config = Get-Config
# language: the Windows one at the very first start, then the one chosen with the flags (kept in config.json)
$lang = Set-Language ([string]$script:Config.Language)
if ($script:Config.Language -ne $lang) { $script:Config.Language = $lang; Save-Config $script:Config }
try { $Host.UI.RawUI.WindowTitle = Tr 'winTitle' } catch { }
$script:RS = Read-RotationState

if ($Restore) {
    try { Restore-Original } catch { Write-Host (Tr 'restoreFailed' $_.Exception.Message) -ForegroundColor Yellow }
    return
}
if (Test-Path $StopFile) { Write-Host (Tr 'stopFile') -ForegroundColor Yellow; return }

# first start: ask for hostd's address and password in this window (once)
if ($ResetPassword -and (Test-Path $PasswordFile)) { Remove-Item $PasswordFile -Force }
if (-not (Test-Path $PasswordFile)) {
    Write-Host ''
    Write-Host (Tr 'firstStart') -ForegroundColor White
    Write-Host ''
    $addr = Read-Host (Tr 'askAddress' $script:Config.HostdApi)
    if ($addr.Trim()) {
        $addr = $addr.Trim().TrimEnd('/')
        if ($addr -notmatch '^https?://') { $addr = 'http://' + $addr }
        if ($addr -notmatch '/api$') { $addr += '/api' }
        $script:Config.HostdApi = $addr; Save-Config $script:Config
    }
}
while (-not (Test-Path $PasswordFile)) {
    Write-Host (Tr 'askPassword1') -ForegroundColor White
    Write-Host (Tr 'askPassword2') -ForegroundColor Gray
    $sec = Read-Host (Tr 'passwordPrompt') -AsSecureString
    $sec | ConvertFrom-SecureString | Set-Content -Path $PasswordFile
    $script:AuthHeader = $null
    try { $n = @(Get-HostdVolumes).Count; Write-Host (Tr 'passwordOk' $n) -ForegroundColor Green }
    catch {
        if ($_.Exception.Message -match '401') { Remove-Item $PasswordFile -Force; Write-Host (Tr 'passwordRefused') -ForegroundColor Yellow }
        else { Write-Host (Tr 'passwordNoAnswer' $_.Exception.Message) -ForegroundColor Yellow }
    }
}

$script:Url = "http://127.0.0.1:$($script:Config.DashboardPort)/"
$listener = New-Object Net.Sockets.TcpListener ([Net.IPAddress]::Loopback, [int]$script:Config.DashboardPort)
try { $listener.Start() }
catch {
    Write-Host (Tr 'portInUse' $script:Config.DashboardPort) -ForegroundColor Yellow
    if (-not $NoBrowser -and $script:Config.OpenBrowser) { Start-Process $script:Url }
    return
}
$tokenBytes = New-Object byte[] 24
[Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($tokenBytes)
$script:Token = -join ($tokenBytes | ForEach-Object { $_.ToString('x2') })
$script:Quit = $false
$script:Started = Get-Date

$savedAt = Read-State
Write-Log 'INFO' { Tr 'started' $Version $script:Url }
if ($savedAt) { Write-Log 'INFO' { Tr 'stateLoaded' $savedAt.ToString('yyyy-MM-dd HH:mm') } }
if ($script:Config.Rotation.Enabled) {
    if (@($script:RS.Closed).Count) { Write-Log 'INFO' { Tr 'rotResume' @($script:RS.Closed).Count } }
    else { $script:LoadToday = $true; Write-Log 'INFO' { Tr 'rotStartToday' } }
} else { Write-Log 'INFO' { Tr 'rotOffInfo' } }
Write-Host (Tr 'howToStop') -ForegroundColor White
Start-Tray
if (-not $NoBrowser -and $script:Config.OpenBrowser) { Start-Process $script:Url }
try { [Console]::TreatControlCAsInput = $true } catch { }

$nextDisks = Get-Date
$nextHostd = Get-Date
$nextMemory = Get-Date
$nextLight = Get-Date
$nextSave = (Get-Date).AddMinutes($SaveMinutes)
try {
    while (-not $script:Quit) {
        try {
            if (Test-Path $StopFile) { Write-Log 'INFO' { Tr 'stopFileFound' }; break }
            try {
                while ([Console]::KeyAvailable) {
                    $k = [Console]::ReadKey($true)
                    if ($k.Key -eq 'Q' -or ($k.Key -eq 'C' -and $k.Modifiers -band [ConsoleModifiers]::Control)) { Write-Log 'INFO' { Tr 'stopKeyboard' }; $script:Quit = $true }
                }
            } catch { }
            Invoke-TrayEvents
            if ($script:Quit) { break }

            Watch-Requests
            Watch-Tray
            if ((Get-Date) -ge $nextLight) { $nextLight = (Get-Date).AddSeconds(2); Update-TrayLight; Remove-OldLogs }
            if ((Get-Date) -ge $nextMemory) { $nextMemory = (Get-Date).AddSeconds(5); Measure-Memory }
            Watch-HostdPoll
            if (-not $script:PollTask -and ($script:RotationNow -or (Get-Date) -ge $nextHostd -or ($script:NextRotationCheck -and (Get-Date) -ge $script:NextRotationCheck))) {
                $script:RotationNow = $false; $script:NextRotationCheck = $null
                try { $script:Config = Get-Config; [void](Set-Language ([string]$script:Config.Language)) }
                catch { Write-Log 'WARNING' { Tr 'configUnreadable' $_.Exception.Message } }
                Start-HostdPoll
                $nextHostd = (Get-Date).AddSeconds([int]$script:Config.HostdPollSeconds)
            }
            if ((Get-Date) -ge $nextDisks) {
                $nextDisks = (Get-Date).AddSeconds([double]$script:Config.DiskSampleSeconds)
                Measure-Disks
                foreach ($key in @($script:Disks.Keys)) { [void](Test-Disk $key) }   # alerts are logged even with no tab open
            }
            if ((Get-Date) -ge $nextSave) { $nextSave = (Get-Date).AddMinutes($SaveMinutes); Save-State }

            Invoke-Server
        } catch {
            Write-Log 'WARNING' { Tr 'unexpected' $_.Exception.Message }
            Start-Sleep -Seconds 2
        }
        Start-Sleep -Milliseconds 50
    }
} finally {
    if ($script:Config.Rotation.Enabled -and @($script:RS.Original.PSObject.Properties).Count -gt 0) {
        try { Restore-Original } catch { Write-Log 'ALERT' { Tr 'restoreFailedLog' $_.Exception.Message } }
    }
    Update-ClosedLog
    Close-Minute; $script:CurMinute = $null
    Stop-Tray
    Write-Log 'INFO' { Tr 'stopped' }
    Save-State
    $listener.Stop()
}
