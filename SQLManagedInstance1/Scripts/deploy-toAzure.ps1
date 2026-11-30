Param(
    [string] $ResourceGroupLocation = 'japaneast',
    [string] $WhatIf,
    [string] $TemplateStorageAccountName = 'blobjapneasemj',
    [string] $StorageContainerName = 'iac',
    [string] $TemplateFile = '..\Deployment.json',
    [string] $TemplateParametersFile = '..\Deployment.param.json',
    [string] $ArtifactStagingDirectory = 'C:\CodeRepos\Parameters',
    [string] $ValidateOnly,
    [string] $SubscriptionId = '3732c28c-8826-4e4c-860b-217e8dfb09b7',
    [string] $BuildDefinitionName = 'ManualDeployment-CI-CD'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3

#Import-Module Az -Force
if ($WhatIf -eq 'true') {
    $isWhatIf = $true
}
elseif ($WhatIf -eq 'false') {
    $isWhatIf = $false
}
else {
    $isWhatIf = $true
}

if ($ValidateOnly -eq 'true') {
    $isValidateOnly = $true
}
elseif ($ValidateOnly -eq 'false') {
    $isValidateOnly = $false
}
else {
    $isValidateOnly = $false
}

function Format-ValidationOutput {
    param ($ValidationOutput, [int] $Depth = 0)
    Set-StrictMode -Off
    return @($ValidationOutput | Where-Object { $_ -ne $null } | ForEach-Object { @('  ' * $Depth + ': ' + $_.Message) + @(Format-ValidationOutput @($_.Details) ($Depth + 1)) })
}

$OptionalParameters = New-Object -TypeName Hashtable
$TemplateFile = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($PSScriptRoot, $TemplateFile))
$TemplateParametersFile = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($PSScriptRoot, $TemplateParametersFile))
$BuildDefinitionName = $BuildDefinitionName -replace "-CI-CD", ""
 

$ArtifactStagingDirectory = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($PSScriptRoot, $ArtifactStagingDirectory))

 # Parse the parameter file and update the values of artifacts location and artifacts location SAS token if they are present
 $JsonParameters = Get-Content $TemplateParametersFile -Raw | ConvertFrom-Json
 if (($JsonParameters | Get-Member -Type NoteProperty 'parameters') -ne $null) {
     $JsonParameters = $JsonParameters.parameters
 }
 $ArtifactsLocationName = '_artifactsLocation'
 $ArtifactsLocationSasTokenName = '_artifactsLocationSasToken'   
 $OptionalParameters[$ArtifactsLocationName] = $JsonParameters | Select -Expand $ArtifactsLocationName -ErrorAction Ignore | Select -Expand 'value' -ErrorAction Ignore
 $OptionalParameters[$ArtifactsLocationSasTokenName] = $JsonParameters | Select -Expand $ArtifactsLocationSasTokenName -ErrorAction Ignore | Select -Expand 'value' -ErrorAction Ignore    
 Write-Output "Storage account name $TemplateStorageAccountName"
 $storageAccount = (Get-AzStorageAccount | Where-Object { $_.StorageAccountName -eq $TemplateStorageAccountName })  
 Write-Output "Storage account retrieved"  
# Generate a 12 hour SAS token for the artifacts location if one was not provided in the parameters file
 if ($null -eq $OptionalParameters[$ArtifactsLocationSasTokenName]) {
     $OptionalParameters[$ArtifactsLocationSasTokenName] = "?$(New-AzStorageContainerSASToken -Container $StorageContainerName -Context $StorageAccount.Context -Permission r -StartTime (Get-Date).Date -ExpiryTime (Get-Date).AddHours(12))"
 }
Set-AzContext -SubscriptionId $SubscriptionId

if ($isValidateOnly) {
    Write-Output "`n=== Performing template validation ==="
    $ValidationErrors = Format-ValidationOutput (Test-AzDeployment `
            -TemplateFile $TemplateFile `
            -TemplateParameterFile $TemplateParametersFile `
            -Location $ResourceGroupLocation `
            @OptionalParameters `
            -Verbose `
            -ErrorVariable ValidationErrors)
    if ($ValidationErrors) {
        Write-Output '', 'Validation returned the following errors:', @($ValidationErrors), '', 'Template is invalid.'
    }
    else {
        Write-Output '', 'Template is valid.'
    }
}
if ($isWhatIf) {
    Write-Output "`n=== Analyzing Deployment Changes (What-If) ==="
    $ErrorMessages = Format-ValidationOutput (New-AzDeployment `
        -TemplateFile $TemplateFile `
        -TemplateParameterFile $TemplateParametersFile `
        -Location $ResourceGroupLocation `
        @OptionalParameters `
        -Verbose `
        -WhatIf `
        -ErrorVariable WhatIfErrors)
    if ($WhatIfErrors) {
        Write-Output '', 'What-If deployment returned the following errors:', @($WhatIfErrors), '', 'What-If deployment failed.'
    }
    else {
        Write-Output '', 'What-If deployment completed successfully.'
    }
}
if (-not $isValidateOnly -and -not $isWhatIf) {
    Write-Output "`n=== Starting Deployment ==="
    New-AzDeployment -Name ((Get-ChildItem $TemplateFile).BaseName + '-' + $BuildDefinitionName + '-' + ((Get-Date).ToUniversalTime()).ToString('MMdd-HHmmss')) `
        -TemplateFile $TemplateFile `
        -TemplateParameterFile $TemplateParametersFile `
        -Location $ResourceGroupLocation `
        @OptionalParameters `
        -Verbose `
        -ErrorVariable ErrorMessages
    if ($ErrorMessages) {
        Write-Output '', 'Template deployment returned the following errors:', @(@($ErrorMessages) | ForEach-Object { $_.Exception.Message.TrimEnd("`r`n") })
        throw $ErrorMessages
    }
}
