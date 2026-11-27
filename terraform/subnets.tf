resource "aws_subnet" "portaal" {
  vpc_id     = aws_vpc.hr.id
  cidr_block = "10.30.10.0/24"

  tags = {
    Name = "hr-portaal-subnet"
  }
}

resource "aws_subnet" "werkplekken" {
  vpc_id                  = aws_vpc.hr.id
  cidr_block              = "10.30.20.0/24"
  map_public_ip_on_launch = false

  tags = {
    Name = "hr-werkplekken-subnet"
  }
}
