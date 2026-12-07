<#
+==============================================================+
|                                                              |
|  ACTIVE DIRECTORY MEMBERSHIP TOOL                            |
|  View or export user and group memberships                   |
|                                                              |
+--------------------------------------------------------------+
|  Version : 2.0                                               |
|  Date    : 2026-12-07                                        |
|  Author  : MehdiShiri                                        |
|  Website : dcfort.com                                        |
+==============================================================+
#>

# Best effort: set Consolas, bold, approximately 12 points in the
# classic Windows console. Windows Terminal may ignore this setting.
try {
    if (-not ('ConsoleFontHelper' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public static class ConsoleFontHelper {
    [StructLayout(LayoutKind.Sequential)]
    public struct COORD { public short X; public short Y; }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct CONSOLE_FONT_INFOEX {
        public uint cbSize;
        public uint nFont;
        public COORD dwFontSize;
        public int FontFamily;
        public int FontWeight;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)]
        public string FaceName;
    }

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern IntPtr GetStdHandle(int nStdHandle);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    public static extern bool GetCurrentConsoleFontEx(IntPtr h, bool maximumWindow, ref CONSOLE_FONT_INFOEX info);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    public static extern bool SetCurrentConsoleFontEx(IntPtr h, bool maximumWindow, ref CONSOLE_FONT_INFOEX info);

    public static bool SetFont() {
        var info = new CONSOLE_FONT_INFOEX();
        info.cbSize = (uint)Marshal.SizeOf(typeof(CONSOLE_FONT_INFOEX));
        IntPtr handle = GetStdHandle(-11);
        if (!GetCurrentConsoleFontEx(handle, false, ref info)) return false;
        info.FaceName = "Consolas";
        info.dwFontSize.X = 0;
        info.dwFontSize.Y = 16;
        info.FontFamily = 54;
        info.FontWeight = 700;
        return SetCurrentConsoleFontEx(handle, false, ref info);
    }
}
'@ -ErrorAction Stop
    }
    $null = [ConsoleFontHelper]::SetFont()
}
catch {
    # Continue if font settings cannot be changed.
}

try {
    Import-Module ActiveDirectory -ErrorAction Stop
}
catch {
    Write-Host "The Active Directory module could not be loaded: $($_.Exception.Message)" -ForegroundColor Red
    return
}

function Show-Banner {
    Write-Host @"
+==============================================================+
|                                                              |
|  ACTIVE DIRECTORY MEMBERSHIP TOOL                            |
|  View or export user and group memberships                   |
|                                                              |
+--------------------------------------------------------------+
|  Version : 2.0                                               |
|  Date    : 2026-12-07                                        |
|  Author  : MehdiShiri                                        |
|  Website : dcfort.com                                        |
+==============================================================+
"@ -ForegroundColor Yellow
}

function Get-SafeFileName([string]$Name) {
    foreach ($char in [System.IO.Path]::GetInvalidFileNameChars()) {
        $Name = $Name.Replace([string]$char, '_')
    }
    $Name = $Name.TrimEnd([char[]]' .')
    if ([string]::IsNullOrWhiteSpace($Name)) { return 'Export' }
    return $Name
}

Show-Banner

while ($true) {
    $inputName = (Read-Host "Enter a username or group name (9 to exit)").Trim()
    if ($inputName -eq '9') { break }
    if ([string]::IsNullOrWhiteSpace($inputName)) {
        Write-Host "The name cannot be empty." -ForegroundColor Yellow
        continue
    }

    try {
        $users = @(Get-ADUser -Filter {
            Name -eq $inputName -or SamAccountName -eq $inputName -or UserPrincipalName -eq $inputName
        } -ErrorAction Stop)
        $groups = @(Get-ADGroup -Filter {
            Name -eq $inputName -or SamAccountName -eq $inputName
        } -ErrorAction Stop)

        $matches = @()
        foreach ($user in $users) {
            $matches += [PSCustomObject]@{ Type = 'User'; Object = $user }
        }
        foreach ($group in $groups) {
            $matches += [PSCustomObject]@{ Type = 'Group'; Object = $group }
        }

        if ($matches.Count -eq 0) {
            Write-Host "No matching user or group was found." -ForegroundColor Yellow
        }
        else {
            $selected = $null
            if ($matches.Count -eq 1) {
                $selected = $matches[0]
            }
            else {
                Write-Host "Multiple matches were found:" -ForegroundColor Yellow
                for ($i = 0; $i -lt $matches.Count; $i++) {
                    $item = $matches[$i]
                    Write-Host ("{0}. [{1}] {2} ({3}) - {4}" -f ($i + 1), $item.Type, $item.Object.Name, $item.Object.SamAccountName, $item.Object.DistinguishedName)
                }
                $selection = Read-Host "Enter a number to select, or press Enter to return"
                $number = 0
                if ([int]::TryParse($selection, [ref]$number) -and $number -ge 1 -and $number -le $matches.Count) {
                    $selected = $matches[$number - 1]
                }
                elseif (-not [string]::IsNullOrWhiteSpace($selection)) {
                    Write-Host "Invalid selection." -ForegroundColor Yellow
                }
            }

            if ($null -ne $selected) {
                $object = $selected.Object
                if ($selected.Type -eq 'Group') {
                    $results = @(Get-ADGroupMember -Identity $object -ErrorAction Stop | Sort-Object Name)
                    $heading = "Direct members of group: $($object.Name)"
                    $filePrefix = 'Members'
                }
                else {
                    $results = @(Get-ADPrincipalGroupMembership -Identity $object -ErrorAction Stop | Sort-Object Name)
                    $heading = "Direct groups of user: $($object.Name) ($($object.SamAccountName))"
                    $filePrefix = 'Groups'
                }

                $lines = @()
                for ($i = 0; $i -lt $results.Count; $i++) {
                    $lines += "$(($i + 1)). $($results[$i].Name)"
                }
                if ($lines.Count -eq 0) { $lines = @('No results found.') }
                $report = @($heading, "Total: $($results.Count)", '') + $lines

                Write-Host "`n1. View results on screen"
                Write-Host "2. Save results to a text file"
                Write-Host "0. Return to the main menu"
                $action = Read-Host 'Choose an option'

                switch ($action) {
                    '1' {
                        Write-Host ''
                        $report | ForEach-Object { Write-Host $_ }
                    }
                    '2' {
                        $safeName = Get-SafeFileName $object.Name
                        $filePath = Join-Path -Path (Get-Location).Path -ChildPath "$filePrefix-$safeName.txt"
                        Set-Content -Path $filePath -Value $report -Encoding UTF8 -ErrorAction Stop
                        Write-Host "File saved: $filePath" -ForegroundColor Green
                    }
                    '0' { }
                    default { Write-Host 'Invalid option.' -ForegroundColor Yellow }
                }
            }
        }
    }
    catch {
        Write-Host "Error: $($_.Exception.Message)" -ForegroundColor Red
    }

    $next = Read-Host "Press Enter to return to the main menu, or enter 9 to exit"
    if ($next.Trim() -eq '9') { break }
}

Write-Host 'Done.'
