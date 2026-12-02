\# HR-portaal — Innovative Solutions



Dit project is ontwikkeld voor Case Study 3 van Network \& Cloud Automation bij Fontys HBO-ICT. Het automatiseert het aanmelden en afmelden van medewerkers en het beschikbaar stellen van een digitale Windows-werkplek.



\## Functionaliteiten



\- Medewerkers aanmelden via een HR-portaal.

\- Aanvragen en de voortgang van verwerking bekijken.

\- Automatisch een Windows-werkplek en medewerkersaccount aanmaken.

\- Een e-mailuitnodiging met eerste inloggegevens versturen.

\- Software installeren op basis van de functie.

\- Werkplekken via de browser openen met Apache Guacamole.

\- Medewerkers op naam zoeken en afmelden.

\- Bij offboarding de toegang blokkeren en de werkplek stoppen.

\- Maandelijks snapshots maken en deze 90 dagen bewaren.



\## Architectuur



De infrastructuur draait in AWS Frankfurt (`eu-central-1`) en wordt met Terraform ingericht.



| Onderdeel | Technologie | Functie |

|---|---|---|

| Infrastructure as Code | Terraform | AWS-infrastructuur en configuratie |

| Containerplatform | K3s op Ubuntu EC2 | Uitvoeren van de applicatiecontainers |

| HR-portaal | PHP | Medewerkers en aanvragen beheren |

| Portaaldatabase | MySQL | Aanvragen en procesgegevens opslaan |

| Centrale authenticatie | Amazon Cognito | Gebruikers aanmelden |

| Werkplektoegang | Apache Guacamole | Windows-werkplekken via de browser openen |

| Guacamole-database | PostgreSQL | Verbindingen en toegangsrechten opslaan |

| Digitale werkplekken | Windows Server 2022 op EC2 | Werkomgeving voor medewerkers |

| Applicatiebeheer | AWS Systems Manager | Rolgebonden software installeren |

| Werkplekopslag | Amazon EBS | Windows-schijven opslaan |

| Backups | EBS-snapshots en systemd-timers | Periodieke backups en opruiming |

| Softwaredistributie | Amazon S3 | Installatiebestanden beschikbaar stellen |



\## Onboarding



1\. HR meldt een medewerker aan en selecteert een functie.

2\. Het portaal slaat de aanvraag op.

3\. De onboardingservice verwerkt de aanvraag.

4\. Een Windows-werkplek en medewerkersaccount worden aangemaakt.

5\. De medewerker ontvangt een e-mailuitnodiging.

6\. De juiste applicatie wordt geïnstalleerd.

7\. De werkplek wordt aan de medewerker gekoppeld in Guacamole.

8\. De aanvraag wordt na de vereiste verwerkingsstappen afgerond.



Nieuwe gebruikersnamen worden gebaseerd op de naam van de medewerker, bijvoorbeeld `voornaam.achternaam`.



\### Rolgebonden applicaties



| Functie | Applicatie |

|---|---|

| IT-medewerker | Visual Studio Code |

| Financieel medewerker | LibreOffice Calc |



\## Offboarding



HR kan een medewerker via \*\*Medewerker afmelden\*\* opzoeken en afmelden.



De verwerking blokkeert het Cognito-account, trekt sessies en Guacamole-toegang in en stopt de gekoppelde EC2-werkplek. De voortgang is zichtbaar in het portaal.



De werkplekschijf blijft behouden. Het stoppen van een instance verwijdert de gegevens niet.



\## Backups en herstel



Maandelijks worden EBS-snapshots van de werkplekschijven gemaakt. Een aparte geplande taak ruimt snapshots op wanneer hun bewaartermijn van 90 dagen is verstreken.



De planning wordt uitgevoerd met systemd-timers op de portaalserver. AWS Data Lifecycle Manager kon binnen de schoolomgeving niet worden gebruikt door centraal opgelegde toegangsbeperkingen.



\### Uitgevoerde hersteltest



Een snapshot is teruggezet naar een tijdelijke EBS-schijf en aan een andere Windows-werkplek gekoppeld. Het VS Code-bestand is vanuit deze herstelkopie uitgelezen.



De SHA-256-hash kwam overeen met het origineel. De herstelschijf stond tijdens de bestandscontrole op alleen-lezen en is na afloop verwijderd.



Hiermee is bestandsherstel aangetoond. Het herstellen en opstarten van een volledige VM is nog niet getest.



> De bewaartermijn geldt per snapshot. Originele werkplekschijven worden niet automatisch na 90 dagen verwijderd.



\## Beveiliging



De omgeving gebruikt onder andere:



\- Centrale authenticatie via Amazon Cognito.

\- Toegangsrechten per medewerker voor de eigen werkplek.

\- Windows-werkplekken zonder publiek IP-adres.

\- Security groups voor het beperken van netwerkverkeer.

\- Kubernetes NetworkPolicies voor aanvullende netwerkafscherming.

\- IAM-rollen en policies voor automatische processen.

\- Beperking van SSH-toegang tot het beheer-IP.

\- Automatische intrekking van toegang bij offboarding.



Een volledige endpoint-securitybaseline en volledige validatie van alle netwerkregels staan nog open.



\## Repositorystructuur



| Map | Inhoud |

|---|---|

| `app/` | PHP-code van het HR-portaal |

| `terraform/` | Terraform-configuratie voor AWS |

| `k8s/` | Kubernetes-manifests en deploymentscripts |

| `k8s/migrations/` | Databasemigraties |

| `k8s/onboarding/` | Scripts en services voor onboarding, offboarding en snapshots |

| `k8s/guacamole-sso/` | Configuratie voor Guacamole en centrale aanmelding |



\## Infrastructuur beheren



\### Vereisten



\- Een AWS-account met voldoende rechten.

\- Een geconfigureerd AWS IAM Identity Center-profiel.

\- AWS CLI.

\- Terraform.

\- Een SSH-client en de juiste beheersleutel.

\- PowerShell voor de lokale beheerscripts.



\### AWS aanmelden



```powershell

aws sso login --profile <aws-profiel>



$env:AWS\_PROFILE = "<aws-profiel>"

$env:AWS\_DEFAULT\_REGION = "eu-central-1"



aws sts get-caller-identity

