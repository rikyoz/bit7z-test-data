# Builds the MSI packages of the sfx.msi_signed.exe and sfx.msi_split_signed.exe fixtures, in this folder.
# Then, build.sh adds each package to an executable and signs it.
#
# The packages are minimal databases that cannot be installed, with a CAB archive (product.cab) in a stream:
#   product.msi        the CAB archive is in one contiguous block of the file.
#   product_split.msi  the CAB archive is in more than one block, as in most real packages. A reader that finds
#                      the CAB signature in the file and reads the data that follows gets a damaged archive:
#                      it must open the MSI package first.
#
# Requirements: Windows (the script uses the Windows Installer API and makecab).
#
# Usage: powershell -ExecutionPolicy Bypass -File build_msi.ps1
#
# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.

$ErrorActionPreference = 'Stop'

$TestFilesystem = Join-Path $PSScriptRoot '..\..\..\..\..\test_filesystem'
$CabFiles = 'Lorem Ipsum.pdf', 'folder\subfolder2\The quick brown fox.pdf', 'italy.svg'

# The values of MsiOpenDatabaseMode and MsiViewModify in the Windows Installer API.
$OpenDirect = 2
$OpenCreate = 3
$ModifyInsert = 1

# ---------- Windows Installer API ----------
# The objects have no type information for PowerShell: the script must call the members by name.
function Invoke-Member($Object, [string]$Name, [object[]]$Arguments = @(), [string]$Kind = 'InvokeMethod') {
    return $Object.GetType().InvokeMember($Name, [Reflection.BindingFlags]$Kind, $null, $Object, $Arguments)
}

function Invoke-Sql($Database, [string]$Sql, $Record = $null) {
    $view = Invoke-Member $Database 'OpenView' @($Sql)
    [void](Invoke-Member $view 'Execute')
    if ($null -ne $Record) {
        [void](Invoke-Member $view 'Modify' @($ModifyInsert, $Record))
    }
    [void](Invoke-Member $view 'Close')
}

function Add-Properties($Database, $Properties) {
    foreach ($name in $Properties.Keys) {
        Invoke-Sql $Database ("INSERT INTO ``Property`` (``Property``, ``Value``) VALUES ('{0}', '{1}')" -f
            $name, $Properties[$name])
    }
}

function Add-Stream($Database, [string]$Table, [string]$Name, [string]$Path) {
    $record = Invoke-Member $Installer 'CreateRecord' @(2)
    [void](Invoke-Member $record 'StringData' @(1, $Name) 'SetProperty')
    [void](Invoke-Member $record 'SetStream' @(2, $Path))
    Invoke-Sql $Database "SELECT ``Name``, ``Data`` FROM ``$Table``" $record
}

# The API closes the file only when all its objects are released.
function Close-Database($Database) {
    [void](Invoke-Member $Database 'Commit')
    [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($Database)
    [GC]::Collect()
    [GC]::WaitForPendingFinalizers()
}

# ---------- Packages ----------
function New-Package([string]$Path) {
    $database = Invoke-Member $Installer 'OpenDatabase' @($Path, $OpenCreate)
    Invoke-Sql $database ('CREATE TABLE `Property` (`Property` CHAR(72) NOT NULL, `Value` LONGCHAR NOT NULL ' +
        'LOCALIZABLE PRIMARY KEY `Property`)')
    Add-Properties $database ([ordered]@{
        ProductCode     = '{6F1C2B4E-8D3A-4C59-9E21-7B0A5D3C1E48}'
        UpgradeCode     = '{0D4E7A92-3B6C-4F18-A5E0-92C7B1D4E6F3}'
        ProductName     = 'bit7z test fixture'
        ProductVersion  = '1.0.0'
        ProductLanguage = '1033'
        Manufacturer    = 'bit7z'
    })
    Invoke-Sql $database ('CREATE TABLE `Media` (`DiskId` SHORT NOT NULL, `LastSequence` LONG NOT NULL, ' +
        '`DiskPrompt` CHAR(64) LOCALIZABLE, `Cabinet` CHAR(255), `VolumeLabel` CHAR(32), `Source` CHAR(72) ' +
        'PRIMARY KEY `DiskId`)')
    Invoke-Sql $database ("INSERT INTO ``Media`` (``DiskId``, ``LastSequence``, ``Cabinet``) " +
        "VALUES (1, $($CabFiles.Count), '#product.cab')")

    # The keys are the property identifiers (PID) of the summary information.
    $summaryValues = [ordered]@{
        2 = 'Installation Database'; 3 = 'bit7z test fixture'; 4 = 'bit7z'; 7 = 'x64;1033'
        9 = '{A3E58C17-2F4B-4D6A-8B90-C15E7D2F9A64}'; 14 = 200; 15 = 2
    }
    $summary = Invoke-Member $database 'SummaryInformation' @(20) 'GetProperty'
    foreach ($entry in $summaryValues.GetEnumerator()) {
        [void](Invoke-Member $summary 'Property' @($entry.Key, $entry.Value) 'SetProperty')
    }
    [void](Invoke-Member $summary 'Persist')
    [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($summary)
    return $database
}

function Build-Package([string]$Path) {
    $database = New-Package $Path
    Add-Stream $database '_Streams' 'product.cab' $Cab
    Close-Database $database
}

function Build-SplitPackage([string]$Path) {
    $placeholder = Join-Path $Work 'placeholder.bin'
    [IO.File]::WriteAllBytes($placeholder, [byte[]](0..4095 | ForEach-Object { $_ % 256 }))
    $database = New-Package $Path
    Invoke-Sql $database 'CREATE TABLE `Binary` (`Name` CHAR(72) NOT NULL, `Data` OBJECT NOT NULL PRIMARY KEY `Name`)'
    Add-Stream $database 'Binary' 'Placeholder' $placeholder
    Close-Database $database

    # In the other modes, the API writes all the file again, and the CAB archive is always contiguous.
    # In direct mode, the start of the CAB archive goes in the space of the deleted row.
    $database = Invoke-Member $Installer 'OpenDatabase' @($Path, $OpenDirect)
    Invoke-Sql $database "DELETE FROM ``Binary`` WHERE ``Name`` = 'Placeholder'"
    Add-Stream $database '_Streams' 'product.cab' $Cab
    # The API leaves a copy of the first bytes of the CAB archive in a free part of the file.
    # These rows overwrite it: otherwise, a search would find this copy, and not the archive.
    Add-Properties $database ([ordered]@{
        ARPCOMMENTS     = 'Test fixture of the bit7z project'
        ARPCONTACT      = 'bit7z'
        ARPHELPLINK     = 'https://github.com/rikyoz/bit7z'
        ARPURLINFOABOUT = 'https://github.com/rikyoz/bit7z'
    })
    Close-Database $database
}

# ---------- Checks ----------
# Latin-1 converts each byte to one character: thus, we can search for binary data in a string.
function Read-Binary([string]$Path) {
    return [Text.Encoding]::GetEncoding(28591).GetString([IO.File]::ReadAllBytes($Path))
}

function Test-Package([string]$Path, [bool]$Contiguous) {
    $package = Read-Binary $Path
    $archive = Read-Binary $Cab
    $signature = $package.IndexOf("MSCF`0`0`0`0", [StringComparison]::Ordinal)
    $start = $package.IndexOf($archive.Substring(0, 4096), [StringComparison]::Ordinal)
    if ($signature -lt 0 -or $signature -ne $start) {
        throw "${Path}: the first CAB signature is not the start of the CAB archive."
    }
    if (($package.IndexOf($archive, [StringComparison]::Ordinal) -ge 0) -ne $Contiguous) {
        throw "${Path}: expected a CAB archive with contiguous = $Contiguous."
    }
}

# ---------- Build ----------
$Work = Join-Path ([IO.Path]::GetTempPath()) ([IO.Path]::GetRandomFileName())
[void](New-Item -ItemType Directory $Work)
try {
    $Cab = Join-Path $Work 'product.cab'
    $directives = @('.Set CabinetNameTemplate=product.cab', ".Set DiskDirectoryTemplate=`"$Work`"",
        '.Set CompressionType=MSZIP', '.Set MaxDiskSize=0', '.Set Cabinet=on', '.Set Compress=on',
        ".Set RptFileName=`"$Work\setup.rpt`"", ".Set InfFileName=`"$Work\setup.inf`"")
    $directives += $CabFiles | ForEach-Object { "`"$((Resolve-Path (Join-Path $TestFilesystem $_)).Path)`"" }
    Set-Content (Join-Path $Work 'product.ddf') $directives -Encoding Default
    $log = makecab /F (Join-Path $Work 'product.ddf')
    if ($LASTEXITCODE -ne 0) { throw "makecab failed:`n$($log -join "`n")" }

    $Installer = New-Object -ComObject WindowsInstaller.Installer
    Build-Package (Join-Path $Work 'product.msi')
    Test-Package (Join-Path $Work 'product.msi') $true
    Build-SplitPackage (Join-Path $Work 'product_split.msi')
    Test-Package (Join-Path $Work 'product_split.msi') $false

    foreach ($name in 'product.msi', 'product_split.msi') {
        Copy-Item (Join-Path $Work $name) $PSScriptRoot
        Write-Output ('{0,7} {1}' -f (Get-Item (Join-Path $PSScriptRoot $name)).Length, $name)
    }
} finally {
    Remove-Item $Work -Recurse -Force
}
