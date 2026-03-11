Connect-AzAccount

$allAssignments = New-Object System.Collections.Generic.List[object]

function Add-DirectGroupAssignmentsFromScope {
    param(
        [string]$Scope,
        [string]$ScopeType,
        [string]$ScopeDisplayName,
        [string]$SubscriptionId = $null,
        [string]$SubscriptionName = $null
    )

    try {
        $assignments = Get-AzRoleAssignment -Scope $Scope -ErrorAction Stop | Where-Object {
            $_.ObjectType -eq "Group" -and $_.Scope -eq $Scope
        }

        foreach ($a in $assignments) {
            $allAssignments.Add([PSCustomObject]@{
                ScopeType          = $ScopeType
                ScopeDisplayName   = $ScopeDisplayName
                SubscriptionId     = $SubscriptionId
                SubscriptionName   = $SubscriptionName
                Scope              = $a.Scope
                RoleDefinitionName = $a.RoleDefinitionName
                GroupDisplayName   = $a.DisplayName
                GroupObjectId      = $a.ObjectId
            })
        }
    }
    catch {
        Write-Warning "Failed at scope [$Scope] : $($_.Exception.Message)"
    }
}

# Management groups
Get-AzManagementGroup | ForEach-Object {
    Add-DirectGroupAssignmentsFromScope `
        -Scope $_.Id `
        -ScopeType "ManagementGroup" `
        -ScopeDisplayName $_.DisplayName
}

# Subscriptions / RGs / Resources
Get-AzSubscription | ForEach-Object {
    $sub = $_

    try {
        Set-AzContext -SubscriptionId $sub.Id -ErrorAction Stop | Out-Null
    }
    catch {
        Write-Warning "Cannot set context to subscription [$($sub.Name)] [$($sub.Id)]"
        return
    }

    $subScope = "/subscriptions/$($sub.Id)"
    Add-DirectGroupAssignmentsFromScope `
        -Scope $subScope `
        -ScopeType "Subscription" `
        -ScopeDisplayName $sub.Name `
        -SubscriptionId $sub.Id `
        -SubscriptionName $sub.Name

    Get-AzResourceGroup | ForEach-Object {
        $rgScope = "/subscriptions/$($sub.Id)/resourceGroups/$($_.ResourceGroupName)"
        Add-DirectGroupAssignmentsFromScope `
            -Scope $rgScope `
            -ScopeType "ResourceGroup" `
            -ScopeDisplayName $_.ResourceGroupName `
            -SubscriptionId $sub.Id `
            -SubscriptionName $sub.Name
    }

    Get-AzResource | ForEach-Object {
        Add-DirectGroupAssignmentsFromScope `
            -Scope $_.ResourceId `
            -ScopeType "Resource" `
            -ScopeDisplayName $_.Name `
            -SubscriptionId $sub.Id `
            -SubscriptionName $sub.Name
    }
}

# Detailed direct-only assignments
$allAssignments |
    Sort-Object GroupDisplayName, ScopeType, Scope, RoleDefinitionName |
    Export-Csv ".\entra-groups-rbac-direct-only.csv" -NoTypeInformation -Encoding UTF8

# Unique groups with at least one direct RBAC assignment
$allAssignments |
    Sort-Object GroupObjectId -Unique |
    Select-Object GroupDisplayName, GroupObjectId |
    Export-Csv ".\entra-groups-with-direct-rbac.csv" -NoTypeInformation -Encoding UTF8
