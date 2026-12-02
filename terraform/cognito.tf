data "aws_caller_identity" "portaal" {}

resource "aws_cognito_user_pool" "portaal" {
  name = "hr-portaal"

  admin_create_user_config {
    allow_admin_create_user_only = true
  }
}

resource "aws_cognito_user_group" "hr" {
  name         = "HR"
  user_pool_id = aws_cognito_user_pool.portaal.id
  description  = "Mag aanvragen bekijken en indienen"
}

resource "aws_cognito_user_pool_domain" "portaal" {
  domain       = "hr-portaal-${data.aws_caller_identity.portaal.account_id}-euc1"
  user_pool_id = aws_cognito_user_pool.portaal.id
}

resource "aws_cognito_user_pool_client" "portaal" {
  name                                 = "hr-portaal-web"
  user_pool_id                         = aws_cognito_user_pool.portaal.id
  generate_secret                      = false
  supported_identity_providers         = ["COGNITO"]
  allowed_oauth_flows_user_pool_client = true
  allowed_oauth_flows                  = ["code"]
  allowed_oauth_scopes                 = ["openid"]
  callback_urls                        = ["http://localhost:8090/callback.php", "https://portaal.hr.internal/callback.php"]
  logout_urls                          = ["http://localhost:8090/", "https://portaal.hr.internal/"]
  prevent_user_existence_errors        = "ENABLED"
}

output "cognito_pool_id" {
  value = aws_cognito_user_pool.portaal.id
}

output "cognito_client_id" {
  value = aws_cognito_user_pool_client.portaal.id
}
