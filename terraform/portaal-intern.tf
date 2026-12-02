resource "aws_route53_zone" "hr_intern" {
  name = "hr.internal"
  vpc {
    vpc_id = aws_vpc.hr.id
  }
}

resource "aws_route53_record" "portaal_intern" {
  zone_id = aws_route53_zone.hr_intern.zone_id
  name    = "portaal.hr.internal"
  type    = "A"
  ttl     = 60
  records = [aws_instance.portaal.private_ip]
}

resource "aws_vpc_security_group_egress_rule" "hr_naar_portaal_https" {
  security_group_id            = aws_security_group.werkplek_hr.id
  referenced_security_group_id = aws_security_group.portaal.id
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
}

resource "aws_vpc_security_group_ingress_rule" "portaal_vanaf_hr_https" {
  security_group_id            = aws_security_group.portaal.id
  referenced_security_group_id = aws_security_group.werkplek_hr.id
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
}
