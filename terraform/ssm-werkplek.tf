resource "aws_iam_role" "werkplek_ssm" {
  name = "hr-werkplek-ssm"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "ec2.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "werkplek_ssm" {
  role       = aws_iam_role.werkplek_ssm.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "werkplek_ssm" {
  name = "hr-werkplek-ssm"
  role = aws_iam_role.werkplek_ssm.name
}

resource "aws_security_group" "ssm_endpoints" {
  name        = "hr-ssm-endpoints-sg"
  description = "Private Systems Manager endpoints"
  vpc_id      = aws_vpc.hr.id
}

resource "aws_vpc_security_group_egress_rule" "werkplek_naar_ssm" {
  security_group_id            = aws_security_group.werkplek_it.id
  referenced_security_group_id = aws_security_group.ssm_endpoints.id
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
}

resource "aws_vpc_security_group_ingress_rule" "ssm_vanaf_werkplek" {
  security_group_id            = aws_security_group.ssm_endpoints.id
  referenced_security_group_id = aws_security_group.werkplek_it.id
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
}

resource "aws_vpc_endpoint" "werkplek_ssm" {
  for_each = toset(["ssm", "ssmmessages"])

  vpc_id              = aws_vpc.hr.id
  service_name        = "com.amazonaws.eu-central-1.${each.key}"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = [aws_subnet.werkplekken.id]
  security_group_ids  = [aws_security_group.ssm_endpoints.id]
  private_dns_enabled = true

  tags = {
    Name = "hr-werkplek-${each.key}"
  }
}