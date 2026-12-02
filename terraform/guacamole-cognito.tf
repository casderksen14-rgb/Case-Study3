resource "aws_cognito_user_pool_domain" "guacamole" {
  domain       = "hr-guacamole-${data.aws_caller_identity.onboarding.account_id}-euc1"
  user_pool_id = aws_cognito_user_pool.medewerkers.id
}

resource "aws_cognito_user_pool_client" "guacamole" {
  name                                 = "hr-guacamole"
  user_pool_id                         = aws_cognito_user_pool.medewerkers.id
  generate_secret                      = true
  supported_identity_providers         = ["COGNITO"]
  allowed_oauth_flows_user_pool_client = true
  allowed_oauth_flows                  = ["code"]
  allowed_oauth_scopes                 = ["openid"]
  callback_urls                        = ["http://127.0.0.1:8083/oauth2/callback", "http://127.0.0.1:8084/oauth2/callback"]
  logout_urls                          = ["http://127.0.0.1:8083/", "http://127.0.0.1:8084/"]
  prevent_user_existence_errors        = "ENABLED"
}

output "guacamole_client_id" {
  value = aws_cognito_user_pool_client.guacamole.id
}
