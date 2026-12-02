[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [ValidatePattern('\AHR-[0-9]{4}-[0-9]{3,10}\z')]
    [string] $Aanvraagnummer,

    [Parameter(Mandatory)]
    [ValidatePattern('\A(?:[0-9]{1,3}\.){3}[0-9]{1,3}\z')]
    [string] $PortaalIp,

    [string] $AwsProfiel
)

$ErrorActionPreference = 'Stop'
$region = 'eu-central-1'
$jaar, $id = $Aanvraagnummer.Split('-')[1..2]
$id = [uint32] $id
$Aanvraagnummer = 'HR-{0}-{1:D3}' -f $jaar, $id
$where = "id = $id AND YEAR(aangemaakt_op) = $jaar AND functie = 'IT medewerker'"

function Invoke-HrSql([string] $Sql) {
    $mysql = 'sudo k3s kubectl exec -i deployment/mysql -- sh -c ''export MYSQL_PWD="$MYSQL_PASSWORD"; exec mysql --protocol=TCP -h 127.0.0.1 -u "$MYSQL_USER" "$MYSQL_DATABASE" --batch --skip-column-names'''
    $opdracht = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($mysql))
    $opAfstand = "bash /dev/fd/3 3< <(printf %s $opdracht | base64 -d)"
    $resultaat = "SET time_zone = '+00:00'; $Sql" | ssh -T -o ConnectTimeout=10 -o StrictHostKeyChecking=yes -i "$env:USERPROFILE\.ssh\hr-portaal" "ubuntu@$PortaalIp" $opAfstand
    if ($LASTEXITCODE -ne 0) { throw 'De databaseopdracht via SSH is mislukt.' }
    $resultaat
}

function Invoke-HrAws([string[]] $Argumenten) {
    $opties = @('--region', $region, '--output', 'json', '--no-cli-pager')
    if ($AwsProfiel) { $opties += @('--profile', $AwsProfiel) }
    $uitvoer = aws @Argumenten @opties
    if ($LASTEXITCODE -ne 0) { throw "AWS-opdracht mislukt: $($Argumenten[0..1] -join ' ')." }
    ($uitvoer -join [Environment]::NewLine) | ConvertFrom-Json
}

$select = "SELECT CONCAT_WS('|', status, COALESCE(ec2_instance_id, '')) FROM aanvragen WHERE $where;"
$rij = Invoke-HrSql $select
if (!$rij) { throw "IT-aanvraag $Aanvraagnummer bestaat niet." }
$status, $bestaandeKoppeling = $rij -split '\|', 2
if ($bestaandeKoppeling) {
    Write-Output "$Aanvraagnummer is al gekoppeld aan $bestaandeKoppeling."
    return
}
if ($status -notin @('Aangevraagd', 'In behandeling')) { throw "Aanvraagstatus $status staat verwerking niet toe." }

$voorbeeld = @(Invoke-HrAws @('ec2', 'describe-instances', '--filters',
    'Name=tag:Name,Values=hr-werkplek-it-test', 'Name=tag:Functie,Values=IT',
    'Name=instance-state-name,Values=running,stopped', '--query', 'Reservations[].Instances[]'))
if ($voorbeeld.Count -ne 1 -or !$voorbeeld[0].IamInstanceProfile.Arn) {
    throw 'Verwacht precies één bestaande IT-testwerkplek met een IAM-instanceprofiel.'
}
$bron = $voorbeeld[0]
if (!$PSCmdlet.ShouldProcess($Aanvraagnummer, 'Private Windows-werkplek aanmaken en koppelen')) { return }

$claim = Invoke-HrSql "UPDATE aanvragen SET status = 'In behandeling' WHERE $where AND ec2_instance_id IS NULL AND status = 'Aangevraagd'; $select"
if ($claim -ne 'In behandeling|') {
    throw 'De aanvraag is intussen gekoppeld of heeft een andere status. Voer de opdracht opnieuw uit om de actuele koppeling te zien.'
}

$bestaand = @(Invoke-HrAws @('ec2', 'describe-instances', '--filters',
    "Name=tag:Aanvraagnummer,Values=$Aanvraagnummer", 'Name=tag:Functie,Values=IT',
    "Name=subnet-id,Values=$($bron.SubnetId)", 'Name=instance-state-name,Values=pending,running,stopping,stopped',
    '--query', 'Reservations[].Instances[].InstanceId'))
if ($bestaand.Count -gt 1) { throw 'Er zijn meerdere werkplekken met dit aanvraagnummer.' }

$instance = $bestaand | Select-Object -First 1
if (!$instance) {
    $groepen = $bron.SecurityGroups.GroupId -join ','
    $instance = Invoke-HrAws @(
        'ec2', 'run-instances', '--count', '1', '--image-id', $bron.ImageId, '--instance-type', $bron.InstanceType,
        '--client-token', "hr-portaal-it-$Aanvraagnummer",
        '--iam-instance-profile', "Arn=$($bron.IamInstanceProfile.Arn)",
        '--network-interfaces', "DeviceIndex=0,SubnetId=$($bron.SubnetId),Groups=[$groepen],AssociatePublicIpAddress=false",
        '--block-device-mappings', "DeviceName=$($bron.RootDeviceName),Ebs={VolumeSize=40,VolumeType=gp3,Encrypted=true,DeleteOnTermination=true}",
        '--metadata-options', 'HttpTokens=required',
        '--tag-specifications', "ResourceType=instance,Tags=[{Key=Name,Value=hr-werkplek-it-$Aanvraagnummer},{Key=Functie,Value=IT},{Key=Aanvraagnummer,Value=$Aanvraagnummer}]",
        '--query', 'Instances[0].InstanceId'
    )
}
if ($instance -cnotmatch '\Ai-(?:[0-9a-f]{8}|[0-9a-f]{17})\z') { throw 'AWS gaf geen geldig instance-ID terug.' }

$gekoppeld = Invoke-HrSql "UPDATE aanvragen SET ec2_instance_id = '$instance' WHERE $where AND status = 'In behandeling' AND ec2_instance_id IS NULL; $select"
if ($gekoppeld -ne "In behandeling|$instance") {
    throw "Werkplek $instance bestaat, maar de databasekoppeling kon niet worden bevestigd."
}
Write-Output "$Aanvraagnummer is in behandeling en gekoppeld aan $instance."
