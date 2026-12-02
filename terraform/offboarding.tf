resource "aws_iam_role_policy" "offboarding" {
  name = "medewerkers-uit-dienst"
  role = aws_iam_role.portaal_onboarding.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["cognito-idp:ListUsers", "cognito-idp:AdminDisableUser", "cognito-idp:AdminUserGlobalSignOut"]
        Resource = aws_cognito_user_pool.medewerkers.arn
      },
      {
        Effect   = "Allow"
        Action   = "ec2:StopInstances"
        Resource = "arn:aws:ec2:eu-central-1:${data.aws_caller_identity.onboarding.account_id}:instance/*"
        Condition = {
          StringEquals = { "ec2:ResourceTag/Functie" = ["IT", "Financien"] }
          StringLike   = { "ec2:ResourceTag/Aanvraagnummer" = "HR-*" }
        }
      }
    ]
  })
}
