# Installe Bulle, la lance, clique dedans, prend des photos puis la désinstalle : essai-windows.ps1 <dossier>
param([string]$sortie); $ErrorActionPreference = 'Continue'; New-Item -ItemType Directory -Force $sortie | Out-Null; $o = (Resolve-Path $sortie).Path; $script:ko = 0
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type 'using System; using System.Runtime.InteropServices; public static class U { [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y); [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr FindWindow(string c, string t); [DllImport("user32.dll")] public static extern bool SetProcessDPIAware(); }'; [U]::SetProcessDPIAware() | Out-Null
function Ok($n, $v) { if ($v) { "OK   $n" } else { "KO   $n"; $script:ko = 1 } }
# Compte les points qui changent dans le bas de l'écran entre deux photos.
function Ecart($a, $b) { $x = [System.Drawing.Bitmap]::FromFile("$o\$a.png"); $y = [System.Drawing.Bitmap]::FromFile("$o\$b.png"); $n = 0; $bas = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea.Bottom; for ($j = $bas - 70; $j -lt $bas - 8; $j += 3) { for ($i = 0; $i -lt $x.Width; $i += 3) { if ($x.GetPixel($i, $j).ToArgb() -ne $y.GetPixel($i, $j).ToArgb()) { $n++ } } }; $x.Dispose(); $y.Dispose(); $n }
function Photo($n) { $s = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds; $b = New-Object System.Drawing.Bitmap $s.Width, $s.Height; $g = [System.Drawing.Graphics]::FromImage($b); try { $g.CopyFromScreen($s.Location, [System.Drawing.Point]::Empty, $s.Size); $b.Save("$o\$n.png") } catch { "photo impossible : $_" }; $g.Dispose(); $b.Dispose() }
# Ces machines n'ont pas de carte graphique : Mesa la remplace, pour l'essai seulement. Empreinte vérifiée.
$m = "$env:TEMP\mesa.7z"; Invoke-WebRequest https://github.com/pal1000/mesa-dist-win/releases/download/26.3.3/mesa3d-26.3.3-release-msvc.7z -OutFile $m
if ((Get-FileHash $m -Algorithm SHA256).Hash -ne '13E1EAC06EAE95235D9FC539479E76249AAE620073DB2A9F3724C25A4D92F48C') { 'KO   empreinte de Mesa'; exit 1 }
& 7z x $m "-o$env:TEMP\mesa" 'x64\*' -y | Out-Null
$i = (Get-ChildItem sortie\*.exe)[0].FullName; Start-Process $i -ArgumentList '/S' -Wait; $d = "$env:LOCALAPPDATA\Programs\Bulle"; $e = "$d\bulle.exe"; Ok 'installée' (Test-Path $e); Ok 'menu Démarrer' (Test-Path "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Bulle.lnk")
Copy-Item "$env:TEMP\mesa\x64\opengl32.dll", "$env:TEMP\mesa\x64\libgallium_wgl.dll" $d; $env:GALLIUM_DRIVER = 'llvmpipe'
Start-Process $e -ArgumentList '--diagnostic' -RedirectStandardOutput "$o\diagnostic.txt" -Wait; Get-Content "$o\diagnostic.txt" -Encoding utf8; Ok 'diagnostic' ((Get-Item "$o\diagnostic.txt").Length -gt 50)
Start-Process notepad; Start-Sleep 2; $p = Start-Process $e -PassThru -RedirectStandardError "$o\journal.txt"; Start-Sleep 9; Photo '1-depart'; Ok 'tourne' (-not $p.HasExited); Ok 'la fenêtre du dock existe' ([U]::FindWindow([NullString]::Value, "Bulle $([char]0x2013) dock") -ne [IntPtr]::Zero)
Start-Process $e -ArgumentList '--recherche' -Wait; Start-Sleep 3; Photo '2-recherche'; Ok 'la recherche s''ouvre' ([U]::FindWindow([NullString]::Value, "Search $([char]0xB7) Bulle") -ne [IntPtr]::Zero)
[System.Windows.Forms.SendKeys]::SendWait('12*4'); Start-Sleep 2; Photo '3-calcul'; [System.Windows.Forms.SendKeys]::SendWait('{ENTER}'); Start-Sleep 2; Ok 'le calcul est copié' ((Get-Clipboard) -eq '48')
Set-Clipboard 'copie d essai'; Start-Sleep 3; Ok 'copie gardée' ((Get-Content "$env:LOCALAPPDATA\Bulle\copies.json" -Raw -ErrorAction SilentlyContinue) -match 'copie d essai')
$s = [System.Windows.Forms.Screen]::PrimaryScreen; [U]::SetCursorPos($s.Bounds.Width / 2, $s.WorkingArea.Bottom - 34) | Out-Null; Start-Sleep 2; Photo '4-loupe'; [U]::SetCursorPos(300, 200) | Out-Null; Start-Sleep 2; Photo '5-repos'
Start-Process $e -ArgumentList '--dock' -Wait; Start-Sleep 2; Photo '6-cache'; $n = Ecart '5-repos' '6-cache'; "points du dock au repos : $n"; Ok 'le dock se voit au repos' ($n -gt 800)
Start-Process $e -ArgumentList '--dock' -Wait; Start-Sleep 2; Photo '7-revenu'; Ok 'le dock revient' ((Ecart '7-revenu' '6-cache') -gt 800)
$p.Refresh(); $a = $p.TotalProcessorTime.TotalSeconds; Start-Sleep 10; $p.Refresh(); $c = $p.TotalProcessorTime.TotalSeconds - $a; "processeur au repos : $([math]::Round($c * 10, 1)) %, mémoire : $([math]::Round($p.WorkingSet64 / 1MB)) Mo"; Ok 'calme au repos' ($c -lt 1.5)
Start-Process $e -ArgumentList '--quitter' -Wait; Start-Sleep 3; $p.Refresh(); Ok 'se ferme' $p.HasExited; Get-Content "$o\journal.txt" -ErrorAction SilentlyContinue | Select-Object -First 30
Remove-Item "$d\opengl32.dll", "$d\libgallium_wgl.dll"; Start-Process "$d\desinstaller.exe" -ArgumentList '/S' -Wait; Start-Sleep 4; Ok 'désinstallée' (-not (Test-Path $e)); exit $script:ko
