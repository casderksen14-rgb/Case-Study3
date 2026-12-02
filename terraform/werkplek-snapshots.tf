resource "aws_iam_role_policy" "werkplek_snapshots_server" {
  name = "werkplekschijven-maandelijks-bewaren"
  role = aws_iam_role.portaal_onboarding.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["ec2:DescribeInstances", "ec2:DescribeSnapshots"]
        Resource = "*"
      },
      {
        Effect    = "Allow"
        Action    = "ec2:CreateSnapshots"
        Resource  = "arn:aws:ec2:eu-central-1:${data.aws_caller_identity.onboarding.account_id}:instance/*"
        Condition = { StringEquals = { "ec2:ResourceTag/Functie" = ["IT", "HR", "Financien"] } }
      },
      {
        Effect = "Allow"
        Action = "ec2:CreateSnapshots"
        Resource = [
          "arn:aws:ec2:eu-central-1:${data.aws_caller_identity.onboarding.account_id}:volume/*",
          "arn:aws:ec2:eu-central-1::snapshot/*"
        ]
      },
      {
        Effect    = "Allow"
        Action    = "ec2:CreateTags"
        Resource  = "arn:aws:ec2:eu-central-1::snapshot/*"
        Condition = { StringEquals = { "ec2:CreateAction" = "CreateSnapshots" } }
      },
      {
        Effect   = "Allow"
        Action   = "ec2:DeleteSnapshot"
        Resource = "arn:aws:ec2:eu-central-1::snapshot/*"
        Condition = {
          StringEquals = {
            "ec2:ResourceTag/HRBackupManaged" = "hr-portaal-maand"
            "ec2:ResourceTag/Project"         = "hr-portaal"
          }
        }
      }
    ]
  })
}

output "werkplek_backup_vpc_id" {
  value = aws_vpc.hr.id
}
