variable "beheer_cidr" {
  type        = string
  description = "Publiek IPv4-adres voor SSH-beheer, met /32"
}

resource "aws_security_group" "portaal" {
  name        = "hr-portaal-sg"
  description = "Firewall voor de EC2-portaalserver"
  vpc_id      = aws_vpc.hr.id

  tags = {
    Name = "hr-portaal-sg"
  }
}

resource "aws_vpc_security_group_ingress_rule" "ssh_beheer" {
  security_group_id = aws_security_group.portaal.id
  description       = "SSH vanaf het beheeradres"
  ip_protocol       = "tcp"
  from_port         = 22
  to_port           = 22
  cidr_ipv4         = var.beheer_cidr
}

resource "aws_vpc_security_group_egress_rule" "https_uit" {
  security_group_id = aws_security_group.portaal.id
  description       = "HTTPS voor downloads en AWS-diensten"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"
}
