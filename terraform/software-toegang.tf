locals {
  vscode_object_arn = "${aws_s3_bucket.werkplek_software.arn}/vscode/1.148.0/VSCodeSetup-x64.exe"
}

resource "aws_route_table" "werkplekken" {
  vpc_id = aws_vpc.hr.id

  tags = {
    Name = "hr-werkplekken-routetabel"
  }
}

resource "aws_route_table_association" "werkplekken" {
  subnet_id      = aws_subnet.werkplekken.id
  route_table_id = aws_route_table.werkplekken.id
}

resource "aws_vpc_endpoint" "werkplek_s3" {
  vpc_id            = aws_vpc.hr.id
  service_name      = "com.amazonaws.eu-central-1.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [aws_route_table.werkplekken.id]

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = "*"
      Action    = "s3:GetObject"
      Resource  = local.vscode_object_arn
      Condition = {
        ArnEquals = {
          "aws:PrincipalArn" = aws_iam_role.werkplek_ssm.arn
        }
      }
      }, {
      Effect    = "Allow"
      Principal = "*"
      Action    = "s3:GetObject"
      Resource  = local.calc_object_arn
      Condition = {
        ArnEquals = { "aws:PrincipalArn" = aws_iam_role.werkplek_financien.arn }
      }
    }]
  })

  tags = {
    Name = "hr-werkplek-s3"
  }
}

resource "aws_vpc_security_group_egress_rule" "werkplek_naar_s3" {
  security_group_id = aws_security_group.werkplek_it.id
  prefix_list_id    = aws_vpc_endpoint.werkplek_s3.prefix_list_id
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}

resource "aws_iam_role_policy" "werkplek_leest_vscode" {
  name = "lees-vscode-installer"
  role = aws_iam_role.werkplek_ssm.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "s3:GetObject"
      Resource = local.vscode_object_arn
    }]
  })
}
