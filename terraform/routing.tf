resource "aws_internet_gateway" "hr" {
  vpc_id = aws_vpc.hr.id

  tags = {
    Name = "hr-internetgateway"
  }
}

resource "aws_route_table" "portaal" {
  vpc_id = aws_vpc.hr.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.hr.id
  }

  tags = {
    Name = "hr-portaal-routetabel"
  }
}

resource "aws_route_table_association" "portaal" {
  subnet_id      = aws_subnet.portaal.id
  route_table_id = aws_route_table.portaal.id
}
