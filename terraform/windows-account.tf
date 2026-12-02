resource "aws_iam_role_policy" "windows_account" {
  name = "windows-account-inrichten"
  role = aws_iam_role.portaal_onboarding.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "ssm:SendCommand"
        Resource = "arn:aws:ssm:eu-central-1::document/AWS-RunPowerShellScript"
      },
      {
        Effect    = "Allow"
        Action    = "ssm:SendCommand"
        Resource  = "arn:aws:ec2:eu-central-1:${data.aws_caller_identity.onboarding.account_id}:instance/*"
        Condition = { StringEquals = { "ssm:resourceTag/Functie" = ["IT", "Financien"] } }
      },
      {
        Effect   = "Allow"
        Action   = "ssm:GetCommandInvocation"
        Resource = "*"
      }
    ]
  })
}
