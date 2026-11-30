trigger:
- main

pool:
  vmImage: 'windows-latest'

steps:
- powershell: |
    Write-Host "Hello from Azure DevOps Pipeline"
    Write-Host "Agent: $(Agent.MachineName)"
  displayName: 'Pipeline Test'
