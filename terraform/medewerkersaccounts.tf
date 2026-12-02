resource "aws_cognito_user_pool" "medewerkers" {
  name                = "hr-medewerkers"
  deletion_protection = "ACTIVE"

  admin_create_user_config {
    allow_admin_create_user_only = true
  }
}

resource "aws_cognito_user_group" "medewerker" {
  name         = "Medewerker"
  user_pool_id = aws_cognito_user_pool.medewerkers.id
  description  = "Medewerkers met een eigen werkplek"
}

resource "aws_iam_role_policy" "medewerkersaccounts" {
  name = "maak-medewerkersaccounts"
  role = aws_iam_role.portaal_onboarding.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "cognito-idp:AdminGetUser",
        "cognito-idp:AdminCreateUser",
        "cognito-idp:AdminAddUserToGroup"
      ]
      Resource = aws_cognito_user_pool.medewerkers.arn
    }]
  })
}

output "medewerkers_pool_id" {
  value = aws_cognito_user_pool.medewerkers.id
}
