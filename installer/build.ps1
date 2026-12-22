$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$stage = Join-Path $env:TEMP ('podkop-build-' + [Guid]::NewGuid().ToString('N'))
$sub = Join-Path $stage 'subscriptions'
New-Item -ItemType Directory -Path $sub | Out-Null
$utf8 = [System.Text.UTF8Encoding]::new($false)
function Copy-PosixText($Source, $Destination) {
    $text = [IO.File]::ReadAllText($Source).Replace("`r`n", "`n")
    [IO.File]::WriteAllText($Destination, $text.TrimEnd() + "`n", $utf8)
}
foreach ($file in 'install-router.sh','setup-addon.sh','podkop-xhttp.init','assets.txt') {
    Copy-PosixText (Join-Path $PSScriptRoot $file) (Join-Path $stage $file)
}
foreach ($file in Get-ChildItem (Join-Path $root 'subscriptions') -File | Where-Object Extension -NE '.cjs') {
    Copy-PosixText $file.FullName (Join-Path $sub $file.Name)
}
$archive = Join-Path $stage 'payload.tar.gz'
tar.exe -czf $archive -C $stage install-router.sh setup-addon.sh podkop-xhttp.init assets.txt subscriptions
if ($LASTEXITCODE) { throw 'tar.exe failed' }
$header = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'header.sh')).Replace("`r`n", "`n").TrimEnd()
$payload = [Convert]::ToBase64String([IO.File]::ReadAllBytes($archive), 'InsertLineBreaks').Replace("`r`n", "`n")
$output = Join-Path $root 'podkop-openwrt-install.sh'
[IO.File]::WriteAllText($output, "$header`n$payload`n", $utf8)
[IO.File]::WriteAllText("$output.sha256", (Get-FileHash $output -Algorithm SHA256).Hash.ToLowerInvariant() + "`n", $utf8)
foreach ($file in Get-ChildItem -LiteralPath $sub -File) { Remove-Item -LiteralPath $file.FullName }
Remove-Item -LiteralPath $sub
foreach ($file in Get-ChildItem -LiteralPath $stage -File) { Remove-Item -LiteralPath $file.FullName }
Remove-Item -LiteralPath $stage
Get-Item -LiteralPath $output
