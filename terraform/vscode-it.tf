resource "aws_ssm_document" "vscode_it" {
  name            = "HR-Installeer-VSCode-IT"
  document_type   = "Command"
  document_format = "JSON"

  content = jsonencode({
    schemaVersion = "2.2"
    description   = "Controleer en installeer VS Code 1.148.0 op Windows."
    mainSteps = [{
      action       = "aws:runPowerShellScript"
      name         = "InstalleerVSCode"
      precondition = { StringEquals = ["platformType", "Windows"] }
      inputs = {
        timeoutSeconds = "900"
        runCommand = [<<-PS1
          $ErrorActionPreference = 'Stop'
          $code = Join-Path $env:ProgramFiles 'Microsoft VS Code\Code.exe'
          function Get-CodeVersion {
              if (Test-Path -LiteralPath $code) {
                  return ((Get-Item -LiteralPath $code).VersionInfo.ProductVersion -split '[ +]')[0]
              }
          }
          if ((Get-CodeVersion) -eq '1.148.0') {
              Write-Output "$env:COMPUTERNAME - VS Code 1.148.0 is al aanwezig."
              exit 0
          }
          $installer = Join-Path $env:TEMP ('vscode-' + [guid]::NewGuid() + '.exe')
          try {
              Read-S3Object -BucketName '${aws_s3_bucket.werkplek_software.bucket}' -Key 'vscode/1.148.0/VSCodeSetup-x64.exe' -Region eu-central-1 -File $installer | Out-Null
              $hash = (Get-FileHash -LiteralPath $installer -Algorithm SHA256).Hash
              if ($hash -ne '80E3C1814125F141AFD5E196C22A831ABFC5FDF4EE4087CF6B08C692E649F79C') {
                  throw 'De SHA256-hash wijkt af.'
              }
              $setup = Start-Process -FilePath $installer -ArgumentList '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /MERGETASKS=!runcode' -Wait -PassThru
              if ($setup.ExitCode -ne 0) { throw "Installatiecode: $($setup.ExitCode)" }
              $versie = Get-CodeVersion
              if ($versie -ne '1.148.0') { throw "Versiecontrole mislukt: $versie" }
              Write-Output "$env:COMPUTERNAME - VS Code $versie gecontroleerd op $code"
          } finally {
              Remove-Item -LiteralPath $installer -ErrorAction SilentlyContinue
          }
        PS1
        ]
      }
    }]
  })
}

resource "aws_ssm_association" "vscode_it" {
  name                = aws_ssm_document.vscode_it.name
  document_version    = aws_ssm_document.vscode_it.latest_version
  association_name    = "hr-vscode-it"
  schedule_expression = "rate(1 day)"

  targets {
    key    = "tag:Functie"
    values = ["IT"]
  }

  depends_on = [
    aws_iam_role_policy.werkplek_leest_vscode,
    aws_route_table_association.werkplekken,
    aws_vpc_security_group_egress_rule.werkplek_naar_s3
  ]
}
