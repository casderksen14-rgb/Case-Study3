resource "aws_iam_role" "werkplek_hr" {
  name               = "hr-werkplek-hr-ssm"
  assume_role_policy = aws_iam_role.werkplek_ssm.assume_role_policy
}

resource "aws_iam_role_policy_attachment" "werkplek_hr_ssm" {
  role       = aws_iam_role.werkplek_hr.name
  policy_arn = aws_iam_role_policy_attachment.werkplek_ssm.policy_arn
}

resource "aws_iam_instance_profile" "werkplek_hr" {
  name = "hr-werkplek-hr-ssm"
  role = aws_iam_role.werkplek_hr.name
}

resource "aws_security_group" "werkplek_hr" {
  name        = "hr-werkplek-hr-sg"
  description = "Private HR-testwerkplek"
  vpc_id      = aws_vpc.hr.id
}

resource "aws_vpc_security_group_egress_rule" "hr_naar_ssm" {
  security_group_id            = aws_security_group.werkplek_hr.id
  referenced_security_group_id = aws_security_group.ssm_endpoints.id
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
}

resource "aws_vpc_security_group_ingress_rule" "ssm_vanaf_hr" {
  security_group_id            = aws_security_group.ssm_endpoints.id
  referenced_security_group_id = aws_security_group.werkplek_hr.id
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
}

resource "aws_instance" "werkplek_hr" {
  ami                         = data.aws_ssm_parameter.windows_2022.value
  instance_type               = "t3.medium"
  iam_instance_profile        = aws_iam_instance_profile.werkplek_hr.name
  subnet_id                   = aws_subnet.werkplekken.id
  vpc_security_group_ids      = [aws_security_group.werkplek_hr.id]
  associate_public_ip_address = false

  root_block_device {
    volume_type = "gp3"
    volume_size = 40
    encrypted   = true
  }

  metadata_options {
    http_tokens = "required"
  }

  lifecycle {
    ignore_changes = [ami]
  }

  tags = {
    Name    = "hr-werkplek-hr-test"
    Functie = "HR"
  }

  depends_on = [
    aws_iam_role_policy_attachment.werkplek_hr_ssm,
    aws_vpc_security_group_egress_rule.hr_naar_ssm,
    aws_vpc_security_group_ingress_rule.ssm_vanaf_hr
  ]
}

output "hr_werkplek_id" {
  value = aws_instance.werkplek_hr.id
}
