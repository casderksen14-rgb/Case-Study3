data "aws_caller_identity" "onboarding" {}

data "aws_ami" "onboarding_it" {
  filter {
    name   = "image-id"
    values = [aws_instance.werkplek_it.ami]
  }
}

resource "aws_launch_template" "onboarding_it" {
  name          = "hr-onboarding-it"
  image_id      = aws_instance.werkplek_it.ami
  instance_type = aws_instance.werkplek_it.instance_type

  iam_instance_profile {
    name = aws_iam_instance_profile.werkplek_ssm.name
  }

  network_interfaces {
    device_index                = 0
    subnet_id                   = aws_subnet.werkplekken.id
    security_groups             = [aws_security_group.werkplek_it.id]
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

  metadata_options {
    http_tokens = "required"
  }

  tag_specifications {
    resource_type = "instance"
    tags          = { Functie = "IT" }
  }
}

resource "aws_iam_role" "portaal_onboarding" {
  name               = "hr-portaal-onboarding"
  assume_role_policy = aws_iam_role.werkplek_ssm.assume_role_policy
}

resource "aws_iam_instance_profile" "portaal_onboarding" {
  name = "hr-portaal-onboarding"
  role = aws_iam_role.portaal_onboarding.name
}

resource "aws_iam_role_policy" "portaal_onboarding" {
  name = "start-it-werkplek"
  role = aws_iam_role.portaal_onboarding.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["ec2:DescribeInstances", "ssm:DescribeInstanceInformation", "ssm:DescribeInstanceAssociationsStatus"]
        Resource = "*"
      },
      {
        Effect      = "Allow"
        Action      = "ec2:RunInstances"
        NotResource = ["arn:aws:ec2:eu-central-1:*:subnet/*", "arn:aws:ec2:eu-central-1:*:network-interface/*"]
        Condition   = { ArnEquals = { "ec2:LaunchTemplate" = aws_launch_template.onboarding_it.arn } }
      },
      {
        Effect = "Allow"
        Action = "ec2:RunInstances"
        Resource = [
          aws_subnet.werkplekken.arn,
          "arn:aws:ec2:eu-central-1:${data.aws_caller_identity.onboarding.account_id}:network-interface/*"
        ]
        Condition = {
          ArnEquals = { "ec2:LaunchTemplate" = aws_launch_template.onboarding_it.arn }
          Bool      = { "ec2:IsLaunchTemplateResource" = "true" }
        }
      },
      {
        Effect    = "Allow"
        Action    = "ec2:CreateTags"
        Resource  = "arn:aws:ec2:eu-central-1:${data.aws_caller_identity.onboarding.account_id}:instance/*"
        Condition = { StringEquals = { "ec2:CreateAction" = "RunInstances" } }
      },
      {
        Effect    = "Allow"
        Action    = "iam:PassRole"
        Resource  = aws_iam_role.werkplek_ssm.arn
        Condition = { StringEquals = { "iam:PassedToService" = "ec2.amazonaws.com" } }
      }
    ]
  })
}

resource "aws_vpc_security_group_ingress_rule" "ssm_vanaf_portaal" {
  security_group_id            = aws_security_group.ssm_endpoints.id
  referenced_security_group_id = aws_security_group.portaal.id
  description                  = "SSM-statuscontrole vanaf de portaalserver"
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
}
