locals {
  calc_object_arn = "${aws_s3_bucket.werkplek_software.arn}/libreoffice/26.8.3/LibreOffice_26.8.3_Win_x86-64.msi"
}

resource "aws_vpc_security_group_egress_rule" "fin_naar_s3" {
  security_group_id = aws_security_group.werkplek_financien.id
  prefix_list_id    = aws_vpc_endpoint.werkplek_s3.prefix_list_id
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}

resource "aws_iam_role_policy" "fin_leest_calc" {
  name = "lees-libreoffice-installer"
  role = aws_iam_role.werkplek_financien.name
  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "s3:GetObject", Resource = local.calc_object_arn }]
  })
}

resource "aws_ssm_document" "calc_financien" {
  name            = "HR-Installeer-Calc-Financien"
  document_type   = "Command"
  document_format = "JSON"
  content = jsonencode({
    schemaVersion = "2.2"
    description   = "Installeer LibreOffice 26.8.3 met Calc op financiele werkplekken."
    mainSteps = [{
      action       = "aws:runPowerShellScript"
      name         = "InstalleerCalc"
      precondition = { StringEquals = ["platformType", "Windows"] }
      inputs = {
        timeoutSeconds = "1800"
        runCommand = [<<-PS1
          $ErrorActionPreference = 'Stop'
          $calc = Join-Path $env:ProgramFiles 'LibreOffice\program\scalc.exe'
          function Test-CalcVersion {
              if (Test-Path -LiteralPath $calc) {
                  return (Get-Item -LiteralPath $calc).VersionInfo.ProductVersion -match '^26\.8\.3(\.|$)'
              }
              return $false
          }
          if (Test-CalcVersion) {
              Write-Output "$env:COMPUTERNAME - LibreOffice Calc 26.8.3 is al aanwezig."
              exit 0
          }
          $installer = Join-Path $env:TEMP ('libreoffice-' + [guid]::NewGuid() + '.msi')
          try {
              Read-S3Object -BucketName '${aws_s3_bucket.werkplek_software.bucket}' -Key 'libreoffice/26.8.3/LibreOffice_26.8.3_Win_x86-64.msi' -Region eu-central-1 -File $installer | Out-Null
              if ((Get-FileHash -LiteralPath $installer -Algorithm SHA256).Hash -ne '0E6918C273EABBDBBD800EE0DACBBF130A14C13C2E4CEC861B06DD59E015BF94') {
                  throw 'De LibreOffice-installer komt niet overeen met de vastgelegde SHA256-hash.'
              }
              $argumenten = '/i "' + $installer + '" /qn /norestart ALLUSERS=1'
              $setup = Start-Process -FilePath "$env:SystemRoot\System32\msiexec.exe" -ArgumentList $argumenten -Wait -PassThru
              if ($setup.ExitCode -notin @(0,3010)) { throw "LibreOffice-installatiecode $($setup.ExitCode)" }
              if (-not (Test-CalcVersion)) { throw 'De versiecontrole van LibreOffice Calc is mislukt.' }
              Write-Output "$env:COMPUTERNAME - LibreOffice Calc 26.8.3 gecontroleerd op $calc"
          } finally {
              Remove-Item -LiteralPath $installer -ErrorAction SilentlyContinue
          }
        PS1
        ]
      }
    }]
  })
}

resource "aws_ssm_association" "calc_financien" {
  name                = aws_ssm_document.calc_financien.name
  document_version    = aws_ssm_document.calc_financien.latest_version
  association_name    = "hr-calc-financien"
  schedule_expression = "rate(1 day)"
  targets {
    key    = "tag:Functie"
    values = ["Financien"]
  }
  depends_on = [aws_iam_role_policy.fin_leest_calc, aws_vpc_security_group_egress_rule.fin_naar_s3,
  aws_vpc_endpoint.werkplek_s3, aws_route_table_association.werkplekken]
}
