# ===== Settings =====
$vCenter    = '################'    # change to your vCenter name
$UserName   = '######'				# Enter youre username
$Password   = '######'				# Enter youre Password
#$HostNames = '################'    # test first, then add the other two
$HostNames  = '################','################','################'

# ===== Connect =====
Set-PowerCLIConfiguration -InvalidCertificateAction Ignore -Scope Session -Confirm:$false | Out-Null
Connect-VIServer -Server $vCenter

$report = foreach ($name in $HostNames) {
    try {
        $ErrorActionPreference = 'Stop'
        $vmh    = Get-VMHost -Name $name
        $esxcli = Get-EsxCli -VMHost $vmh -V2

        # 1) Create local user (skip if it already exists)
        if (-not ($esxcli.system.account.list.Invoke() | Where-Object UserID -eq $UserName)) {
            $esxcli.system.account.add.Invoke(@{
                id = $UserName; password = $Password; passwordconfirmation = $Password
                description = 'Local admin'
            }) | Out-Null
        }

        # 2) Administrator role
        $esxcli.system.permission.set.Invoke(@{ id = $UserName; role = 'Admin' }) | Out-Null

        # 3) Exception Users
        $ham  = Get-View $vmh.ExtensionData.ConfigManager.HostAccessManager
        $list = @($ham.QueryLockdownExceptions()) + $UserName | Where-Object { $_ } | Select-Object -Unique
        $ham.UpdateLockdownExceptions([string[]]$list)
        if ($ham.QueryLockdownExceptions() -notcontains $UserName) {
            throw "$UserName is not in Exception Users, lockdown skipped"
        }

        # 4) Strict Lockdown Mode
        $ham.UpdateViewData()
        if ($ham.LockdownMode -ne 'lockdownStrict') {
            if ($ham.LockdownMode -eq 'lockdownNormal') { $ham.ChangeLockdownMode('lockdownDisabled') }
            $ham.ChangeLockdownMode('lockdownStrict')
        }

        $ham.UpdateViewData()
        [pscustomobject]@{
            Host = $name; Lockdown = $ham.LockdownMode
            Exceptions = ($ham.QueryLockdownExceptions() -join ','); Result = 'OK'
        }
    }
    catch {
        [pscustomobject]@{ Host = $name; Lockdown = '?'; Exceptions = '?'; Result = $_.Exception.Message }
    }
}

$report | Format-Table -AutoSize -Wrap