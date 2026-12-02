resource "aws_security_group" "werkplek_financien" {
  name        = "hr-werkplek-financien-sg"
  description = "Private financiele werkplekken"
  vpc_id      = aws_vpc.hr.id
}

resource "aws_iam_role" "werkplek_financien" {
  name               = "hr-werkplek-financien-ssm"
  assume_role_policy = aws_iam_role.werkplek_ssm.assume_role_policy
}

resource "aws_iam_role_policy_attachment" "werkplek_financien_ssm" {
  role       = aws_iam_role.werkplek_financien.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "werkplek_financien" {
  name = "hr-werkplek-financien-ssm"
  role = aws_iam_role.werkplek_financien.name
}

resource "aws_vpc_security_group_egress_rule" "fin_naar_ssm" {
  security_group_id            = aws_security_group.werkplek_financien.id
  referenced_security_group_id = aws_security_group.ssm_endpoints.id
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
}

resource "aws_vpc_security_group_ingress_rule" "ssm_vanaf_fin" {
  security_group_id            = aws_security_group.ssm_endpoints.id
  referenced_security_group_id = aws_security_group.werkplek_financien.id
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
}

resource "aws_vpc_security_group_ingress_rule" "fin_rdp_vanaf_portaal" {
  security_group_id            = aws_security_group.werkplek_financien.id
  referenced_security_group_id = aws_security_group.portaal.id
  ip_protocol                  = "tcp"
  from_port                    = 3389
  to_port                      = 3389
}

resource "aws_vpc_security_group_egress_rule" "portaal_naar_fin_rdp" {
  security_group_id            = aws_security_group.portaal.id
  referenced_security_group_id = aws_security_group.werkplek_financien.id
  ip_protocol                  = "tcp"
  from_port                    = 3389
  to_port                      = 3389
}

resource "aws_launch_template" "onboarding_financien" {
  name          = "hr-onboarding-financien"
  image_id      = aws_instance.werkplek_it.ami
  instance_type = aws_instance.werkplek_it.instance_type
  iam_instance_profile { name = aws_iam_instance_profile.werkplek_financien.name }
  network_interfaces {
    device_index                = 0
    subnet_id                   = aws_subnet.werkplekken.id
    security_groups             = [aws_security_group.werkplek_financien.id]
    associate_public_ip_address = false
  }
  block_device_mappings {
    device_name = data.aws_ami.onboarding_it.root_device_name
    ebs {
      volume_type           = "gp3"
      volume_size           = 40
      encrypted             = true
      delete_on_termination = true
    }
  }
  metadata_options { http_tokens = "required" }
  tag_specifications {
    resource_type = "instance"
    tags          = { Functie = "Financien" }
  }
  depends_on = [aws_iam_role_policy_attachment.werkplek_financien_ssm,
  aws_vpc_security_group_egress_rule.fin_naar_ssm, aws_vpc_security_group_ingress_rule.ssm_vanaf_fin]
}

resource "aws_iam_role_policy" "onboarding_financien" {
  name = "start-financiele-werkplek"
  role = aws_iam_role.portaal_onboarding.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect      = "Allow"
        Action      = "ec2:RunInstances"
        NotResource = ["arn:aws:ec2:eu-central-1:*:subnet/*", "arn:aws:ec2:eu-central-1:*:network-interface/*"]
        Condition   = { ArnEquals = { "ec2:LaunchTemplate" = aws_launch_template.onboarding_financien.arn } }
      },
      {
        Effect   = "Allow"
        Action   = "ec2:RunInstances"
        Resource = [aws_subnet.werkplekken.arn, "arn:aws:ec2:eu-central-1:${data.aws_caller_identity.onboarding.account_id}:network-interface/*"]
        Condition = {
          ArnEquals = { "ec2:LaunchTemplate" = aws_launch_template.onboarding_financien.arn }
          Bool      = { "ec2:IsLaunchTemplateResource" = "true" }
        }
      },
      {
        Effect    = "Allow"
        Action    = "iam:PassRole"
        Resource  = aws_iam_role.werkplek_financien.arn
        Condition = { StringEquals = { "iam:PassedToService" = "ec2.amazonaws.com" } }
      }
    ]
  })
}
