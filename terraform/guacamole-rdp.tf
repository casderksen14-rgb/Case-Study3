resource "aws_vpc_security_group_egress_rule" "portaal_naar_it_rdp" {
  security_group_id            = aws_security_group.portaal.id
  referenced_security_group_id = aws_security_group.werkplek_it.id
  description                  = "Guacamole naar private IT-werkplekken"
  ip_protocol                  = "tcp"
  from_port                    = 3389
  to_port                      = 3389
}

resource "aws_vpc_security_group_ingress_rule" "it_rdp_vanaf_portaal" {
  security_group_id            = aws_security_group.werkplek_it.id
  referenced_security_group_id = aws_security_group.portaal.id
  description                  = "RDP vanaf de portaalserver"
  ip_protocol                  = "tcp"
  from_port                    = 3389
  to_port                      = 3389
}
